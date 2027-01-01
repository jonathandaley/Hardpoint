extends "res://autoloads/game/Progression.gd"  # T393: profile / skills / loadout / settings (it extends game/SyncLog.gd)
# Singleton -- cross-match persistent state.
#
# Data ownership:
#   profile  -- server-owned fields (wins/losses/pilot_name). Keep clean for future sync.
#   loadout  -- server-owned fields (chosen mech, weapon config). Same rule.
#   settings -- local-only fields (mouse sensitivity). Never sent to server.
#
# Also hosts bot-coordination (formerly AIDirector autoload) to stay within the
# three-autoload V5 limit.

## T389: a dedicated server always records; a player's game only with Settings > RECORD MATCHES.
func _records_sessions() -> bool:
	return dedicated or bool(settings.get("record_matches", false))

# ---- Multiplayer transport (V5: no new autoload; stays in Game.gd) ----

signal mp_peer_connected(id: int)
signal mp_peer_disconnected(id: int)
signal mp_join_failed
signal mp_server_lost

func _ready() -> void:
	_load_profile()
	_load_settings()
	_load_loadout()
	multiplayer.peer_connected.connect(_on_mp_peer_connected)
	multiplayer.peer_disconnected.connect(_on_mp_peer_disconnected)
	multiplayer.connection_failed.connect(_on_mp_connection_failed)
	multiplayer.server_disconnected.connect(_on_mp_server_disconnected)
	# T170 (B64): every connection passes an auth step first; the host refuses mid-match
	# joiners there, so they never enter the connected set (see _on_mp_peer_authenticating).
	var smp := multiplayer as SceneMultiplayer
	smp.auth_callback = _on_mp_auth
	smp.auth_timeout = AUTH_TIMEOUT_S
	smp.peer_authenticating.connect(_on_mp_peer_authenticating)
	smp.peer_authentication_failed.connect(_on_mp_auth_failed)
	set_process(false)
	_parse_sync_log_args()
	set_physics_process(true)  # T610: also runs T603's drop of a closing WebSocket peer on any server; SyncLog's part returns at once with logging off (M0.2)
	_maybe_start_harness()  # M0.4: only when --mp-scenario= is present
	_maybe_start_dedicated()  # T204: only when --server is present
	# T420: test switches -- page address ?perf&sp&map=City&bots=4,5 in a browser, or after "--" on a
	# desktop command line (godot --path . -- perf sp map=City): perf = timing overlay, sp = straight into a match
	var flags: PackedStringArray = OS.get_cmdline_user_args()
	if "fancy" in flags:  # T523: the perf bench's FANCY EFFECTS switch (?fancy / -- fancy)
		settings["fancy_effects"] = true
	if "perf" in flags:
		var overlay: Node = load("res://scripts/PerfOverlay.gd").new()
		overlay.set("autopick", "sp" in flags)  # an unattended run must not sit (paused) in the picker
		add_child(overlay)
	for f in flags:  # T422: join=host:port -- the menus' JOIN with that address (browser end-to-end check)
		if f.begins_with("join=") and f.substr(5).rfind(":") > 0:
			autojoin = f.substr(5)
			get_tree().change_scene_to_file.call_deferred("res://scenes/ui/MPEntry.tscn")
	if "sp" in flags:  # optional map=City (a resources/maps name), bots=4,5 (allies, enemies)
		for f in flags:
			var kv: PackedStringArray = f.split("=")
			if kv.size() == 2 and kv[0] == "map" and safe_res("res://resources/maps/%s.tres" % kv[1], "res://resources/maps/", ".tres"):
				loadout["map_def"] = load("res://resources/maps/%s.tres" % kv[1])
			elif kv.size() == 2 and kv[0] == "bots" and kv[1].split(",").size() == 2:
				loadout["sp_bots"] = [clampi(kv[1].split(",")[0].to_int(), 0, 5), clampi(kv[1].split(",")[1].to_int(), 0, 5)]
			elif kv.size() == 2 and kv[0] == "weapons" and safe_res("res://scenes/weapons/%s.tscn" % kv[1], "res://scenes/weapons/", ".tscn"):
				_perf_bot_weapon = "res://scenes/weapons/%s.tscn" % kv[1]  # T525: worst-case benches (every bot, every slot)
		start_sp_match.call_deferred()

# M0.4: spin up the autodebug harness driver, isolated from the normal UI path.
func _maybe_start_harness() -> void:
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	for a in args:
		if a.begins_with("--mp-scenario="):
			if not ResourceLoader.exists("res://tools/mp_harness/Harness.gd"):  # T390: release builds ship no tools/
				print("--mp-scenario needs the test harness, which is not part of this build (run from the project folder)")
				get_tree().quit.call_deferred(1)
				return
			var h: Node = load("res://tools/mp_harness/Harness.gd").new()
			h.name = "MPHarness"
			add_child.call_deferred(h)
			return

# ---- T204: dedicated server ----
# `godot --headless --path <project> -- --server[=port] [--team-size=N] [--map=<res path>]
#   [--min-players=N] [--no-bots]`: hosts with no local player and no menus. The lobby
# lives on the server (Lobby scene, no own entry): players JOIN by address, ready up,
# and the match starts LOBBY_COUNTDOWN_S after everyone is ready (a new joiner or an
# unready cancels it); bots fill the teams. Match -> lobby loops with no human host.
const _BotNames := preload("res://scripts/BotNames.gd")  # T658: the gauntlet table
const LOBBY_COUNTDOWN_S := 5.0
## T400: once enough players are ready, one who is not gets this long before the match
## starts without it (it watches that match and plays again as soon as it readies up).
## Long on purpose (user: "long enough to never trigger on a legitimate
## game where somebody is just a bit slow").
var lobby_idle_s := 180.0  # server option --lobby-idle=<seconds> (30 or more)
var _waiting_since: Dictionary = {}  # server: peer id -> ticks ms since the ready players began waiting on it
var dedicated := false
var local_team := 0  # T506: the side this screen plays / watches -- drawn blue on every peer (team_color)

## T506: own side blue, the other red, whichever team index that is.
func team_color(t: int) -> Color:
	return Color(0.2, 0.5, 1.0) if t == local_team else Color(1.0, 0.3, 0.2)
var _min_players := 1
var _countdown_id := 0  # bumps on every lobby change; a stale countdown does nothing

func _maybe_start_dedicated() -> void:
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	var port := -1
	var opts := {}
	for a in args:
		if a == "--server" or a.begins_with("--server="):
			port = int(a.get_slice("=", 1)) if a.contains("=") else 8910
		elif a.begins_with("--team-size="):
			opts["team_size"] = int(a.get_slice("=", 1))
		elif a.begins_with("--map="):
			opts["map_path"] = a.get_slice("=", 1)
		elif a.begins_with("--min-players="):
			opts["min_players"] = int(a.get_slice("=", 1))
		elif a.begins_with("--lobby-idle="):  # T400
			lobby_idle_s = maxf(30.0, float(a.get_slice("=", 1)))
		elif a == "--no-bots":
			opts["bot_fill"] = false
		elif a.begins_with("--mode="):  # T285: beacons | deathmatch
			opts["mode"] = a.get_slice("=", 1)
	if port > 0 and not has_node("MPHarness"):
		start_dedicated.call_deferred(port, opts)

## Also the harness's entry for "dedicated" scenarios (the same code path as --server).
func start_dedicated(port: int, opts: Dictionary = {}) -> void:
	dedicated = true
	_min_players = maxi(1, int(opts.get("min_players", 1)))
	host(port)
	if not multiplayer.multiplayer_peer is WebSocketMultiplayerPeer:  # offline also "is_server"
		push_error("[Server] could not host on port %d" % port)
		get_tree().quit(1)
		return
	mp_lobby = {
		"peers":      {},
		"bot_fill":   bool(opts.get("bot_fill", true)),
		"team_size":  clampi(int(opts.get("team_size", 5)), 1, 6),
		"map_path":   String(opts.get("map_path", "res://resources/maps/MathTemple.tres")),
		"mode":       String(opts.get("mode", "beacons")),
		"match_seed": 0,
	}
	print("[Server] dedicated on port %d: team size %d, bots %s, map %s, min players %d" % [port,
		mp_lobby["team_size"], mp_lobby["bot_fill"], mp_lobby["map_path"], _min_players])
	get_tree().change_scene_to_file("res://scenes/ui/Lobby.tscn")

# Server: any lobby change re-arms (or cancels) the start countdown.
func _dedicated_lobby_changed() -> void:
	if not dedicated or not mp_active_match["roster"].is_empty():
		return
	_countdown_id += 1
	var my_id := _countdown_id
	var peers: Dictionary = mp_lobby["peers"]
	var now := Time.get_ticks_msec()
	var ready_n := 0
	for pid in peers:
		ready_n += 1 if bool(peers[pid].get("ready", false)) else 0
	var enough := ready_n >= _min_players
	var idle_left := 0.0  # T400: longest wait still owed to an unready player
	var sat := false
	for pid in peers:
		var e: Dictionary = peers[pid]
		if bool(e.get("ready", false)) or bool(e.get("sitting_out", false)) or not enough:
			_waiting_since.erase(pid)
			continue
		if not _waiting_since.has(pid):
			_waiting_since[pid] = now
		var left: float = lobby_idle_s - (now - int(_waiting_since[pid])) / 1000.0
		if left > 0.0:
			idle_left = maxf(idle_left, left)
		else:
			e["sitting_out"] = true  # until it readies up (_apply_ready)
			sat = true
			print("[Server] peer %d not ready after %.0f s: sits this match out" % [pid, lobby_idle_s])
	var go := enough and idle_left <= 0.0
	var wait_s := int(ceil(idle_left)) if enough else 0
	if bool(mp_lobby.get("starting", false)) != go or int(mp_lobby.get("idle_wait", 0)) != wait_s or sat:
		mp_lobby["starting"] = go
		mp_lobby["idle_wait"] = wait_s  # clients count down from here (Lobby status line)
		_rpc_sync_lobby.rpc(mp_lobby)
	if not go:
		if enough:  # look again when the longest wait runs out
			get_tree().create_timer(idle_left + 0.1).timeout.connect(func() -> void:
				if my_id == _countdown_id:
					_dedicated_lobby_changed())
		return
	print("[Server] %d of %d ready; match in %.0f s" % [ready_n, peers.size(), LOBBY_COUNTDOWN_S])
	get_tree().create_timer(LOBBY_COUNTDOWN_S).timeout.connect(func() -> void:
		if my_id != _countdown_id or not mp_active_match["roster"].is_empty():
			return
		mp_lobby["starting"] = false
		var lobby: Script = load("res://scripts/Lobby.gd")
		var roster: Array = lobby.call("_build_roster")
		mp_lobby["match_seed"] = randi()
		print("[Server] match start: %d players, %d mechs" % [peers.size(), roster.size()])
		_rpc_match_start.rpc(mp_lobby["map_path"], roster, mp_lobby["match_seed"], mp_lobby.get("mode", "beacons")))

## T384 (V61): MAX_PEERS is how many peers we ADMIT (6 v 6 is the biggest match; later ones
## are told "server full" in the handshake).
const MAX_PEERS := 12

## T422 (user 2026-11-19 / 2026-11-23: "Go for it."): one transport for everyone -- WebSocket over
## TCP, so a browser joins the same matches as the desktop game (LAN too; only LAN discovery's UDP
## broadcast stays desktop-only). Everything is reliable and ordered now: "unreliable" RPCs and
## channels are hints WebSocket ignores, and a lost packet holds what follows until TCP resends it.
## WS_BUFFER: what a peer may have queued; a stalled link queues ~50 KB/s of snapshots, and the
## 64 KB default filled in about a second (sends then fail). Inbound stays small on the server.
const WS_BUFFER := 1 << 18

func _ws_peer(server: bool) -> WebSocketMultiplayerPeer:
	var p := WebSocketMultiplayerPeer.new()
	p.outbound_buffer_size = WS_BUFFER
	if not server:
		p.inbound_buffer_size = WS_BUFFER
	return p

func host(port: int = 8910) -> void:
	var peer := _ws_peer(true)
	var err := peer.create_server(port)
	if err != OK:
		push_error("Game.host: create_server failed (port %d): %d" % [port, err])
		mp_join_failed.emit()
		return
	_clear_mp_session()
	# V61: clients talk to the server only. With relay on, any client could address packets
	# (and any_peer RPCs) straight at another client through us.
	(multiplayer as SceneMultiplayer).server_relay = false
	multiplayer.multiplayer_peer = peer
	_session_start()
	if lan_open:  # T467: MPEntry's "OPEN TO LAN" (a dedicated server never sets it)
		_lan_stop()
		_lan = LanDiscovery.new()
		_lan.name = "LanBeacon"
		add_child(_lan)
		_lan.broadcast(_lan_info.bind(port))

## T467: what a LAN beacon says about the game this host runs.
var lan_open := false
var _lan: LanDiscovery = null

func _lan_info(port: int) -> Dictionary:
	var ts := int(mp_lobby.get("team_size", 1))
	var mp: String = String(mp_lobby.get("map_path", "")).get_file().get_basename()
	return {"name": profile.get("pilot_name", "Pilot"), "port": port,
		"players": (mp_lobby.get("peers", {}) as Dictionary).size(), "max": ts * 2, "map": mp}

func _lan_stop() -> void:
	if is_instance_valid(_lan):
		_lan.queue_free()
	_lan = null

func join(ip: String, port: int = 8910) -> void:
	var peer := _ws_peer(false)
	var err := peer.create_client("ws://%s:%d" % ["[%s]" % ip if ip.contains(":") else ip, port])
	if err != OK:
		push_error("Game.join: create_client failed (%s:%d): %d" % [ip, port, err])
		mp_join_failed.emit()
		return
	multiplayer.multiplayer_peer = peer
	_session_start()

func disconnect_mp() -> void:
	_lan_stop()  # T467
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_cancel_load()
	_clear_mp_session()
	_session_stop()

# B44: called wherever an MP session starts or ends. No stale lobby peers (a new
# host must start fresh) and no stale roster (Arena._ready treats a non-empty
# roster as "this is an MP match", so a later SP match would spawn as MP).
func _clear_mp_session() -> void:
	lobby_hangar = false  # T731
	host_in = true
	_mp_return_deadline = 0.0  # a results screen's 30 s must not run on into the next session (it opens the lobby)
	_mp_return_confirmations.clear()
	mp_lobby["peers"].clear()
	mp_active_match["roster"] = []

# T167 (B59) / T214 (B90): a dead peer is noticed by silence at the game level -- the server takes a
# client's mech after 5 s without input (Arena.INPUT_SILENCE_MS), a client leaves after HOST_SILENCE_MS
# without a snapshot (Arena). T422: TCP never drops a live peer for a few lost packets (ENet's cap did).

func _on_mp_peer_connected(id: int) -> void:
	_pending.erase(id)  # admitted (its address stays in _peer_addr until it leaves)
	if dedicated:  # T402: which address each peer joined from
		print("[Server] peer %d joined from %s" % [id, _peer_addr.get(id, "?")])
	if multiplayer.is_server() and not mp_active_match["roster"].is_empty():
		# T206: a late joiner (its Arena was built during auth): spectator, or its old slot
		var arena := get_tree().current_scene
		if arena == null or not arena.has_method("late_join_connected"):
			multiplayer.multiplayer_peer.disconnect_peer(id)  # mid scene change: try again
			return
		mp_lobby["peers"][id] = {"pilot_name": "Peer %d" % id, "elo": 1000, "level": 1, "squad": [], "ready": false}
		arena.late_join_connected(id, _late_tokens.get(id, ""))
		_rpc_request_meta.rpc_id(id)
		return
	# The lobby entry is made here, not by the Lobby scene: a host in the lobby's HANGAR (T731) has none, and the
	# player was in no list, couldn't ready up and missed the match.
	if multiplayer.is_server() and not mp_lobby["peers"].has(id):
		mp_lobby["peers"][id] = {"pilot_name": "Peer %d" % id, "elo": 1000, "level": 1, "squad": [], "ready": false}
		broadcast_lobby()
	mp_peer_connected.emit(id)
	# Now request real profile meta so the placeholder is replaced promptly.
	if multiplayer.is_server():
		_rpc_request_meta.rpc_id(id)

## T168: why the host refused us; read (and cleared) by MPEntry.
var mp_refused_reason := ""
## T176: FIND MATCH -> HOST (0) or JOIN (1) opens MPEntry on that tab.
var mp_entry_tab := 0
var autojoin := ""  # T422: "host:port" from the join= test switch; MPEntry joins it once

## T170 (B64): join handshake. A mid-match joiner used to be kicked after it had
## connected: SceneMultiplayer kept it in the connected set until the disconnect landed,
## so every broadcast to the half-closed peer logged 'Unable to send packet' (a flood on
## a lossy link). Now the host answers during SceneMultiplayer auth -- AUTH_OK + complete,
## or the refusal text and never complete -- and a refused peer is never "connected".
const AUTH_OK := "ok"
## Both sides must complete within this; generous for the `bad` net profile. A refused
## joiner leaves on its own as soon as the reason arrives; this only reaps silent ones.
const AUTH_TIMEOUT_S := 15.0

## T206: the joiner opens with its player token; the server answers AUTH_OK in the lobby,
## or, mid-match, with the whole live match (Arena.late_state, var_to_bytes). The joiner
## builds its Arena from that while still unconnected -- no broadcast can reach a node it
## doesn't have yet (B64's flood; T170 refused mid-match joins for that) -- then says
## "ready"; the server answers "go" and completes, the client completes on "go". The
## client must complete LAST: whoever completes last becomes connected first, and a
## server that is connected first streams (unreliable, another channel) into a client
## still authenticating -> engine error per packet (B89). A token that matches a player dropped < Arena.HOLD_S ago
## takes that slot back (Arena.late_state "rejoin_old").
const AUTH_READY := "ready"
const AUTH_GO := "go"
var late_join = null  # client: the late-join state until Arena applies it
## B101 (T245): the server has streamed to us since we joined -- proof it finished our auth.
## Whoever completes auth last is connected first (B89 makes that the client), so until a
## snapshot arrives our packets could reach a server still authenticating us (engine error
## per packet). Mech holds its input stream until then.
var server_heard := false
var _late_tokens: Dictionary = {}  # server: joining peer id -> token

# ---- T384 (V61): the join handshake is the only thing a stranger can reach ----
# Before a peer is admitted it may send exactly: one hello ("token:..."), and -- only if
# we answered with a live match -- one "ready". Anything else, a second hello, an oversized
# one, silence past HELLO_TIMEOUT_S, or too many connections from one address drops it at
# once, so an unauthenticated peer can cost us one small reply and one slot for a few seconds.
const HELLO_MAX_BYTES := 256
## T388: both ends must speak the same protocol. Bump in EVERY release that changes gameplay
## (docs/SECURITY.md rule 15): @rpc signatures, hello / handshake, lobby / roster / late-join
## shapes, content (mechs, weapons, maps, modes, skills), server-decided numbers, a Godot
## upgrade. tools/oracles/net_security.py hashes the @rpc signatures and fails the suite
## until this is bumped with them.
const NET_VERSION := 14  # 14: 1.0.3 -- crash fixes (T847-T849); 13: 1.0.2 -- a wedged charge ends (T840), the bots; 12: the match start (_rpc_host_in, _rpc_start_drops; staged / dropping mechs in the late state) + the leap clock in snapshots (T790); 11: drop pods (_rpc_land, T754); 10: lobby HANGAR (_rpc_set_hangar, T731) + Denali toggle ANCHOR (_rpc_anchor_release, T703) + Kanchenjunga AVALANCHE (_rpc_aval_land, T680) + Eiger WALL (_rpc_wall, T663) + frost beam fx (T664) + Quarry (T665) + career stats in the match result (T661); 9: 0.9.0 -- accounts + the official server archived (T588: _rpc_account_profile gone, hello ticket always empty), rejoin resync carries roster ids (T643); 8: 0.8.1 -- Shield Capacity scales physical shields (T570), hardpoints re-solved (T569); 7: 0.8.0 -- late-join catch-up RPC (T557) + F9 mark RPC (T556, was 6); 5: 0.7.0 -- WebSocket for everyone (T422); 4: 0.6.0 -- new mechs / weapons / maps (T454-T460) + snapshots on their own channel (T465) + Taurus CHARGE (T473) + health in snapshots (T474) + team choice (T476); 3: 0.5.0 -- Jolt physics (T429), Denali (T430), lunge v2 (T404), beacon rush (T434); 2: lobby carries idle_wait / sitting_out (T400)
const HELLO_TIMEOUT_S := 4.0
const MAX_PENDING_PER_ADDR := 3   # connections still in the handshake, per address
const MAX_PEERS_PER_ADDR := 8     # calibration knob: players behind one router (LAN party)
var _pending: Dictionary = {}     # server: peer id -> {hello: bool, late: bool, ready: bool}
var _peer_addr: Dictionary = {}   # server: peer id -> remote address (pending and admitted)

func _peer_address(id: int) -> String:
	var ws := multiplayer.multiplayer_peer as WebSocketMultiplayerPeer
	return ws.get_peer_address(id) if ws != null else ""

## Server: drop a peer that is still in the handshake. Silent and immediate: no reason
## text for it to parse, and its slot is free again at once.
func _drop_pending(id: int, why: String) -> void:
	if not _pending.has(id):
		return
	net_refuse(id, "handshake: " + why)
	_forget_peer(id)
	var mp := multiplayer.multiplayer_peer
	if mp != null and mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		(multiplayer as SceneMultiplayer).disconnect_peer(id)  # out of the pending set, no signals
		if mp is WebSocketMultiplayerPeer and (mp as WebSocketMultiplayerPeer).get_peer_address(id) != "":
			mp.disconnect_peer(id, true)  # T422: and close its socket now (SceneMultiplayer leaves it open)

## T400: the server owner's ban list -- user://banned.txt, one address a
## line (# = comment). Read at every join, so an edit needs no restart.
## ponytail: checked at join only; to remove someone who is connected, add the line and restart.
const BAN_FILE := "user://banned.txt"
func _banned(who: String) -> bool:
	if who == "" or not FileAccess.file_exists(BAN_FILE):
		return false
	for ln in FileAccess.get_file_as_string(BAN_FILE).split("\n"):
		if not ln.begins_with("#") and ln.strip_edges().to_lower() == who.to_lower():
			return true
	return false

func _forget_peer(id: int) -> void:
	_pending.erase(id)
	_waiting_since.erase(id)
	_peer_addr.erase(id)
	_late_tokens.erase(id)
	_refusals.erase(id)
	_rate.erase(id)

func _on_mp_auth_failed(id: int) -> void:  # left or timed out mid-handshake
	_forget_peer(id)

# ---- T384 (V61): refusing client input ----
# Every refusal of something a client sent goes through here: one short log line for the
# first few per peer, then silence (a hostile client must not be able to fill the disk
# with our own error messages). Never push_error: a refusal is the server working.
const REFUSAL_LOG_MAX := 5
var _refusals: Dictionary = {}  # peer id -> count
var _rate: Dictionary = {}      # peer id -> {key -> [window start ms, count]}

func net_refuse(id: int, what: String) -> void:
	var n: int = int(_refusals.get(id, 0)) + 1
	_refusals[id] = n
	if n <= REFUSAL_LOG_MAX:
		print("[sec-refused] peer %d: %s%s" % [id, what.left(120).c_escape(),
			" (further refusals for this peer are not logged)" if n == REFUSAL_LOG_MAX else ""])

## At most `per_s` calls a second per peer and key; false = over (the caller drops the call).
func net_rate_ok(id: int, key: String, per_s: int) -> bool:
	var now := Time.get_ticks_msec()
	var r: Dictionary = _rate.get(id, {})
	var w: Array = r.get(key, [now, 0])
	if now - int(w[0]) >= 1000:
		w = [now, 0]
	w[1] = int(w[1]) + 1
	r[key] = w
	_rate[id] = r
	if int(w[1]) > per_s:
		net_refuse(id, "%s: more than %d a second" % [key, per_s])
		return false
	return true

## A display name from a client: printable, no markup or control characters, 16 chars.
static func clean_name(raw, fallback: String = "Pilot") -> String:
	if not raw is String:
		return fallback
	var out := ""
	for ch in (raw as String).left(64):
		var c := ch.unicode_at(0)
		if c >= 32 and c != 127 and not ch in "[]<>{}\\":
			out += ch
	out = out.strip_edges().left(16)
	return out if out != "" else fallback

## An int a client sent (JSON / Variant: int or float, anything else = `fallback`), clamped.
static func clean_int(raw, lo: int, hi: int, fallback: int) -> int:
	if typeof(raw) == TYPE_INT:
		return clampi(raw, lo, hi)
	if typeof(raw) == TYPE_FLOAT and is_finite(raw):
		return clampi(int(clampf(raw, -2.0e9, 2.0e9)), lo, hi)
	return fallback

## Client: a path the SERVER told us to load must be one of the game's own files of the
## expected kind (a hostile server must not pick what we load).
static func safe_res(path, prefix: String, ext: String) -> bool:
	return path is String and (path as String).begins_with(prefix) and (path as String).ends_with(ext) \
		and not (path as String).contains("..") and ResourceLoader.exists(path)

func _on_mp_peer_authenticating(id: int) -> void:
	if multiplayer.is_server():
		# wait for the joiner's token (_on_mp_auth) -- but not for long, and not for many
		var addr := _peer_address(id)
		var pending_here := 0
		var all_here := 0
		for pid in _peer_addr:
			if _peer_addr[pid] == addr:
				all_here += 1
				pending_here += 1 if _pending.has(pid) else 0
		_peer_addr[id] = addr
		_pending[id] = {"hello": false, "late": false, "ready": false}
		if pending_here >= MAX_PENDING_PER_ADDR or all_here >= MAX_PEERS_PER_ADDR:
			_drop_pending.call_deferred(id, "too many connections from %s" % addr)  # not inside the poll
			return
		get_tree().create_timer(HELLO_TIMEOUT_S, true).timeout.connect(func() -> void:
			if _pending.has(id) and not _pending[id]["hello"]:
				_drop_pending(id, "no hello"))
		return
	server_heard = false  # B101
	# hello = token:<rejoin token>|<empty: was T385's account join ticket, archived by T588>|<NET_VERSION>
	var hello := "token:%s||%d" % [player_token(), NET_VERSION]
	(multiplayer as SceneMultiplayer).send_auth(id, hello.to_utf8_buffer())

func _on_mp_auth(id: int, data: PackedByteArray) -> void:
	var smp := multiplayer as SceneMultiplayer
	if multiplayer.is_server():  # V41: client bytes are only ever read as text
		var p = _pending.get(id)
		if p == null:
			return  # already dropped (its packets were in the same poll)
		if data.size() > HELLO_MAX_BYTES:
			_drop_pending.call_deferred(id, "oversized handshake packet (%d bytes)" % data.size())
			return
		var msg := data.get_string_from_utf8()
		if msg.begins_with("token:") and not p["hello"]:
			p["hello"] = true
			var ver_s := msg.substr(6).get_slice("|", 2)  # T388; absent (a client from before it) = 0
			var ver := int(ver_s) if ver_s.length() <= 6 and ver_s.is_valid_int() else 0
			var sorry := ""
			if ver != NET_VERSION:
				sorry = "Update the game to play here" if ver < NET_VERSION else "This server runs an older version of the game"
			elif multiplayer.get_peers().size() >= MAX_PEERS:
				sorry = "The server is full"
			elif _banned(_peer_addr.get(id, "")):
				sorry = "You are banned from this server"
			if sorry != "":
				smp.send_auth(id, sorry.to_utf8_buffer())  # the joiner shows it and leaves (T168)
				get_tree().create_timer(2.0, true).timeout.connect(_drop_pending.bind(id, sorry))
				return
			_late_tokens[id] = _clean_token(msg.substr(6).get_slice("|", 0))
			var arena := get_tree().current_scene
			if mp_active_match["roster"].is_empty() or arena == null or not arena.has_method("late_state"):
				smp.send_auth(id, AUTH_OK.to_utf8_buffer())
				smp.complete_auth(id)
				return
			p["late"] = true
			var st: Dictionary = arena.late_state(_late_tokens[id])
			st["you"] = id
			smp.send_auth(id, var_to_bytes(st))
		elif msg == AUTH_READY and p["late"] and not p["ready"]:
			p["ready"] = true
			_stream_peers[id] = true  # T511: a late joiner has its Arena built
			smp.send_auth(id, AUTH_GO.to_utf8_buffer())
			smp.complete_auth(id)
		else:  # a second hello, "ready" out of turn, or anything else
			_drop_pending.call_deferred(id, "unexpected handshake packet")
		return
	var text := data.get_string_from_utf8()
	if text == AUTH_OK or text == AUTH_GO:
		smp.complete_auth(id)
		return
	var st = bytes_to_var(data)  # from the server (no object decoding); paths in it are checked
	if st is Dictionary and st.has("mechs") and safe_res(st.get("map_path"), "res://resources/maps/", ".tres") \
			and st.get("roster") is Array:
		late_join = st
		mp_active_match = {"map_path": st["map_path"], "roster": st["roster"], "match_seed": st["match_seed"],
			"mode": st.get("mode", "beacons")}
		var md = ResourceLoader.load(st["map_path"])
		if md != null:
			loadout["map_def"] = md
		if test_late_ready_delay_s > 0.0:  # T557 test seam: a slow late-join load (a big map on a weak PC)
			await get_tree().create_timer(test_late_ready_delay_s).timeout
		(func() -> void:
			if late_join != null:  # else the server was lost meanwhile (_cancel_load)
				load_arena()).call_deferred()  # T752
		return
	mp_refused_reason = text
	_leave_server.call_deferred()  # not from inside the multiplayer poll

## Client: the late-join Arena is built -- finish the handshake (T206).
func late_join_ready() -> void:
	late_join = null
	(multiplayer as SceneMultiplayer).send_auth(1, AUTH_READY.to_utf8_buffer())  # completes on "go"

## A token / session as a client sent it: up to 64 letters and digits, else "" (none).
static func _clean_token(raw: String) -> String:
	if raw.length() > 64:
		return ""
	for ch in raw:
		if not (ch >= "0" and ch <= "9" or ch >= "a" and ch <= "z" or ch >= "A" and ch <= "Z" or ch == "_" or ch == "-"):
			return ""
	return raw

## Server: the rejoin token a peer presented in its hello ("" = none). Private (V61).
func peer_token(id: int) -> String:
	return _late_tokens.get(id, "")

## T206: per-install id, so a reconnect is recognized (the ENet id changes). Lives in its
## own [net] section: a saved pilot_name is what makes a profile (T192), not this.
func player_token() -> String:
	if profile.get("token", "") == "":
		var cfg := _cfg_to_update(_SAVE_PATH)
		var t: String = cfg.get_value("net", "token", "")
		if t == "":
			# T643: OS random bytes -- the global randi() is seeded from the clock, and two clients started together
			# (rejoin_reassign_gap) drew the same token: one rejoin took the other's held slot, the other spectated
			t = Crypto.new().generate_random_bytes(16).hex_encode()
			cfg.set_value("net", "token", t)
			_save_cfg(cfg, _SAVE_PATH)
		profile["token"] = t
	return profile["token"]

# Server -> client: asks client to send its profile metadata (V36).
@rpc("authority", "call_remote", "reliable")
func _rpc_request_meta() -> void:
	var meta := {
		"pilot_name": profile.get("pilot_name", "Pilot"),
		"elo":        profile.get("elo", 1000),
		"level":      profile.get("level", 1),
		"skills":     profile.get("skills", {}),  # T332
	}
	_rpc_send_meta.rpc_id(1, meta)

# Client -> server: delivers profile metadata (V36, V41).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_send_meta(meta: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	# V41: sender must be a known lobby peer
	if not mp_lobby["peers"].has(sender):
		net_refuse(sender, "_rpc_send_meta: not in the lobby")
		return
	if not net_rate_ok(sender, "meta", 2):
		return
	var entry: Dictionary = mp_lobby["peers"][sender]
	# V61: a guest's profile is its own claim -- shaped and bounded here, never trusted for more
	entry["pilot_name"] = clean_name(meta.get("pilot_name"))
	entry["elo"]        = clean_int(meta.get("elo"), 100, 4000, 1000)
	entry["level"]      = clean_int(meta.get("level"), 1, _LEVEL_THRESHOLDS.size() + 1, 1)
	# T332; T553 (user 2026-11-23: "trust people's local pilot [skill] information for now"): a sanitized claim
	entry["skills"]     = sanitize_skills(meta.get("skills", {}), entry["level"])
	broadcast_lobby()

func _on_mp_peer_disconnected(id: int) -> void:
	mp_peer_disconnected.emit(id)
	if not multiplayer.is_server():
		return
	# Case (a): in the lobby (no active match roster) or on the results, remove the peer and rebroadcast. Mid-match
	# the entry stays for a rejoin (Arena.HOLD_S); prune_lobby drops it at the match's end.
	var over := _mp_return_deadline > 0.0
	if (mp_active_match["roster"].is_empty() or over) and mp_lobby["peers"].has(id):
		mp_lobby["peers"].erase(id)
		broadcast_lobby()
	if over:
		_return_if_all_back()  # the rest may have been waiting for this one only
	_forget_peer.call_deferred(id)  # after every handler of this signal (Arena reads peer_token)

func _on_mp_connection_failed() -> void:
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_cancel_load()
	_clear_mp_session()
	_session_stop()
	mp_join_failed.emit()

func _on_mp_server_disconnected() -> void:
	_leave_server()

## Host lost (server_disconnected) or refused us (T170 auth): tear the peer down, then
## the title, or the join screen when there is a reason to show.
func _leave_server() -> void:
	var mp := multiplayer.multiplayer_peer
	if mp != null and mp.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		mp.close()  # refused (still mid-handshake); a lost host's peer is already down
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_cancel_load()
	_clear_mp_session()
	_session_stop()
	mp_server_lost.emit()
	# T153 (V40 exception): host gone -> back to the title, not an offline zombie Arena/Lobby
	# T168: refused join -> the join screen, which shows the reason
	var to := "res://scenes/ui/MPEntry.tscn" if mp_refused_reason != "" else "res://scenes/ui/TitleScreen.tscn"
	get_tree().change_scene_to_file.call_deferred(to)

# ---- Multiplayer lobby state (V39) ----

signal lobby_updated

# Server-authoritative lobby state.  Clients receive a replicated copy via
# _rpc_sync_lobby.  All mutation from clients must go through an @rpc to server
# which then calls broadcast_lobby().
var mp_lobby: Dictionary = {
	"peers":      {},    # peer_id (int) -> {pilot_name, elo, level, squad, ready}
	"bot_fill":   true,
	"team_size":  1,
	"map_path":   "res://resources/maps/MathTemple.tres",
	"match_seed": 0,
}

@rpc("authority", "call_local", "reliable")
func _rpc_sync_lobby(data: Dictionary) -> void:
	mp_lobby = data
	lobby_updated.emit()

## T849: every screen change with a connection up goes through here. change_scene_to_file takes the old screen out of the
## tree at once but frees it only in the next process step, after the network was read: a packet for it (or a signal it
## listens to) then ran out of the tree, where `multiplayer` is null -- a silent crash in a release. process_frame comes
## right after that read, and the screen is freed before the next one.
func change_scene(path: String) -> void:
	get_tree().process_frame.connect(func() -> void: get_tree().change_scene_to_file(path), CONNECT_ONE_SHOT)

# V40: all coordinated scene transitions go through here (server-origin only).
# T159/V52: clients only (call_remote) -- they leave first and ack; the server
# changes after every ack (server_change_scene), so no client RPC is in flight to
# a scene the server already left.
@rpc("authority", "call_remote", "reliable")
func _rpc_change_scene(path: String) -> void:
	if safe_res(path, "res://scenes/", ".tscn"):  # V61: only the game's own scenes
		change_scene(path)
	_rpc_transition_ack.rpc_id(1)

# ---- Scene-transition handshake (T159, V52) ----
# Server-side: true only while every client has the match Arena loaded. The
# continuous unreliable streams (snapshots, beacon progress, scores) send only
# while live, so nothing streams into a scene a client hasn't loaded yet or has
# already left (Godot drops those packets and logs 'Node not found').
var mp_live: bool = false
signal mp_went_live
signal mp_client_in(id: int)  # server: this client's Arena of the running match is built (its ack)
var _acks_are_arena := false  # server: a transition ack means "in the Arena" (else "back in the lobby")
# T511 (two_matches@bad: a client's reliable match start sat > 5 s behind resends; the await below
# timed out, went live and streamed into a client with no Arena: "Node not found: Arena"): the
# unreliable streams go only to clients that have this match's Arena (acked, sent an input to one of
# its mechs -- an ack held > 5 s behind resends left a client blind; unreliable inputs don't queue --
# or a late joiner's AUTH_READY); the 5 s fallback still starts the match for the rest.
var _stream_peers := {}
var harness_mute_input_until := 0  # T744 test seam (ms): a client sends no input till then -- alive but silent, as while loading
var harness_start_pick := false  # T519 test seam: scripted runs normally skip the start pick; the start_pick scenario runs it
var test_skip_arena_ack := false  # T511 test seam: the harness (scenario "skip_ack_client") loses this client's Arena ack
var harness_client_nav := false  # T555 test seam: a harness bot flies this client's mech -> bake the navmesh while loading
var test_late_ready_delay_s := 0.0  # T557 test seam: the harness (peer "late_ready_delay_s") stretches a late join's load

## Server: the clients the match streams (snapshots, beacon progress, scores) go to.
func stream_peers() -> Array:
	# T558: and only an OPEN socket -- a client mid-close (its run or game quitting) took every 20 Hz
	# snapshot as an engine "ready_state != STATE_OPEN" error until the server dropped it (0-21 a close,
	# by timing: friendly_fire@wifi log_flood, T557 sweep)
	var ws := multiplayer.multiplayer_peer as WebSocketMultiplayerPeer
	return Array(multiplayer.get_peers()).filter(func(p): return _stream_peers.has(p) and \
		(ws == null or ws.get_peer(p) == null or ws.get_peer(p).get_ready_state() == WebSocketPeer.STATE_OPEN))
var test_load_delay_s := 0.0  # test seam: the harness (peer "load_delay_s") holds this peer's arena load -- a slow PC
var _await_acks: Array = []
var _await_then: Callable = Callable()
var _await_id: int = 0

# Server: run `then` once every connected client has acked (or after 5 s).
func server_await_clients(then: Callable, peers = null) -> void:
	_await_id += 1
	var my_id := _await_id
	_await_acks = Array(multiplayer.get_peers()) if peers == null else (peers as Array).duplicate()
	_await_then = then
	if _await_acks.is_empty():
		_finish_await()
		return
	get_tree().create_timer(5.0, true).timeout.connect(_await_timeout.bind(my_id))

func _await_timeout(my_id: int) -> void:
	if my_id != _await_id or not _await_then.is_valid():
		return
	if _await_acks.has(multiplayer.get_unique_id()):  # our own Arena is still loading: no match to go live with
		get_tree().create_timer(5.0, true).timeout.connect(_await_timeout.bind(my_id))
		return
	push_warning("[Game] transition: no ack from %s after 5 s, continuing" % str(_await_acks))
	_finish_await()

## The host may load slower than its clients (load_arena is async, T752 / T782): it counts as one of the acks itself,
## and a client holds its input and its start pick until the host's Arena is there -- they went to a node that didn't
## exist, and the pick was gone for good (the client got squad slot 0).
signal host_is_in
var host_in := true  # client: the server's Arena of this match exists (false from the match start until it says so)

func host_arena_in() -> void:  # server, from its Arena
	_rpc_host_in.rpc()
	_await_acks.erase(multiplayer.get_unique_id())
	if _await_acks.is_empty() and _await_then.is_valid():
		_finish_await()

@rpc("authority", "call_remote", "reliable")
func _rpc_host_in() -> void:
	host_in = true
	host_is_in.emit()

func _finish_await() -> void:
	_await_id += 1
	_await_acks.clear()
	var then := _await_then
	_await_then = Callable()
	if then.is_valid():
		then.call()

# Client -> server: "I'm in the new scene" (Arena loaded, or left for the lobby).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_transition_ack() -> void:
	if not multiplayer.is_server():
		return
	if not _mp_return_confirmations.has(multiplayer.get_remote_sender_id()):  # T729: not one back in the lobby early
		_stream_peers[multiplayer.get_remote_sender_id()] = true  # T511: in the new scene (only read while live)
		if _acks_are_arena:
			mp_client_in.emit(multiplayer.get_remote_sender_id())
	_await_acks.erase(multiplayer.get_remote_sender_id())  # V41: unknown sender = no-op
	if _await_acks.is_empty() and _await_then.is_valid():
		_finish_await()

const STREAM_DRAIN_S := 0.3  # B61: > bad-profile jitter (±30 ms) + snapshot interval (50 ms), with margin

# Server: coordinated scene change (V40). Streams stop, clients leave and ack,
# then the server follows.
func server_change_scene(path: String, to = null) -> void:  # T729: to = these clients only
	mp_live = false
	_acks_are_arena = false
	_stream_peers.clear()  # T511
	# B61: snapshots/scores ride unreliable ENet channels, the change rides a reliable one;
	# on a jittery link a snapshot sent just before can land after it, once the client's
	# Arena is gone ('Node not found: Arena'). Let in-flight streams drain first.
	await get_tree().create_timer(STREAM_DRAIN_S).timeout
	# B77: the other direction too -- a client's last unreliable input packets, sent just
	# before its (reliable) ack, can land after it; let them drain into the live Arena.
	var peers: Array = Array(multiplayer.get_peers()) if to == null else to
	server_await_clients(func() -> void:
		get_tree().create_timer(STREAM_DRAIN_S).timeout.connect(func() -> void:
			change_scene(path)), peers)
	for p in peers:
		_rpc_change_scene.rpc_id(p, path)

## Server: a player who quit mid-match leaves the lobby once the match is over -- its entry (kept for a rejoin) had
## [STATS] set at match end with nobody to clear it, which blocked START, and it got a slot in the next match.
func prune_lobby() -> void:
	if not multiplayer.is_server() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	for pid in mp_lobby["peers"].keys():
		if pid != multiplayer.get_unique_id() and not multiplayer.get_peers().has(pid):
			mp_lobby["peers"].erase(pid)

func broadcast_lobby() -> void:
	if not multiplayer.is_server():
		return
	_rpc_sync_lobby.rpc(mp_lobby)
	_dedicated_lobby_changed()  # T204: every lobby change (join, leave, ready, squad)

# ---- Squad RPC (T113) ----

# V17 / V61: one squad entry as a client sent it -> {mech, weapons} rebuilt from the hangar's
# own lists (Lobby.ROSTER, Lobby.WEAPON_CATALOG), or {} = refused. Nothing the client sent is
# kept as-is: the path must BE a roster mech / a catalog weapon of the slot's size, so no
# debug mech, no arbitrary resource for the server (and every client) to load, no extra keys.
func clean_squad_entry(entry) -> Dictionary:
	var lobby: Script = load("res://scripts/Lobby.gd")
	if not entry is Dictionary or not entry.get("mech") is String or not (lobby.ROSTER as Array).has(entry["mech"]):
		return {}
	var md = ResourceLoader.load(entry["mech"])
	var weapons = entry.get("weapons", [])
	if md == null or not weapons is Array:
		return {}
	var slots: Array = md.weapon_slots if "weapon_slots" in md else []
	var out: Array = []
	for i in mini(slots.size(), (weapons as Array).size()):
		var w = weapons[i]
		if not w is String:
			return {}
		if w != "":
			var slot = slots[i]
			var required: int = slot.slot_size if "slot_size" in slot else 0
			var size := -1
			for c in lobby.WEAPON_CATALOG:
				if c["path"] == w:
					size = int(c["slot_size"])
			if size != required:
				return {}
		out.append(w)
	return {"mech": entry["mech"], "weapons": out}

# Validate + store squad for a peer, then broadcast. Called directly on server,
# or via _rpc_set_squad on clients.
func _apply_squad(peer_id: int, squad: Array) -> void:
	if not mp_lobby["peers"].has(peer_id) or squad.size() != 5:
		net_refuse(peer_id, "squad: not in the lobby / not 5 entries")
		return
	var clean: Array = []
	for entry in squad:
		var e := clean_squad_entry(entry)
		if e.is_empty():
			net_refuse(peer_id, "squad: an entry is not a hangar mech with catalog weapons")
			return
		clean.append(e)
	mp_lobby["peers"][peer_id]["squad"] = clean
	broadcast_lobby()

# Client -> server: send squad selection (V39, V41).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_squad(squad: Array) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if net_rate_ok(sender, "squad", 4):
		_apply_squad(sender, squad)

# ---- Match lifecycle (T115) ----

# Set by _rpc_match_start; read by Arena._ready in T116.
var mp_active_match: Dictionary = {
	"map_path":   "",
	"roster":     [],   # Array[{slot_idx, peer_id, team, squad, bot_id}]
	"match_seed": 0,
	"mode":       "beacons",  # T285: "beacons" | "deathmatch"
}

## T184: single player = a local MP match: the hangar squad as peer 1 plus bot fill,
## through the same roster / Arena / match-end path as MP, on the OfflineMultiplayerPeer
## (no socket: a web build can't host ENet; V56). Fills mp_lobby + mp_active_match only;
## start_sp_match() also loads the Arena. Tools/probes call this and edit the roster.
var _perf_bot_weapon := ""  # T525: set only by the perf URL / command-line flag weapons=<scene>

## T662 (user 2026-12-09, spare-usage plan item 4b: quick match): a random [map path, mode].
static func quick_pick(rng: RandomNumberGenerator) -> Array:
	var lobby: GDScript = load("res://scripts/Lobby.gd")
	var maps: Array = lobby._MAP_OPTIONS
	var modes: Array = lobby.MODES
	return [maps[rng.randi() % maps.size()]["path"], modes[rng.randi() % modes.size()][0]]

func setup_sp_match(gauntlet := "", pick: Array = []) -> void:
	var lobby := load("res://scripts/Lobby.gd")
	# T670 (review 2026-12-09): a gauntlet / quick match sets map_def for the Arena -- keep the SP picker's own
	# pick aside (sp_map_def) and put it back for the next plain match (and the save, Progression.save_loadout)
	if gauntlet != "" or pick.size() == 2:
		if not loadout.has("sp_map_def"):
			loadout["sp_map_def"] = loadout.get("map_def")
	elif loadout.has("sp_map_def"):
		loadout["map_def"] = loadout["sp_map_def"]
		loadout.erase("sp_map_def")
	var md: Resource = loadout.get("map_def")
	var map_path: String = md.resource_path if md != null else "res://resources/maps/MathTemple.tres"
	var mode: String = loadout.get("mode", "beacons")
	if gauntlet != "":  # T658: the Elite's own ground
		map_path = "res://resources/maps/%s.tres" % _BotNames.GAUNTLET[gauntlet][0]
		mode = _BotNames.GAUNTLET[gauntlet][1]
	elif pick.size() == 2:  # T662: a quick match's random map + mode
		map_path = pick[0]
		mode = pick[1]
	mp_lobby = {"peers": {1: lobby._local_peer_meta()}, "bot_fill": true,
		"team_size": loadout.get("team_size", 1), "map_path": map_path, "match_seed": 0,
		"mode": mode}
	if gauntlet != "":  # T658: you on A, that Elite alone on B
		mp_lobby["peers"][1]["team_pref"] = 0
		mp_lobby["bot_counts"] = [0, 1]
		mp_lobby["bot_setup"] = [[], [{"d": 4, "e": gauntlet}]]
	elif loadout.get("sp_bots") is Array and (loadout["sp_bots"] as Array).size() == 2:  # T251: the SP picker's exact ally / enemy counts
		mp_lobby["bot_counts"] = loadout["sp_bots"]
	var roster: Array = lobby._build_roster()
	if _perf_bot_weapon != "":  # T525: the perf flag weapons=<scene> arms every bot slot with it
		for e in roster:
			if int(e.get("peer_id", 0)) == 0:
				for sq in e.get("squad", []):
					sq["weapons"] = (sq.get("weapons", []) as Array).map(func(_w): return _perf_bot_weapon)
	mp_active_match = {"map_path": map_path, "roster": roster, "match_seed": 0,
		"mode": mp_lobby["mode"], "gauntlet": gauntlet}
	loadout["map_def"] = load(map_path)

func start_sp_match(gauntlet := "", pick: Array = []) -> void:
	setup_sp_match(gauntlet, pick)
	load_arena()

## T752 (user 2026-12-14: "There's currently no smooth transition from lobby to match, so anything that takes a bit
## should have a loading bar."): into the match behind a LoadingScreen -- the arena, map and every squad's mech and
## weapon scenes load on threads (the bar's first 70%), a drawn frame, then the arena builds (one frame) and holds
## the screen till the bots' nav bake is in (Arena._ready -> hold_until). A dedicated server has no screen: straight in.
const ARENA_SCENE := "res://scenes/arena/Arena.tscn"
var loading: Node = null
var _arena_loads := 0       # a newer load_arena call wins; an older one's coroutine stops
var _preloaded: Array = []  # held till the arena is in, so its load() calls hit the cache

var threaded_loads := 0  # T758: how many paths the last load_arena loaded on worker threads (probe)

func load_arena() -> void:
	arena_drops = true  # T754: a real match drops its mechs in pods
	if dedicated:
		change_scene(ARENA_SCENE)
		return
	_arena_loads += 1
	var my_load := _arena_loads
	if is_instance_valid(loading):
		loading.queue_free()
	loading = load("res://scripts/LoadingScreen.gd").new()
	get_tree().root.add_child(loading)
	var paths: Array = [ARENA_SCENE]
	var md = loadout.get("map_def")
	if md != null and md.get("scene_path"):
		paths.append(String(md.scene_path))
	for e in mp_active_match.get("roster", []):
		for sq in e.get("squad", []):
			for p in [sq.get("mech", "")] + Array(sq.get("weapons", [])):
				if p is String and p.begins_with("res://") and not paths.has(p):
					paths.append(p)
	var asked: Array = []
	# T758: never threaded under --headless (only test peers): the dummy renderer's RID tables aren't thread-safe, and
	# worker threads creating meshes beside the main thread logged "Attempting to initialize the wrong RID" once (a
	# dedicated_server client at its match-2 load). A real renderer's are; players keep the threaded load.
	threaded_loads = 0
	if DisplayServer.get_name() != "headless":
		for p in paths:
			if ResourceLoader.load_threaded_request(p) == OK:
				asked.append(p)
		threaded_loads = asked.size()
	while true:
		var got := 0.0
		var done := true
		for p in asked:
			var prog: Array = []
			if ResourceLoader.load_threaded_get_status(p, prog) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				got += float(prog[0]) if not prog.is_empty() else 0.0
				done = false
			else:
				got += 1.0
		if is_instance_valid(loading):
			loading.call("set_step", 0.7 * got / maxf(asked.size(), 1.0), "LOADING MAP AND MECHS")
		if done:
			break
		await get_tree().process_frame
		if my_load != _arena_loads:
			return
	_preloaded.clear()
	var arena_packed: PackedScene = null
	for p in asked:
		var r = ResourceLoader.load_threaded_get(p)
		_preloaded.append(r)
		if p == ARENA_SCENE:
			arena_packed = r as PackedScene
	if is_instance_valid(loading):
		loading.call("set_step", 0.72, "BUILDING THE MAP")
	await _prebuild_map(my_load)
	if my_load != _arena_loads:
		return
	if DisplayServer.get_name() != "headless":
		await _prebuild_looks(my_load)
	if my_load != _arena_loads:
		return
	if is_instance_valid(loading):
		loading.call("set_step", 0.75, "BUILDING THE MAP")
	await get_tree().process_frame  # draw that before the build's long frame
	await get_tree().process_frame
	if test_load_delay_s > 0.0:
		await get_tree().create_timer(test_load_delay_s, true).timeout
	if my_load != _arena_loads:
		return
	if arena_packed != null:
		get_tree().change_scene_to_packed(arena_packed)
	else:
		get_tree().change_scene_to_file(ARENA_SCENE)

## T782 (user 2026-12-16: "Loading screen is still not smooth; there's a loading bar, but the ship freezes during parts
## of it."): the map is most of the arena's one long build frame (Badlands' build ~2.7 s, Caldera / Forest / Swamp
## ~1 s), so a real match builds it off the tree on a worker thread while the loading screen keeps animating -- build,
## surface detail, the draw merge -- and the arena adopts it (take_prebuilt_map). Not headless: the dummy renderer's
## RID tables aren't thread-safe (T758); test peers build it in Arena._ready as before.
var _prebuilt_map: Node = null
var prebuilt_maps := 0  # probe: how many maps a worker thread built
var _prebuilds := 0      # the newest _prebuild_map call keeps its map (two title visits share one _arena_loads)

func _arena_map_path() -> String:  # the map Arena._ready will load (SP: setup_sp_match puts sp_map_def back first)
	var md = loadout.get("sp_map_def", loadout.get("map_def")) if mp_active_match.get("roster", []).is_empty() \
			else loadout.get("map_def")
	return String(md.scene_path) if md != null and md.get("scene_path") else "res://scenes/maps/MathTemple.tscn"

## T825 (user 2026-12-30: "Starfield is a little laggy"): the squads' mech and gun models, made one a frame while the
## stars move -- the arena made them all in its one long frame. Both are kept for the session (MechVisuals._merged,
## WeaponVisuals._meshes), so a pilot's second mech doesn't drop frames mid-match either.
func _prebuild_looks(my_load: int) -> void:
	var done := {}
	for e in mp_active_match.get("roster", []):
		for sq in e.get("squad", []):
			var path = sq.get("mech", "")
			var md: Resource = load(path) if path is String and safe_res(path, "res://resources/mechs/", ".tres") else null
			if md == null or not md.get("scene"):
				continue
			var guns: Array = Array(sq.get("weapons", [])).map(func(g): return str(g))
			for i in md.weapon_slots.size():
				if i >= guns.size():
					guns.append("")
				if guns[i] == "" and md.weapon_slots[i].weapon_scene != null:
					guns[i] = md.weapon_slots[i].weapon_scene.resource_path
			for p in [path] + guns:
				var key := "%s@%s" % [p, md.weapon_scale if p != path else 0.0]
				if done.has(key) or (p != path and not safe_res(p, "res://scenes/weapons/", ".tscn")):
					continue
				done[key] = true
				var t0 := Time.get_ticks_usec()
				if p == path:
					var m: Node = md.scene.instantiate()
					MechVisuals.apply(m, md.display_name)
					m.free()
				else:
					var w: Node = (load(p) as PackedScene).instantiate()
					load("res://scripts/WeaponVisuals.gd").apply(w, md.weapon_scale)
					w.free()
				if Time.get_ticks_usec() - t0 > 3000:  # it wasn't made already
					await get_tree().process_frame
					if my_load != _arena_loads:
						return

var _build_task := -1    # the worker building it, -1: none
var _building: Node = null  # ... and what it builds

## T826: the game closed mid-build never ended -- the worker waits for this thread to serve its rendering calls, the
## engine's exit for the worker. So the build is seen through first (a second or two at most).
func _exit_tree() -> void:
	if _build_task < 0:
		return
	while not WorkerThreadPool.is_task_completed(_build_task):
		RenderingServer.force_sync()
	WorkerThreadPool.wait_for_task_completion(_build_task)
	_build_task = -1
	_building.free()  # its _prebuild_map never resumes

func _prebuild_map(my_load: int, path := "") -> void:  # T792: the title reel names its next map
	if is_instance_valid(_prebuilt_map):
		_prebuilt_map.free()
	_prebuilt_map = null
	if DisplayServer.get_name() == "headless":
		return
	_prebuilds += 1
	var mine := _prebuilds
	if path == "":
		path = _arena_map_path()
	var map: Node = (load(path) as PackedScene).instantiate()
	var task := WorkerThreadPool.add_task(func() -> void:
		map.build()
		map.add_surface_detail()
		map.merge_static_meshes())
	_build_task = task
	_building = map
	# the worker's mesh / texture calls queue for the main thread, which serves them only when it flushes the
	# RenderingServer queue (once a frame by itself: ~1000 calls = ~1000 frames). So it flushes nonstop for most of
	# each frame, then lets the frame (the loading screen) draw.
	while not WorkerThreadPool.is_task_completed(task):
		var until := Time.get_ticks_usec() + 12000
		while Time.get_ticks_usec() < until and not WorkerThreadPool.is_task_completed(task):
			RenderingServer.force_sync()
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	if _build_task == task:
		_build_task = -1
	if my_load != _arena_loads or mine != _prebuilds:  # a newer load / build took over
		map.free()
		return
	map.set_meta("prebuilt_path", path)
	_prebuilt_map = map
	prebuilt_maps += 1

## Arena._ready: the map built for `path`, or null (none, or built for another map: dropped).
func take_prebuilt_map(path: String) -> Node:
	var m := _prebuilt_map
	_prebuilt_map = null
	if is_instance_valid(m) and String(m.get_meta("prebuilt_path", "")) != path:
		m.free()
		m = null
	return m if is_instance_valid(m) else null

## T754: does the arena being built drop its mechs in pods? Real matches (load_arena) do; an arena a probe makes
## doesn't, nor a harness run unless it asks (harness_drop_pods) -- their scripts and oracles act from tick 0.
var arena_drops := false
var harness_drop_pods := false

func take_arena_drops() -> bool:
	var d := (arena_drops and not (has_node("MPHarness") and not harness_drop_pods)) or force_drops
	arena_drops = false
	return d

var force_drops := false  # probe seam: the next arenas drop whatever made them

## The session ended (host lost, join failed, we left): a match still loading must not open any more -- its roster is
## gone, so its Arena came up as a single-player match over the title -- nor a dead late join's state wait for the next.
func _cancel_load() -> void:
	_arena_loads += 1
	if is_instance_valid(loading):
		loading.queue_free()
	loading = null
	_preloaded.clear()
	if is_instance_valid(_prebuilt_map):
		_prebuilt_map.free()
	_prebuilt_map = null
	late_join = null
	arena_drops = false
	_await_id += 1  # nor does anyone wait to go live with it
	_await_acks.clear()
	_await_then = Callable()

## T752: the arena is built -- the loading screen stays up till `ready` (the nav bake), then goes. Drops the preloads.
func arena_built(ready: Callable) -> void:
	_preloaded.clear()
	if is_instance_valid(loading):
		loading.call("hold_until", ready, "PREPARING THE BATTLEFIELD")

# Server broadcasts this; all peers store match data and change scene (V40).
@rpc("authority", "call_local", "reliable")
func _rpc_match_start(map_path: String, roster: Array, match_seed: int, mode: String) -> void:
	if multiplayer.is_server():
		# T159: stream nothing until every client has loaded Arena (it acks from Arena._ready);
		# set up before any ack can arrive.
		mp_live = false
		_acks_are_arena = true
		_left_arena = false  # T729
		_stream_peers.clear()  # T511: each client streams from its own ack
		server_await_clients(func() -> void:
			mp_live = true
			mp_went_live.emit(), Array(multiplayer.get_peers()) + [multiplayer.get_unique_id()])
	else:
		host_in = false
		server_heard = true  # T511: the server sent us this -- it has us connected (B101), so our input may
		# flow before any snapshot (the snapshots now wait for that input or our ack: no deadlock)
	_sync_next_match()
	mp_active_match = {
		"map_path":   map_path,
		"roster":     roster,
		"match_seed": match_seed,
		"mode":       mode,  # T285
	}
	# Keep SP loadout map_def in sync so Arena SP path still works.
	if safe_res(map_path, "res://resources/maps/", ".tres"):  # V61
		var md = ResourceLoader.load(map_path)
		if md != null:
			loadout["map_def"] = md
	load_arena()  # T752

# ---- Ready toggle (T114) ----

func _apply_ready(peer_id: int, ready: bool) -> void:
	if not mp_lobby["peers"].has(peer_id):
		net_refuse(peer_id, "ready: not in the lobby")
		return
	mp_lobby["peers"][peer_id]["ready"] = ready
	if ready:
		mp_lobby["peers"][peer_id].erase("sitting_out")  # T400: back in
	broadcast_lobby()

# T476 (HUMAN_FOUND 2026-11-18/19: "Team selection" / "Multiplayer should allow picking teams"): a
# player's team wish -- -1 AUTO, 0 A, 1 B -- kept in its lobby entry; the roster honors it while the
# team has room (Lobby._build_roster). Client input: clamped, rate-limited, lobby members only.
func _apply_team(peer_id: int, pref: int) -> void:
	if not mp_lobby["peers"].has(peer_id):
		net_refuse(peer_id, "team: not in the lobby")
		return
	mp_lobby["peers"][peer_id]["team_pref"] = clampi(pref, -1, 1)
	broadcast_lobby()

@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_team(pref: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if net_rate_ok(sender, "team", 4):
		_apply_team(sender, pref)

# T556: F9 = "that was weird, look here". The moment lands in our own recording (if any) and,
# from a client, in the server's (which always records) plus its journal, so a play night's marks
# point straight at the window to examine (tools/mine_sessions.py). Online only; 1 a second.
signal moment_marked
var _mark_ms: int = -1000

func mark_moment() -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	var now := Time.get_ticks_msec()
	if now - _mark_ms < 1000:
		return
	_mark_ms = now
	sync_log_event("mark", "", {"peer": multiplayer.get_unique_id()})
	if not multiplayer.is_server():
		_rpc_mark.rpc_id(1)
	print("[Game] MARK (F9)")
	moment_marked.emit()

@rpc("any_peer", "call_remote", "reliable")
func _rpc_mark() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if net_rate_ok(sender, "mark", 2):
		sync_log_event("mark", "", {"peer": sender})
		print("[Game] MARK from peer %d (%s)" % [sender, Time.get_datetime_string_from_system()])

# Client -> server: toggle ready state (V39, V41).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_ready(ready: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if net_rate_ok(sender, "ready", 4):
		_apply_ready(sender, ready)

# T731 (HUMAN_FOUND: "Going to hangar to pick new mechs should be possible without closing the LAN"; user
# 2026-12-13 on the suggestion: "perfect"): the lobby's HANGAR opens the hangar with the connection up. The
# pilot's lobby row shows [HANGAR] (no READY while there), START waits for it like [STATS] (T729), and coming
# back sends the new squad the usual way (Lobby._ready). ponytail: a dedicated server's idle timer may still
# start without a pilot in the hangar -- it sits out like an unready one and the match start loads its Arena.
var lobby_hangar := false  # this peer is in the hangar it opened from the lobby

func set_lobby_hangar(on: bool) -> void:
	lobby_hangar = on
	if multiplayer.is_server():
		_apply_hangar(multiplayer.get_unique_id(), on)
	else:
		_rpc_set_hangar.rpc_id(1, on)

# Client -> server: in / out of the hangar (V39, V41).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_hangar(on: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if net_rate_ok(sender, "hangar", 4):
		_apply_hangar(sender, on)

func _apply_hangar(peer_id: int, on) -> void:
	if not mp_lobby["peers"].has(peer_id) or not on is bool:
		net_refuse(peer_id, "hangar: not in the lobby / not a bool")
		return
	if on:
		mp_lobby["peers"][peer_id]["hangar"] = true
		mp_lobby["peers"][peer_id]["ready"] = false
	else:
		mp_lobby["peers"][peer_id].erase("hangar")
	broadcast_lobby()

# ---- Bot coordination (V5: absorbed from former AIDirector autoload) ----

var _bot_intents: Dictionary = {}  # bot Node -> {beacon: Node, team: int}

func ai_director_set_intent(bot: Node, beacon: Node, team: int) -> void:
	_bot_intents[bot] = {"beacon": beacon, "team": team}

func ai_director_clear_intent(bot: Node) -> void:
	_bot_intents.erase(bot)

# ---- Match-end lifecycle (T121) ----

signal match_ended_mp(winner_team: int, stats: Array)

var _mp_return_confirmations: Dictionary = {}
var _mp_return_deadline: float = 0.0

@rpc("authority", "call_local", "reliable")
func _rpc_match_end(winner_team: int, stats: Array) -> void:
	SoundManager.stop_music()
	set_mouse_captured(false)
	match_ended_mp.emit(winner_team, stats)
	_update_mp_profile(winner_team, stats)

## Human opponents' pre-match ELOs for a player on `my_team`; bot ELO if none (V36).
## ponytail: bot fallback reads THIS peer's bot_difficulty, so the result table's
## guess for another peer's all-bot match can differ from what that peer applies.
func mp_opp_elos(my_team: int, stats: Array) -> Array:
	var roster: Array = mp_active_match["roster"]
	var opp_elos: Array = []
	for stat in stats:
		var sid: int = stat.get("peer_id", 0)
		if sid == 0:
			continue
		var their_team := -1
		for entry in roster:
			if entry.get("peer_id", 0) == sid:
				their_team = entry.get("team", -1)
				break
		if their_team != my_team and their_team != -1:
			var pe: int = stat.get("pre_elo", 0)
			if pe > 0:
				opp_elos.append(pe)
	if opp_elos.is_empty():
		opp_elos.append(get_bot_elo())
	return opp_elos

## ELO change: average K=32 delta across opponents, floor 100. Shared by the profile
## update and the MP result table (T168) so the shown change is the applied one.
## T285: 1 win, 0.5 draw (winner -1, a death match timing out level), 0 loss.
static func match_result(my_team: int, winner_team: int) -> float:
	return 0.5 if winner_team < 0 else float(winner_team == my_team)

func mp_elo_delta(my_elo: int, opp_elos: Array, result_val: float) -> int:
	var d: float = 0.0
	for opp_elo in opp_elos:
		var expected: float = 1.0 / (1.0 + pow(10.0, float(opp_elo - my_elo) / 400.0))
		d += float(_ELO_K) * (result_val - expected)
	return maxi(100, my_elo + roundi(d / float(opp_elos.size()))) - my_elo

# V36: each peer locally recomputes own ELO/XP/coins from broadcast match result.
func _update_mp_profile(winner_team: int, stats: Array) -> void:
	var my_peer_id := multiplayer.get_unique_id()
	var roster: Array = mp_active_match["roster"]
	# Find own team from roster.
	var my_team := -1
	for entry in roster:
		if entry.get("peer_id", 0) == my_peer_id:
			my_team = entry.get("team", -1)
			break
	if my_team == -1:
		return
	_apply_match(my_team, winner_team, stats, my_peer_id)
	save_profile()

# T207: the result math on a given profile (probes kill_bounty / bot_drops).
# ponytail: borrows `profile` for the call, so the skill/level helpers need no profile arg.
func _apply_match_to(prof: Dictionary, my_team: int, winner_team: int, stats: Array, pid := 0) -> Dictionary:
	var keep := profile
	profile = prof.duplicate(true)
	_apply_match(my_team, winner_team, stats, pid)
	var out := profile
	profile = keep
	return out

## The result's XP: a win 50, a loss / draw 15, x opponents' ELO / own (clamped).
static func result_xp(won: bool, avg_opp_elo: int, my_elo: int) -> int:
	var k := float(avg_opp_elo) / float(maxi(1, my_elo))
	return clampi(roundi(50.0 * k), 25, 200) if won else clampi(roundi(15.0 * k), 5, 50)

## T536 (user 2026-11-20: "Xp during a match is good, have it count healing (of teammates) as well."): XP for
## what a pilot did in the match, from the server's stats entry (V41: never a client's claim) -- a kill 5, a
## beacon capture 5, 1 per 100 damage dealt, 1 per 50 HP healed on teammates (Heron's field repair). An
## active match (4 kills, 3 captures, 2,000 dealt: 55) about doubles a win's 50. Calibration knobs.
const XP_PER_KILL := 5.0
const XP_PER_CAPTURE := 5.0
const XP_PER_DEALT := 0.01
const XP_PER_HEALED := 0.02
static func match_xp(e: Dictionary) -> int:
	return roundi(float(e.get("kills", 0)) * XP_PER_KILL + float(e.get("captures", 0)) * XP_PER_CAPTURE
		+ float(e.get("dealt", 0.0)) * XP_PER_DEALT + float(e.get("healed", 0.0)) * XP_PER_HEALED)

func _apply_match(my_team: int, winner_team: int, stats: Array, my_pid := 0) -> void:
	var won: bool = winner_team == my_team
	var g: String = mp_active_match.get("gauntlet", "")
	if won and g != "" and not (profile.get("gauntlet", []) as Array).has(g):  # T658
		profile["gauntlet"] = (profile.get("gauntlet", []) as Array) + [g]
	if winner_team >= 0:  # T285: a draw is neither (it pays like a loss)
		var wl := "wins" if won else "losses"
		profile[wl] = profile.get(wl, 0) + 1
	var my_elo: int = profile.get("elo", 1000)
	var opp_elos := mp_opp_elos(my_team, stats)
	profile["elo"] = my_elo + mp_elo_delta(my_elo, opp_elos, match_result(my_team, winner_team))
	# XP with avg opponent ELO.
	var avg_opp_elo: int = 0
	for e in opp_elos:
		avg_opp_elo += e
	avg_opp_elo /= opp_elos.size()
	var mine := {}
	for e in stats:
		if my_pid > 0 and int(e.get("peer_id", -1)) == my_pid:
			mine = e
	var xp_gain := result_xp(won, avg_opp_elo, my_elo) + match_xp(mine)  # T536
	xp_gain = roundi(float(xp_gain) * (1.0 + get_skill_effect("xp_bonus")))
	profile["xp"] = profile.get("xp", 0) + xp_gain
	_check_level_up()
	# Coins.
	var base_coins: int = 75 if won else 20
	for e in stats:  # T264: + the coins this player picked up; T364: + what its kills were worth
		if int(e.get("peer_id", -1)) == my_pid and my_pid > 0:
			base_coins += int(e.get("coins", 0)) + int(e.get("kill_coins", 0))
	profile["coins"] = profile.get("coins", 0) + apply_coin_pickup_bonus(base_coins)
	if not mine.is_empty() and get_tree().get_first_node_in_group("tutorial") == null:  # T670: drills aren't a career
		add_career(mine)

## T661 (user 2026-12-09, spare-usage plan item 4: career stats in the hangar): fold this pilot's own entry
## of the server's match stats (V41: never a client's claim) into profile["career"].
func add_career(e: Dictionary) -> void:
	var c: Dictionary = profile.get("career", {})
	c["matches"] = int(c.get("matches", 0)) + 1
	for k in ["kills", "deaths", "captures"]:
		c[k] = int(c.get(k, 0)) + int(e.get(k, 0))
	for k in ["dealt", "healed"]:
		c[k] = float(c.get(k, 0.0)) + float(e.get(k, 0.0))
	c["best_kills"] = maxi(int(c.get("best_kills", 0)), int(e.get("kills", 0)))
	var lives: Dictionary = c.get("lives", {})
	for m in e.get("mechs", []):
		lives[String(m)] = int(lives.get(String(m), 0)) + 1
	c["lives"] = lives
	profile["career"] = c

@rpc("any_peer", "call_remote", "reliable")
func _rpc_ready_for_next() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not mp_lobby["peers"].has(sender):
		net_refuse(sender, "_rpc_ready_for_next: not in the lobby")
		return
	if _mp_return_deadline <= 0.0:  # V61: only from the results (set at match end) -- mid-match it left / ended the match
		net_refuse(sender, "_rpc_ready_for_next: the match isn't over")
		return
	return_peer(sender)

func _confirm_ready_for_next_local() -> void:
	return_peer(multiplayer.get_unique_id())

const LOBBY_SCENE := "res://scenes/ui/Lobby.tscn"
var _left_arena := false  # T729: the server itself is in (or on its way to) the lobby

## T729 (HUMAN_FOUND 2026-12-12: "'Back to lobby' should go immediately, and then players who are still
## looking at the stats should show a thing in the same place as RDY."): BACK TO LOBBY takes that
## player there at once; the rest stay on the results ("stats" in their lobby entry, set at match end)
## until they press it too, or the 30 s deadline (_do_return_to_lobby) sends them all.
func return_peer(pid: int) -> void:
	if not multiplayer.is_server() or _mp_return_confirmations.has(pid):
		return
	_mp_return_confirmations[pid] = true
	if mp_lobby["peers"].has(pid):
		mp_lobby["peers"][pid].erase("stats")
	broadcast_lobby()
	if pid == multiplayer.get_unique_id():
		_server_leave_arena()
	else:
		_stream_peers.erase(pid)  # no more snapshots into an Arena it leaves (the ack won't re-add it)
		get_tree().create_timer(STREAM_DRAIN_S).timeout.connect(func() -> void:  # B61: in-flight ones land first
			if multiplayer.has_multiplayer_peer() and Array(multiplayer.get_peers()).has(pid):
				_rpc_change_scene.rpc_id(pid, LOBBY_SCENE))
	_return_if_all_back()

func _return_if_all_back() -> void:
	for peer_id in mp_lobby["peers"].keys():
		if not _mp_return_confirmations.has(peer_id):
			return
	_do_return_to_lobby()

## The host leaves its Arena alone: nothing streams to the clients still on their results (their mechs
## are frozen, so none sends it anything either).
func _server_leave_arena() -> void:
	if _left_arena:
		return
	_left_arena = true
	mp_live = false
	_stream_peers.clear()
	get_tree().create_timer(STREAM_DRAIN_S).timeout.connect(func() -> void:
		change_scene(LOBBY_SCENE))

## Everyone not back yet goes now (all pressed, the 30 s deadline, or the harness).
func _do_return_to_lobby() -> void:
	_mp_return_deadline = 0.0
	set_process(false)
	var rest := Array(multiplayer.get_peers()).filter(func(p): return not _mp_return_confirmations.has(p))
	_mp_return_confirmations.clear()
	for peer_id in mp_lobby["peers"].keys():
		mp_lobby["peers"][peer_id].erase("stats")
	broadcast_lobby()
	if _left_arena:
		for p in rest:
			_rpc_change_scene.rpc_id(p, LOBBY_SCENE)
	else:
		_left_arena = true
		server_change_scene(LOBBY_SCENE, rest)

## T603: a client mid-close stays in the WebSocket peer list -- and in every broadcast rpc(), each an
## engine "ready_state != STATE_OPEN" error -- until its socket finishes closing, several ticks under
## load. The server drops it at once (autoloads tick before the arena's senders): socket shut now, then
## a poll, which removes it with the usual peer_disconnected. (The server's own closes carry no reason
## text that this could cut off.) ponytail: the one tick in which a send first finds the socket dead
## still logs that tick's sends (0-10 lines in friendly_fire, was up to 21); only a check per send would close it.
func _physics_process(_delta: float) -> void:
	super(_delta)  # SyncLog's tick (harness telemetry)
	var ws := multiplayer.multiplayer_peer as WebSocketMultiplayerPeer
	if ws == null or not multiplayer.is_server():
		return
	var closing := false
	for p in multiplayer.get_peers():
		var wp := ws.get_peer(p)
		if wp != null and wp.get_ready_state() != WebSocketPeer.STATE_OPEN:
			print("[Server] peer %d dropped mid-close (socket state %d)" % [p, wp.get_ready_state()])
			wp.close(-1)
			closing = true
	if closing:
		multiplayer.poll()

func _process(_delta: float) -> void:
	if _mp_return_deadline > 0.0 and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		if Time.get_ticks_msec() * 0.001 >= _mp_return_deadline:
			_do_return_to_lobby()

# ---- mouse capture (T620: the browser's pointer-lock handling is gone with the web build) ----
var _want_captured := false

## T497 / T498 (HUMAN_FOUND 2026-11-19: "In multiplayer, mouse is not freed to pick spawnpoints or exit the
## results screen. Sometimes." / "Back to lobby doesn't work."): while a screen that needs the pointer is
## up (HUD: results, mech picker, spawn picker) nothing captures the mouse -- a possess landing then
## (a respawned mech, a late spawn) took it from under the picker, and the results screen never freed it.
var ui_needs_pointer := false
## The title's reel is on (AttractReel.play .. _finish): its arenas are a backdrop, so nothing captures the pointer and
## Arena leaves the title's music and letterbox alone.
var attract := false
var tutorial_hold_end := false  # T581: a tutorial chapter's match never ends on its own (Match._end_match)

func set_mouse_captured(on: bool) -> void:
	if on and (ui_needs_pointer or attract):
		on = false
	_want_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_F9:
		mark_moment()

func ai_director_intent_count(beacon: Node, team: int) -> int:
	var count := 0
	var stale: Array = []
	for bot in _bot_intents:
		if not is_instance_valid(bot):
			stale.append(bot)
			continue
		var entry: Dictionary = _bot_intents[bot]
		if entry.get("beacon") == beacon and entry.get("team") == team:
			count += 1
	for bot in stale:
		_bot_intents.erase(bot)
	return count

## T750: the soonest OTHER live bot of `team` headed for `beacon` gets there -- seconds at its base walk (INF: none).
func ai_director_first_eta(beacon: Node, team: int, me: Node) -> float:
	var best := INF
	var bp: Vector3 = (beacon as Node3D).global_position
	for bot in _bot_intents:
		if bot == me or not is_instance_valid(bot):
			continue
		var entry: Dictionary = _bot_intents[bot]
		var body = bot.get("pawn") if bot.get("pawn") != null else bot  # intents are keyed by the BotPlayer
		if entry.get("beacon") != beacon or entry.get("team") != team or not (body is Node3D) or not is_instance_valid(body) \
				or body.get("is_dead"):
			continue
		var p: Vector3 = (body as Node3D).global_position
		best = minf(best, Vector2(p.x - bp.x, p.z - bp.z).length() / maxf(float(body.get("base_walk_speed")), 0.1))
	return best

## T611: how many OTHER live bots of `team` headed for `beacon` are nearer it than `pos`.
func ai_director_closer_claimers(beacon: Node, team: int, pos: Vector3, me: Node) -> int:
	var n := 0
	var bp: Vector3 = (beacon as Node3D).global_position
	var mine := pos.distance_to(bp)
	for bot in _bot_intents:
		if bot == me or not is_instance_valid(bot):
			continue
		var entry: Dictionary = _bot_intents[bot]
		var body = bot.get("pawn") if bot.get("pawn") != null else bot  # intents are keyed by the BotPlayer
		if entry.get("beacon") == beacon and entry.get("team") == team and body is Node3D \
				and is_instance_valid(body) and (body as Node3D).global_position.distance_to(bp) < mine:
			n += 1
	return n
