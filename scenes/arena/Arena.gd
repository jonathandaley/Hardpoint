class_name Arena
extends Node3D

const _BlobShadow := preload("res://scripts/BlobShadow.gd")
const MechVisuals = preload("res://scripts/MechVisuals.gd")

@onready var match_node: Node = $BeaconMatch
@onready var hud: CanvasLayer = $HUD
@onready var pause_menu: CanvasLayer = $PauseMenu

var player_mech: CharacterBody3D
var _team_mechs: Array = [[], []]   # mechs per team; player_mech is _team_mechs[0][0]

var _player: Node                   # human player (team 0)
var _players: Array = []            # all Player nodes across both teams
var _spectated_mech: Node = null    # mech whose camera is currently active
var _local_team: int = 0            # local player's team index (set in setup)
var _match_over: bool = false
# T285 death match: each team runs out of lives, last one standing wins; at DM_TIME_S the team
# with more mechs left wins, equal = draw. 15:00 is the user's pick from the measured bot match
# lengths (T338); multiplayer playtests may still move it.
var deathmatch := false
var _countdown_music := false  # T719
const DM_TIME_S := 900.0
# T434 beacon rush (user 2026-11-16): beacons mode, plus a team spawns at any beacon it holds.
# Spawn indices: the map's home points first, then every beacon in map order (same on every peer,
# so a spawn index means the same spot everywhere); a beacon index is OPEN only while held.
var rush := false
var _rush_beacons: Array = []
const RUSH_SPAWN_R := 3.5  # m from the beacon center, inside its 6 m pad ring
var _beacons_captured: Array[int] = [0, 0]
var _captures_by_ri := {}  # T280: roster idx -> beacons its mechs were in the zone for when they flipped
var _disconnected_peers: Dictionary = {}  # peer_id -> true; set on mid-match disconnect
var _peer_slot_used: Dictionary = {}      # peer_id -> Array[bool] of 5 squad slot used flags
var _nav_region: NavigationRegion3D = null
var _movement_logger: Node = null   # MovementLogger instance (not an autoload, owned here)

# Free-floating spectator camera (activated when player mech dies).
var _spec_pivot: Node3D = null
var _spec_arm: SpringArm3D = null
var _spec_cam: Camera3D = null
var _spec_yaw: float = 0.0
var _spec_pitch: float = -0.3

func _ready() -> void:
	# T161 (B46): Arena stays pausable. It used to be PROCESS_MODE_ALWAYS (so Esc
	# could unpause), which every child inherited -- pausing froze nothing. Esc while
	# paused is now handled by PauseMenu (PROCESS_MODE_ALWAYS).
	if not Game.dedicated:  # T541: the local player's Orbital targeting
		var ot: Node = preload("res://scripts/OrbitalTargeting.gd").new()
		ot.name = "OrbitalTargeting"
		ot.set("hud", hud)
		ot.set("arena", self)
		add_child(ot)
	pause_menu.resume_requested.connect(_on_pause_resume)
	pause_menu.quit_requested.connect(_on_pause_quit)
	pause_menu.self_destruct_requested.connect(_on_pause_self_destruct)  # T278
	Game.set_mouse_captured(true)
	# T328 (before release: any screen shape): the match fills the window -- 16:10, 21:9, a tall
	# browser -- instead of letterboxing to 16:9; the HUD lays out from the real visible size.
	# Menus keep the designed 640x360 layout (letterboxed) -- restored in _exit_tree.
	if not Game.attract:  # behind the title: its buttons would jump on a window that isn't 16:9
		get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	# T428: weak graphics cards draw the 3D view at 75 / 50 % of the window (HUD stays sharp)
	get_viewport().scaling_3d_scale = float(Game.settings.get("render_scale", 1.0))
	_apply_map_theme()
	# T315 (user 2026-11-05: remove the FULL shadows option, "I don't want to have to deal with
	# troubleshooting it"): no sun shadows, a blob disc under every mech (T193), always.
	$Sun.shadow_enabled = false
	# T184: SP is a local MP match (Game.start_sp_match); opened directly (tools, F6) = SP defaults
	if Game.mp_active_match["roster"].is_empty():
		Game.setup_sp_match()
	deathmatch = Game.mp_active_match.get("mode", "beacons") == "deathmatch"
	rush = Game.mp_active_match.get("mode", "beacons") == "rush"
	# T210: the map is its own scene (geometry, beacons, spawn points); built after the spawn
	var md = Game.loadout.get("map_def")
	var map_path: String = md.scene_path if md != null and md.get("scene_path") else "res://scenes/maps/MathTemple.tscn"
	var prebuilt: MapScene = Game.take_prebuilt_map(map_path)  # T782: built on a thread behind the loading screen
	_map = prebuilt if prebuilt != null else load(map_path).instantiate()
	_map.name = "Map"
	add_child(_map)
	if deathmatch:  # T285: no beacons -- before anything (bots, HUD, spawns) looks for them
		for b in get_tree().get_nodes_in_group("beacons"):
			b.free()
		match_node.deathmatch = true  # before the HUD is set up (no score bars)
		match_node.time_limit = DM_TIME_S
		# T411 (HUMAN_FOUND: "Deathmatch should count kills instead of mechs remaining, in case team
		# sizes are different."): at the time limit the team with more kills wins (equal: a draw)
		match_node.time_out_winner = func() -> int:
			var a := team_kills(0)
			var b := team_kills(1)
			return 0 if a > b else 1 if b > a else -1
	drops = Game.take_arena_drops()  # T754
	var late = Game.late_join  # T206: joined mid-match, the state came with the handshake
	if late != null:
		_apply_late_state(late)
	else:
		_spawn_mechs_mp()
	if prebuilt == null:
		_map.build()
		_map.add_surface_detail()  # T241
	_map.dress()  # T782: sky / fog / sun (reads nothing build made but itself)
	_map.add_fog_edges()  # T405
	if prebuilt == null and DisplayServer.get_name() != "headless":  # T424: fewer draw calls (servers / test runs draw nothing; ~0.1 s)
		_map.merge_static_meshes()
	_wire_beacons()
	if Game.harness_client_nav and not multiplayer.is_server():
		_create_nav_region()  # T555 seam: a harness bot flies this client's mech -- bake while loading (before the ack), not mid-match
	if late != null:
		_apply_late_beacons(late)
		_setup_late_player(late)
		Game.late_join_ready.call_deferred()  # finish the handshake once the scene is in
	else:
		_setup_players_mp()
		if drops:  # out of play until the match goes live and they drop in (_rpc_start_drops)
			for m in _team_mechs[0] + _team_mechs[1]:
				_stage(m, true)
		if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
			_on_live()
		elif multiplayer.is_server():
			Game.mp_went_live.connect(_on_live, CONNECT_ONE_SHOT)
			Game.mp_client_in.connect(_on_client_in)
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		pass  # SP: no clients to stream snapshots to
	elif multiplayer.is_server():
		_start_snapshot_timer()
	elif late == null and not Game.test_skip_arena_ack:  # T511 seam: ack_lost drops it
		Game._rpc_transition_ack.rpc_id(1)  # T159: Arena loaded, server may stream
	Game.match_ended_mp.connect(_on_mp_match_ended)
	Game.mp_peer_disconnected.connect(_on_peer_disconnected_in_match)
	if multiplayer.is_server():  # bots (the only nav users) run server-side (T40); SP = offline server
		_create_nav_region()
	match_node.match_ended.connect(_on_match_ended)
	match_node.start()
	if multiplayer.is_server():
		Game.host_arena_in()
	# MovementLogger: a CSV + a stuck-% analysis per match, never pruned. T389: debug runs
	# only (the editor binary / project folder), never a shipped release.
	if not Game.dedicated and OS.is_debug_build():  # T387: not on a server that runs for weeks
		_movement_logger = load("res://autoloads/MovementLogger.gd").new()
		add_child(_movement_logger)
		_movement_logger.start_session()
	if not Game.attract:  # the title's theme plays on over its reel
		SoundManager.play_music("match", true, "combat")  # T719: the combat loop rides along, silent till shots
	if is_instance_valid(Game.loading) and DisplayServer.get_name() != "headless":
		var warm := preload("res://scripts/ShaderWarmup.gd").new()  # T829: what drops in is drawn once behind the loading screen
		warm.name = "ShaderWarmup"
		warm.setup(_team_mechs[0] + _team_mechs[1])
		add_child(warm)
	Game.arena_built(func() -> bool:  # T752: the loading screen waits for the bots' nav (a client has none)
		return not has_node("ShaderWarmup") and (_nav_region == null or not is_instance_valid(_nav_region) \
				or (not _nav_region.is_baking() and _nav_region.navigation_mesh.get_polygon_count() > 0)))
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer and not Game.attract:
		Game._session_start()  # T828: RECORD MATCHES recorded hosted / joined games only
	print("[Arena] Match started. Score to drain: %d" % match_node.score_limit)



var _overhead_cam: Camera3D

func _exit_tree() -> void:
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		Game._session_stop()  # T828: however the match was left
	get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP  # T328: menus letterbox
	get_viewport().scaling_3d_scale = 1.0  # T428: the hangar stays full resolution

func _apply_map_theme() -> void:
	var map_def = Game.loadout.get("map_def")
	if map_def == null:
		return
	var we: WorldEnvironment = $WorldEnvironment
	if we == null or we.environment == null:
		return
	we.environment.ambient_light_color  = map_def.ambient_color
	we.environment.ambient_light_energy = map_def.ambient_energy

func _toggle_overhead() -> void:
	if _overhead_cam == null:
		_overhead_cam = Camera3D.new()
		_overhead_cam.position = Vector3(0, 160, 0)
		_overhead_cam.rotation_degrees = Vector3(-90, 0, 0)
		_overhead_cam.far = 350.0
		add_child(_overhead_cam)
	_overhead_cam.current = not _overhead_cam.current

# Perpendicular to the SW-NE team axis; mechs fan out along this direction.

# V61: rosters and late-join state reach a client from the server, so the paths in them are
# only ever loaded from the game's own mech / weapon folders (null = refused).
static func _load_mech_def(path) -> Resource:
	return ResourceLoader.load(path) if Game.safe_res(path, "res://resources/mechs/", ".tres") else null

func _slots_with_weapon_paths(slots: Array, weapon_paths: Array) -> Array:
	if weapon_paths.is_empty():
		return slots
	var result: Array = []
	for i in slots.size():
		if i < weapon_paths.size() and weapon_paths[i] != "":
			var scene: PackedScene = ResourceLoader.load(weapon_paths[i]) if Game.safe_res(weapon_paths[i], "res://scenes/weapons/", ".tscn") else null
			if scene != null:
				var s = slots[i].duplicate()
				s.weapon_scene = scene
				result.append(s)
			else:
				result.append(slots[i])
		else:
			result.append(slots[i])
	return result

var _map: MapScene = null  # T210: the map scene (MapDef.scene_path)
const DEBUG_OVERHEAD := false  # F5 overhead camera (was DEBUG_PENROSE)

# T203/T210: the map's spawn points for `team` (world positions).
func spawn_points(team: int) -> Array:
	var p: Array = _map.spawn_points(team).duplicate()
	for b in _rush_beacons:
		p.append((b as Node3D).global_position)
	return p

## T434: may `team` spawn at index `i` now? Home points always; a beacon only while the team
## holds it and no enemy is contesting it. Server decides; the picker shows the same.
func spawn_open(team: int, i: int) -> bool:
	var n: int = _map.spawn_points(team).size()
	if i < 0 or i >= n + _rush_beacons.size():
		return false
	if i < n:
		return true
	var b: Node = _rush_beacons[i - n]
	return int(b.get("owner_team")) == team and int(b.get("state")) != 3  # Beacon.State.CONTESTED

## T501 (user 2026-11-19: "you can spawn into a beacon even if it becomes contested after you click
## (don't do the \"spawn at home\", that's very annoying. If there's a fatal error, return to the
## picker)"): a pick stands while the team still owns the beacon, contested or not.
func spawn_owned(team: int, i: int) -> bool:
	var n: int = _map.spawn_points(team).size()
	if i < 0 or i >= n + _rush_beacons.size():
		return false
	return i < n or int(_rush_beacons[i - n].get("owner_team")) == team

## The spawn picker's points: closed ones null (indices kept).
func spawn_choices(team: int) -> Array:
	var p := spawn_points(team)
	for i in p.size():
		if not spawn_open(team, i):
			p[i] = null
	return p

## Where mech `idx` of a `count`-strong team stands at `spawn`: a line across the facing (team 1
## mirrored, which keeps the pre-T203 slot order), `spawn_spacing` apart, kept clear by the map (T358).
func spawn_position(team: int, idx: int, count: int, spawn: int) -> Vector3:
	var base: Vector3 = spawn_points(team)[spawn]
	if spawn >= _map.spawn_points(team).size():  # T434: a beacon -- round its pad, lane by lane
		var a := TAU * float(idx) / float(maxi(count, 1))
		return base + Vector3(cos(a), 0.0, sin(a)) * RUSH_SPAWN_R
	var perp := Basis(Vector3.UP, deg_to_rad(_spawn_facing(base))).x * (1.0 if team == 0 else -1.0)
	var perp_offset: float = (float(idx) - float(count - 1) * 0.5) * float(_map.get("spawn_spacing"))
	return _map.clamp_spawn(Vector3(base.x + perp.x * perp_offset, 0.0, base.z + perp.z * perp_offset))

func _spawn_facing(base: Vector3) -> float:
	var to_c: Vector2 = _map.center - Vector2(base.x, base.z)
	return rad_to_deg(atan2(-to_c.x, -to_c.y))  # face the map center

func _spawn_one_mech(mech_def, team: int, idx: int, count: int, weapon_paths: Array = [], mech_name := "",
		spawn := 0) -> CharacterBody3D:
	var base: Vector3 = spawn_points(team)[spawn]
	var facing_y: float = _spawn_facing(base)
	if spawn >= _map.spawn_points(team).size():
		# T496 (HUMAN_FOUND 2026-11-19: "On spawning at a beacon should face toward enemy side"): a
		# beacon pad can sit on or past the center -- face the enemy's base instead
		var foe: Vector3 = _map.spawn_points(1 - team)[0]
		facing_y = rad_to_deg(atan2(-(foe.x - base.x), -(foe.z - base.z)))
	var at := spawn_position(team, idx, count, spawn)
	var sx: float = at.x
	var sz: float = at.z
	var m: CharacterBody3D = mech_def.scene.instantiate()
	m.name = mech_name if mech_name != "" else "Mech_%d_%d" % [team, idx]
	m.set_meta("spawn", [mech_def.resource_path, weapon_paths])  # T206: rebuilt by late joiners
	m.position = Vector3(sx, _ground_y(sx, sz) + 1.0, sz)
	if spawn >= _map.spawn_points(team).size():  # T434: beacon pads can sit above the map formula
		m.position.y = _ground_y(sx, sz, base.y) + 1.0
	m.rotation_degrees = Vector3(0, facing_y, 0)
	m.team = team
	m.scale = Vector3.ONE * mech_def.body_scale
	m.max_health = mech_def.max_health
	m.base_walk_speed = mech_def.walk_speed
	m.turn_acceleration = mech_def.turn_acceleration
	m.leg_rotation_speed = mech_def.leg_rotation_speed
	MechVisuals.apply(m, mech_def.display_name)
	add_child(m)
	# T193 blob disc under each mech (T315: the only shadow mode now)
	var blob := MeshInstance3D.new()
	blob.set_script(_BlobShadow)
	blob.radius = 1.1 * mech_def.body_scale
	m.add_child(blob)
	m.configure_legs(mech_def.leg_hip_sweep, mech_def.leg_bob_magnitude, mech_def.leg_cycle_rate, mech_def.class_tag)
	m.configure_shield(mech_def.has_shields, mech_def.shield_max_hp)
	m.gun_tilt_max = mech_def.gun_tilt_max  # T569
	m.configure_energy_shield(mech_def.has_energy_shield, mech_def.energy_shield_max_hp,
		mech_def.energy_shield_regen_rate, mech_def.energy_shield_regen_delay)
	m.weapon_scale = mech_def.weapon_scale
	m.configure_weapons(_slots_with_weapon_paths(mech_def.weapon_slots, weapon_paths))
	m.configure_abilities(mech_def.abilities)
	m.invincible = mech_def.invincible
	_team_mechs[team].append(m)
	if multiplayer.is_server():
		m.died.connect(_on_mech_killed.bind(m))  # T324
	return m

# T324 (HUMAN_FOUND 2026-11-05 late: a small kill readout under the ability marker): the server
# names killer and victim by roster entry to every peer; each HUD shows the callsigns.
func _on_mech_killed(m: Node) -> void:
	var killer = m.get("last_attacker")  # untyped: may be freed
	var kri: int = int(killer.get("roster_idx")) if is_instance_valid(killer) else -1
	# T362 / T364 (user 2026-11-09: kills "tracked separately", coins paid at match end; "Bots coin
	# values are good, but players are 0: and both players and bots are worth extra coins depending
	# on what they've killed this life"): the server counts the killer's kill and the victim's worth
	# (kill_coins: base + bounty) for its pilot -- paid with the match result -- and the killer's
	# bounty grows by KILL_BOUNTY_SHARE of it. A new life is a new mech: its bounty starts at 0.
	if is_instance_valid(killer) and killer.get("team") != m.get("team"):
		var worth := kill_coins(m)
		kills_by_ri[kri] = int(kills_by_ri.get(kri, 0)) + 1
		kill_coins_by_ri[kri] = int(kill_coins_by_ri.get(kri, 0)) + worth
		killer.set("bounty", int(killer.get("bounty")) + roundi(worth * KILL_BOUNTY_SHARE))
	_rpc_kill_feed.rpc(int(m.get("roster_idx")), kri)

@rpc("authority", "call_local", "reliable")
func _rpc_kill_feed(victim_ri: int, killer_ri: int) -> void:
	var roster: Array = Game.mp_active_match["roster"]
	var info := func(ri: int) -> Array:  # [name, on our team]
		if ri < 0 or ri >= roster.size():
			return ["", false]
		return [str(roster[ri].get("name", "")), int(roster[ri].get("team", -1)) == _local_team]
	var v: Array = info.call(victim_ri)
	var k: Array = info.call(killer_ri)
	if v[0] != "":
		hud.add_kill(k[0], k[1], v[0], v[1])

func _spawn_mechs_mp() -> void:
	var roster: Array = Game.mp_active_match["roster"]
	var team_counts := [0, 0]
	for entry in roster:
		var t: int = entry["team"]
		if t == 0 or t == 1:
			team_counts[t] += 1
	var team_idx := [0, 0]
	var bot_start_idx := [0, 0]  # T281
	for ri in roster.size():
		var entry: Dictionary = roster[ri]
		var t: int = entry["team"]
		if t < 0 or t >= 2:
			continue
		var squad: Array = entry["squad"]
		if squad.is_empty():
			push_error("[Arena] MP: empty squad for peer %d" % entry["peer_id"])
			continue
		var mech_path: String = squad[0].get("mech", "")
		var mech_def = _load_mech_def(mech_path)
		if mech_def == null:
			push_error("[Arena] MP: cannot load mech_def '%s'" % mech_path)
			continue
		var wpn_paths: Array = squad[0].get("weapons", [])
		# T281 (HUMAN_FOUND 2026-11-05: "Bots should pick spawnpoints instead of all spawning
		# together"): match-start bots go round-robin over their team's spawn points (humans
		# start at the first and choose in the start pick). Roster order is the same on every
		# peer, so every peer places them alike.
		var sp := 0
		if entry["peer_id"] == 0:
			sp = bot_start_idx[t] % _map.spawn_points(t).size()  # home points only (T434)
			bot_start_idx[t] += 1
		var m: CharacterBody3D = _spawn_one_mech(mech_def, t, team_idx[t], team_counts[t], wpn_paths, "", sp)
		m.owner_peer_id = entry["peer_id"]
		m.roster_idx = ri
		_apply_skills(m)
		if entry["peer_id"] != 0 and entry["peer_id"] == multiplayer.get_unique_id() and player_mech == null:
			player_mech = m
		if entry["peer_id"] != 0:
			_peer_slot_used[entry["peer_id"]] = [true, false, false, false, false]
			if _picks_at_start(squad):
				_stage(m, true)  # T279: unseen until its pilot keeps it (or the pick times out)
				m.set_meta("picking", true)
		team_idx[t] += 1

func _setup_players_mp() -> void:
	var roster: Array = Game.mp_active_match["roster"]
	var my_id: int = multiplayer.get_unique_id()
	var team_idx := [0, 0]
	for ri in roster.size():
		var entry: Dictionary = roster[ri]
		var t: int = entry["team"]
		if t < 0 or t >= 2:
			continue
		var mech: CharacterBody3D = _team_mechs[t][team_idx[t]]
		var tidx: int = team_idx[t]
		team_idx[t] += 1
		if entry["peer_id"] == 0:
			# T198: bots burn through their squads like humans (5 lives, server respawns)
			var bp := _spawn_bot_player(mech, t, tidx)
			bp.set("lives", _squad_lives(entry))
			if multiplayer.is_server():
				mech.died.connect(_on_bot_mech_died.bind(bp, ri))
				mech.died.connect(_on_bot_drop.bind(mech))  # T264
		elif entry["peer_id"] == my_id:
			# T127: squad lives -- count valid slots and set lives; wire squad picker.
			_make_local_player(t, _squad_lives(entry), mech)
		else:
			var p := Node.new()
			p.set_script(load("res://scripts/Player.gd"))
			p.name = "RemotePlayer_%d" % entry["peer_id"]
			p.set("team", t)
			add_child(p)
			var net_input := Node.new()
			net_input.set_script(load("res://scripts/NetworkInputSource.gd"))
			p.add_child(net_input)
			p.set("input_source", net_input)
			p.call("possess", mech)
			mech.died.connect(Callable(p, "on_pawn_destroyed"))
			_players.append(p)
			# T127: set remote player lives from squad valid slot count.
			p.set("lives", _squad_lives(entry))
	# T122: HUD perspective — team-relative (own=green/blue, opp=red) regardless of server team id.
	if player_mech != null and _player != null:
		_setup_hud(_player.get("team"), player_mech)
		for weapon in player_mech.get_weapons():
			if weapon.has_signal("hit_confirmed"):
				weapon.hit_confirmed.connect(hud.register_hit)
			weapon.reload_done.connect(hud.register_reload)  # T717
		player_mech.damaged.connect(hud.show_damage)
		_open_start_pick.call_deferred()
	elif not multiplayer.is_server() and Game.late_join == null:
		_late_spectate.call_deferred(0)  # T400: in the lobby but not in this match (sat out): watch it

# The local human: Player node + keyboard/mouse input + pilot; flies `mech` when given
# (null = a late rejoiner whose mech is gone: the picker or spectating follows).
func _make_local_player(t: int, lives: int, mech: Node) -> void:
	_player = Node.new()
	_player.set_script(load("res://scripts/Player.gd"))
	_player.name = "Player"
	_player.set("team", t)
	add_child(_player)
	var input := Node.new()
	input.set_script(load("res://scripts/PlayerInputSource.gd"))
	_player.add_child(input)
	_player.set("input_source", input)
	var pilot := Node.new()
	pilot.set_script(load("res://scripts/Pilot.gd"))
	pilot.set("pilot_name", Game.profile.get("pilot_name", "Pilot"))
	_player.add_child(pilot)
	_player.set("pilot", pilot)
	_players.append(_player)
	_player.set("lives", lives)
	hud.squad_slot_selected.connect(_on_squad_slot_selected)
	hud.spawn_back.connect(func() -> void: _pending_slot = -1)  # T322
	hud.spawn_selected.connect(_on_spawn_selected)
	if mech == null:
		return
	_player.call("possess", mech)
	mech.make_camera_current()
	mech.died.connect(Callable(_player, "on_pawn_destroyed"))
	_spectated_mech = mech
	mech.died.connect(_on_spectated_mech_died)
	mech.died.connect(_on_local_mech_died_mp)

## T217: (alive, total) players on `team`: one per roster entry however many mechs it
## has used; alive = its current mech is in the fight.
# T332: every mech flies with its own pilot's skills (the roster entry: players' sanitized,
# ELITE bots' named builds), applied alike on every peer -- before, only SP applied them, and
# MP regen / ability recharge read the server's own profile for everyone.
func _apply_skills(m: Node) -> void:
	var roster: Array = Game.mp_active_match["roster"]
	var ri: int = int(m.get("roster_idx"))
	if ri >= 0 and ri < roster.size():
		m.set("pilot_skills", roster[ri].get("skills", {}))
	m.call("apply_pilot_skills")

# T285: alive + unspent squad mechs of `team` (Player.lives counts the live one). Server.
## T411: kills scored by `team`'s pilots this match (server: kills_by_ri, T364).
func team_kills(team: int) -> int:
	var roster: Array = Game.mp_active_match["roster"]
	var n := 0
	for ri in kills_by_ri:
		if int(ri) >= 0 and int(ri) < roster.size() and int(roster[int(ri)].get("team", -1)) == team:
			n += int(kills_by_ri[ri])
	return n

func team_counts(team: int) -> Vector2i:
	var roster: Array = Game.mp_active_match["roster"]
	var out := Vector2i.ZERO
	for ri in roster.size():
		if int(roster[ri].get("team", -1)) != team:
			continue
		out.y += 1
		for m in _team_mechs[team]:
			if is_instance_valid(m) and m.roster_idx == ri and not m.is_dead and m.visible:
				out.x += 1
				break
	return out

# HUD bars, beacons and minimap from `team`'s side, following `mech` (own or spectated).
func _setup_hud(team: int, mech: Node) -> void:
	_local_team = team
	Game.local_team = team  # T506: beacons / dots / score bars color from this side
	for b in get_tree().get_nodes_in_group("beacons"):
		b.call("_update_visuals")
	hud.arena = self  # T217: team counts
	hud.setup(match_node, mech, team)
	var ally_mechs: Array = []
	for m in _team_mechs[team]:
		if m != mech:
			ally_mechs.append(m)
	hud.setup_bot_bars(_team_mechs[1 - team])
	hud.setup_ally_bars(ally_mechs)
	hud.setup_beacon_bars(get_tree().get_nodes_in_group("beacons"))
	hud.setup_minimap(self, team, _map.center, _map.minimap_half,
		_map.minimap_outline(), get_tree().get_nodes_in_group("beacons"))











func _wire_beacons() -> void:
	for child in _map.get_children():
		if child.is_in_group("beacons"):
			var n3d := child as Node3D
			n3d.position.y = _map.ground_y(n3d.position.x, n3d.position.z)
			match_node.register_beacon(child)
			child.captured.connect(_on_beacon_captured.bind(child))
			if rush:
				_rush_beacons.append(child)

# T280 (HUMAN_FOUND 2026-11-05: the match-end capture count was wrong, "everyone on each team
# gets counted for every beacon"): the team total stays, and each pilot is credited only for
# the beacons its mechs stood in when they flipped (server; captures run there).
func _on_beacon_captured(team: int, beacon: Node) -> void:
	_beacons_captured[team] += 1
	var credited := {}
	for body in (beacon.get("_capturers") as Dictionary).get(team, []):
		if is_instance_valid(body) and not body.get("is_dead") and body.get("roster_idx") != null:
			var ri: int = int(body.get("roster_idx"))
			if ri >= 0 and not credited.has(ri):
				credited[ri] = true
				_captures_by_ri[ri] = int(_captures_by_ri.get(ri, 0)) + 1

# Attach a NavigationAgent3D directly to the mech so path queries use its position.
func _add_nav_agent(mech: Node) -> void:
	var nav_agent := NavigationAgent3D.new()
	nav_agent.name = "NavAgent"
	nav_agent.path_desired_distance = 1.5
	nav_agent.target_desired_distance = 2.5
	mech.add_child(nav_agent)

func _spawn_bot_player(mech: CharacterBody3D, team: int, idx: int) -> Node:
	_add_nav_agent(mech)

	var p := Node.new()
	p.set_script(load("res://scripts/Player.gd"))
	p.name = "BotPlayer_%d_%d" % [team, idx]
	p.set("team", team)
	add_child(p)
	var ai_input := Node.new()
	ai_input.set_script(load("res://scripts/AIInputSource.gd"))
	# T169: unique per bot. Unset, every bot seeded 0 ^ match_seed -> one shared RNG
	# stream -> the same role for all (all defenders ~1 match in 4: bots camp own beacons).
	ai_input.bot_id = 1 + team * 100 + idx  # set before add_child: _ready seeds from it
	var roster: Array = Game.mp_active_match.get("roster", [])  # T350: an Elite pilot's style
	var ri: int = int(mech.get("roster_idx"))
	if ri >= 0 and ri < roster.size():
		ai_input.set("personality", (roster[ri].get("personality", {}) as Dictionary).duplicate())
		if int(roster[ri].get("difficulty", -1)) >= 0:  # T476: the host set this slot's difficulty
			ai_input.set("difficulty", int(roster[ri]["difficulty"]))
	p.add_child(ai_input)
	p.set("input_source", ai_input)
	p.call("possess", mech)
	mech.died.connect(Callable(p, "on_pawn_destroyed"))
	_players.append(p)
	return p

## T751 (user 2026-12-14: "Before spawning, should not spectate a teammate who spawned first."): a player with lives
## left is waiting to spawn, not spectating -- the camera stays on its own death (the pod ride) under the starfield
## picker; following teammates is for a player out of lives (or with no mech at all).
func _waiting_to_spawn() -> bool:
	return _player != null and int(_player.get("lives")) > 0

func _on_spectated_mech_died() -> void:
	if _match_over or _waiting_to_spawn():
		return
	var m := _live_mate(_spectated_mech)
	if m != null:
		_switch_spectator(m)

## T516 (user 2026-11-19: "sometimes when you spectate and it dies you just stare at empty space where
## the mech died. Tab doesn't change anything."): a teammate worth watching -- in play and not dead
## (`visible` alone let the camera hop onto one still in its death fall); null if none.
func _live_mate(skip: Node = null) -> Node:
	for m in _team_mechs[_local_team]:
		if is_instance_valid(m) and m.visible and not m.get("is_dead") and m != skip:
			return m
	return null

## T516: while we have no live mech of our own, a dead / gone spectated mech is swapped for a live
## teammate as soon as there is one (the death signal fires once; a mate may only respawn later).
func _spectate_fallback() -> void:
	if _match_over or _spec_pivot == null or _waiting_to_spawn():  # T751
		return
	if is_instance_valid(player_mech) and not player_mech.get("is_dead"):
		return
	if is_instance_valid(_spectated_mech) and not _spectated_mech.get("is_dead"):
		return
	var m := _live_mate()
	if m != null:
		_switch_spectator(m)

func _create_spectator_camera() -> void:
	_spec_pivot = Node3D.new()
	_spec_arm = SpringArm3D.new()
	_spec_arm.spring_length = 5.0
	_spec_arm.collision_mask = 1
	_spec_arm.position = Vector3.ZERO
	_spec_pivot.add_child(_spec_arm)
	_spec_cam = Camera3D.new()
	_spec_cam.position = Vector3(0, 0, 5)
	_spec_arm.add_child(_spec_cam)
	add_child(_spec_pivot)

func _switch_spectator(m: Node) -> void:
	if _spectated_mech != null and is_instance_valid(_spectated_mech):
		if _spectated_mech.died.is_connected(_on_spectated_mech_died):
			_spectated_mech.died.disconnect(_on_spectated_mech_died)
	_spectated_mech = m
	if _spec_pivot == null:
		_create_spectator_camera()
		# Initialize yaw from the mech's current facing so there is no jump.
		var torso: Node3D = m.get_node_or_null("Torso")
		_spec_yaw = torso.global_rotation.y if torso else m.global_rotation.y
	_spec_cam.make_current()
	m.died.connect(_on_spectated_mech_died)
	hud.start_spectating(m)

func _cycle_spectator() -> void:
	var alive: Array = []
	for m in _team_mechs[_local_team]:
		if is_instance_valid(m) and m.visible and not m.get("is_dead"):  # T516: never onto a dead one
			alive.append(m)
	if alive.is_empty():
		return
	var idx: int = alive.find(_spectated_mech)  # -1 (watching a dead one) -> the first live mate
	if idx >= 0 and alive.size() == 1:
		return
	_switch_spectator(alive[(idx + 1) % alive.size()])

func _process(_delta: float) -> void:
	_check_host_silence()  # T214
	# T719: deathmatch's last minute gets its own track (the HUD clock's sum; elapsed is synced to clients)
	if deathmatch and not _countdown_music and match_node != null and match_node.time_limit > 0.0 \
			and match_node.time_limit - match_node.elapsed <= SoundManager.music_length("countdown") and match_node.elapsed > 1.0:
		_countdown_music = true
		SoundManager.play_music("countdown", false)
	_refresh_spawn_picker()  # T677
	if _ride_left > 0.0:
		_ride_step(_delta)
	elif is_instance_valid(_ride_cam) and not _ride_cam.current:  # T267: the next mech took over
		_ride_cam.queue_free()
		_ride_cam = null
	_spectate_fallback()  # T516
	if _spec_pivot == null or _spectated_mech == null or not is_instance_valid(_spectated_mech):
		return
	# Position pivot at the mech's camera-arm world position for a stable anchor.
	var arm: SpringArm3D = _spectated_mech.get("camera_arm")
	if arm != null:
		_spec_pivot.global_position = arm.global_position
	# Apply player mouse input to the spectator yaw/pitch.
	var input_src = _player.get("input_source") if _player != null else null
	if input_src != null:
		var look: Vector2 = input_src.call("get_look_delta")
		var sens: float = Game.settings.get("mouse_sensitivity", 0.003)
		_spec_yaw   -= look.x * sens
		_spec_pitch  = clamp(_spec_pitch - look.y * sens, -1.2, 0.4)
	_spec_pivot.rotation.y = _spec_yaw
	_spec_arm.rotation.x   = _spec_pitch
	_spec_arm.position.x = 1.3 * (Game.shoulder if absf(Game.shoulder) <= 1.0 else 0.0)  # T196: over the same shoulder (T802: first person spectates centered)

func _input(event: InputEvent) -> void:
	if DEBUG_OVERHEAD and event is InputEventKey and event.pressed and event.keycode == KEY_F5:
		_toggle_overhead()
		return
	# T379 (HUMAN_FOUND 2026-11-09: "TAB sometimes starts spectating from a mech"): the spectator rig
	# outlives a respawn, so TAB cycles only while we have no live mech of our own
	if _spec_pivot != null and (not is_instance_valid(player_mech) or player_mech.get("is_dead")) and not _waiting_to_spawn() \
			and event is InputEventKey and event.pressed and event.keycode == KEY_TAB:
		_cycle_spectator()
		return
	# T187; T684: a TRY IT drill takes Esc itself (back to the hangar: Tutorial._input)
	if event.is_action_pressed("ui_cancel") and not _match_over and not _start_pick_open and not get_tree().has_group("drill"):
		get_viewport().set_input_as_handled()  # PauseMenu must not see this same Esc
		_toggle_pause()

func _toggle_pause() -> void:
	if pause_menu.visible:
		if not pause_menu.back():
			_on_pause_resume()
		return
	# T161: SP pauses the match; MP can't pause a shared simulation (a host pause
	# would freeze the server for everyone), so it only opens the menu.
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		get_tree().paused = true
	Game.set_mouse_captured(false)
	pause_menu.show()

func _on_pause_resume() -> void:
	pause_menu.hide()
	get_tree().paused = false
	Game.set_mouse_captured(true)

# T278 (HUMAN_FOUND 2026-11-05: "Self destruct option in esc menu, just kill the current mech"):
# a normal death (canister, camera ride, mech picker). The server does the killing -- a client
# asks with _rpc_self_destruct and the server only ever kills the asker's own live mech.
func _on_pause_self_destruct() -> void:
	_on_pause_resume()
	if _match_over:  # T729: the host may already have left this Arena for the lobby
		return
	if multiplayer.is_server():
		_self_destruct(multiplayer.get_unique_id())
	else:
		_rpc_self_destruct.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_self_destruct() -> void:
	if multiplayer.is_server():
		_self_destruct(multiplayer.get_remote_sender_id())

func _self_destruct(pid: int) -> void:
	if _match_over:
		return
	for t in 2:
		for m in _team_mechs[t]:
			if is_instance_valid(m) and not m.is_dead and int(m.owner_peer_id) == pid:
				m._apply_damage(m.health + 1.0, null, true)  # T770: raw -- anchor / charge armor / shield don't save it
				return

func _on_pause_quit() -> void:
	if _movement_logger != null:
		_movement_logger.stop_and_analyze()
	get_tree().paused = false
	Game.set_mouse_captured(false)
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		Game._clear_mp_session()  # T184: SP match state (roster/lobby) ends with the match
	else:
		# V40 exception (B-g/B-f): a local quit from an MP match closes the peer FIRST
		# (else the server keeps streaming RPCs into an Arena we no longer have).
		Game.disconnect_mp()
	# T186: the hangar for MP too -- FIND MATCH there reaches HOST / JOIN again (T176)
	get_tree().change_scene_to_file("res://scenes/ui/Hangar.tscn")

func on_player_eliminated(p: Node) -> void:
	if not multiplayer.is_server():
		return  # T185: match end is server-side (T40); a client's own count must not end it
	var losing_team: int = p.get("team") if p.get("team") != null else 0
	print("[Arena] %s eliminated (team %d)." % [p.name, losing_team])
	# Only end the match when the entire team has been wiped out.
	for pl in _players:
		if pl.get("team") == losing_team and (pl.get("lives") == null or pl.get("lives") > 0):
			return
	match_node.force_end(1 - losing_team)

## B145: a disabled mech leaves the physics space. Jolt errors ("ref_count <= 0") when a body
## leaves an Area3D in the same step it entered, before the area reports it -- a mech stepping
## into a beacon on the match's last tick. The zones stop monitoring first (that empties them the
## same way the mechs leaving did; no capture after the match anyway).
static func freeze_mechs(tree: SceneTree, mechs: Array) -> void:
	for b in tree.get_nodes_in_group("beacons"):
		var zone := b.get_node_or_null("CaptureZone")
		if zone != null:
			zone.set_deferred("monitoring", false)
	for m in mechs:
		if is_instance_valid(m):
			m.set_deferred("process_mode", Node.PROCESS_MODE_DISABLED)
			silence_guns(m)

## T667 (arc_match_end@bad flake: a client heard a remote arc's loop 60+ ticks after match end): a frozen
## gun never runs its own stop (the arc's BEAM_HOLD_S hide is a physics tick), so a beam refreshed just
## before the freeze kept its loop playing -- release every gun now and silence its loops.
static func silence_guns(m: Node) -> void:
	for n in m.find_children("*", "", true, false):
		if n.has_method("on_fire_release"):
			n.call("on_fire_release")
		elif n is AudioStreamPlayer3D:
			(n as AudioStreamPlayer3D).stop()

func _on_match_ended(winning_team: int) -> void:
	_match_over = true
	if Game.sync_logging_enabled:
		Game.sync_log_event("match_end", "", {"winner": winning_team})  # T155 loop_audio
	if _movement_logger != null:
		_movement_logger.stop_and_analyze()
	# Disable all mechs (deferred so in-flight _physics_process finishes first - B17).
	freeze_mechs(get_tree(), _team_mechs[0] + _team_mechs[1])
	if multiplayer.is_server():  # SP = offline server: same stats + result path (T184)
		var stats := _build_mp_stats()
		if not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):  # V56: MP only
			Game._mp_return_confirmations.clear()
			Game._mp_return_deadline = Time.get_ticks_msec() * 0.001 + 30.0
			Game.set_process(true)
			Game.prune_lobby()
			for pid in Game.mp_lobby["peers"]:  # T729: everyone is on the results; each readies again from the lobby
				Game.mp_lobby["peers"][pid]["ready"] = false
				Game.mp_lobby["peers"][pid]["stats"] = true
			Game.broadcast_lobby()
		Game._rpc_match_end.rpc(winning_team, stats)
	# Clients: _on_mp_match_ended fires via Game.match_ended_mp signal.

func _build_mp_stats() -> Array:
	var stats: Array = []
	var roster: Array = Game.mp_active_match["roster"]
	for ri in roster.size():
		var entry: Dictionary = roster[ri]
		var peer_id: int = entry.get("peer_id", 0)
		var t: int = entry.get("team", 0)
		# T168: whole squad's totals (dead mechs stay in _team_mechs, hidden).
		var dealt := 0.0
		var taken := 0.0
		var healed := 0.0
		var deaths := 0
		var flown: Array = []  # T661: one mech name a life
		for m in _team_mechs[t]:
			if is_instance_valid(m) and m.roster_idx == ri and not m.get_meta("retired", false):  # swapped out at the start pick: never flown
				dealt += m.damage_dealt_total
				taken += m.damage_taken_total
				healed += m.healed_others_total  # T536
				deaths += int(m.is_dead)
				flown.append(String(m.get_meta("spawn", [""])[0]).get_file().get_basename())
		var pre_elo: int = 0
		if peer_id != 0 and Game.mp_lobby["peers"].has(peer_id):
			pre_elo = Game.mp_lobby["peers"][peer_id].get("elo", 0)
		stats.append({
			"peer_id":      peer_id,
			"name":         str(entry.get("name", "")),  # T325
			"kills":        int(kills_by_ri.get(ri, 0)),       # T364
			"kill_coins":   int(kill_coins_by_ri.get(ri, 0)),  # T364: paid with the result
			"team":         t,
			"dealt":        dealt,
			"taken":        taken,
			"healed":       healed,  # T536: HP restored to teammates (XP)
			"captures":     int(_captures_by_ri.get(ri, 0)),  # T280: this pilot's, not the team's
			"pre_elo":      pre_elo,
			"disconnected": _disconnected_peers.has(peer_id),
			"coins":        int(coins_picked.get(peer_id, 0)),  # T264: picked up this match
			"deaths":       deaths,  # T661: career stats
			"mechs":        flown,
		})
	return stats

func _on_peer_disconnected_in_match(id: int) -> void:
	if not is_inside_tree():  # T843: this screen just left (freed next): `multiplayer` is null, a silent crash in a release
		return
	if not multiplayer.is_server():
		return
	var tok: String = Game.peer_token(id)  # V61: server-private, not in the lobby dict
	if tok != "" and not _match_over:
		_held[tok] = {"old": id, "t": Time.get_ticks_msec() * 0.001}  # T206: slot held HOLD_S
	if _match_over or _disconnected_peers.has(id):
		return  # T167: the silence check may have taken over already
	for team in range(2):
		for mech in _team_mechs[team]:
			if not is_instance_valid(mech) or mech.get("is_dead"):
				continue
			if mech.owner_peer_id != id:
				continue
			_bot_ify_disconnected_mech(mech, id)
	_disconnected_peers[id] = true

func _bot_ify_disconnected_mech(mech: CharacterBody3D, peer_id: int) -> void:
	if mech.get_node_or_null("NavAgent") == null:
		_add_nav_agent(mech)
	var ai_input := Node.new()
	ai_input.set_script(load("res://scripts/AIInputSource.gd"))
	ai_input.bot_id = peer_id
	# AIInputSource reads get_parent().get("pawn") — must be parented to the Player node.
	var remote_player: Node = null
	for p in _players:
		if p.name == "RemotePlayer_%d" % peer_id:
			remote_player = p
			break
	if remote_player != null:
		remote_player.add_child(ai_input)
		remote_player.set("input_source", ai_input)
		remote_player.call("possess", mech)
	else:
		mech.add_child(ai_input)
		mech.set_input_source(ai_input)
	ai_input.set_mp_seed(match_node.match_seed ^ peer_id)

# ---- T206: late join + rejoin ----
# A peer joining mid-match gets the live match during the auth handshake (Game._on_mp_auth):
# every mech in _team_mechs order (snapshots address mechs by that index), beacons, scores,
# used squad slots, remote lives. It spectates -- or, if its token belongs to a player who
# dropped < HOLD_S ago (the bot has been flying that mech, T123), it takes the slot back:
# roster, mechs, slots and lobby entry move to the new peer id on every peer.
const HOLD_S := 30.0
var _held: Dictionary = {}  # server: token -> {old: peer id, t: s}

func late_state(token: String) -> Dictionary:
	var mechs: Array = []
	for t in 2:
		for m in _team_mechs[t]:
			if not is_instance_valid(m):
				mechs.append({"t": t, "def": ""})
				continue
			var spawn: Array = m.get_meta("spawn", ["", []])
			mechs.append({"t": t, "name": String(m.name), "def": spawn[0], "w": spawn[1],
				"owner": m.owner_peer_id, "ri": m.roster_idx, "dead": bool(m.is_dead),
				"hp": m.health, "pos": m.global_position, "ry": m.rotation.y,  # T564: the body's heading
				"wall": m.wall_state(),  # T669 (review of T663): its WALL if one stands -- the joiner builds it
				"staged": m.get_meta("staged", false), "retired": m.get_meta("retired", false),
				"drop": (m.get_meta("drop_timer") as SceneTreeTimer).time_left if m.get_meta("dropping", false) else -1.0})
	var beacons: Array = []
	for b in get_tree().get_nodes_in_group("beacons"):
		beacons.append([String(b.name), b.owner_team, b.state, b._capture_progress])
	var lives := {}
	for p in _players:
		if String(p.name).begins_with("RemotePlayer_"):
			lives[int(String(p.name).substr(13))] = p.get("lives")
	var old := 0
	var h = _held.get(token)
	if h != null and Time.get_ticks_msec() * 0.001 - float(h["t"]) <= HOLD_S:
		old = int(h["old"])
	return {"map_path": Game.mp_active_match["map_path"], "roster": Game.mp_active_match["roster"],
		"match_seed": Game.mp_active_match["match_seed"], "mechs": mechs, "beacons": beacons,
		"mode": Game.mp_active_match.get("mode", "beacons"), "elapsed": match_node.elapsed,
		"scores": (match_node.get("scores") as Array).duplicate(), "slot_used": _peer_slot_used.duplicate(true),
		"lives": lives, "rejoin_old": old}

## Client: a living mech is in play, dropping, or staged for its pilot's pick as the late state has it.
func _sync_staged(m: Node, e: Dictionary) -> void:
	var left := float(e.get("drop", -1.0))
	if not e.get("staged", false):
		if m.get_meta("staged", false):  # we missed its landing
			m.set_meta("dropping", true)
			_land(m)
	elif left >= 0.0 and not m.get_meta("dropping", false):
		_begin_drop(m, maxf(left, 0.1))
	elif not m.get_meta("staged", false):
		_stage(m, true)

## Server: a client's Arena is in -- it gets what it missed, and its start pick runs from now.
var _clients_in: Dictionary = {}
func _on_client_in(id: int) -> void:
	if not is_inside_tree():
		return  # T843
	if _match_over or _clients_in.has(id):  # V61: once a match (the state is a big answer to a tiny packet)
		return
	_clients_in[id] = true
	_late_resync(id)
	_pick_clock(id)

# Server: the late joiner finished the handshake.
func late_join_connected(id: int, token: String) -> void:
	var h = _held.get(token)
	if h == null or Time.get_ticks_msec() * 0.001 - float(h["t"]) > HOLD_S:
		print("[Arena] late join: peer %d spectates" % id)
		_late_resync(id)
		return
	_held.erase(token)
	print("[Arena] rejoin: peer %d takes back the slot of %d" % [id, int(h["old"])])
	_rpc_reassign.rpc(int(h["old"]), id)
	_late_resync(id)

# T557: the match as it is now, for a joiner that just connected (after any reassign above).
func _late_resync(id: int) -> void:
	var st := late_state("")
	_rpc_late_resync.rpc_id(id, {"mechs": st["mechs"], "beacons": st["beacons"], "scores": st["scores"],
		"elapsed": st["elapsed"], "slot_used": st["slot_used"],
		"peers": (st["roster"] as Array).map(func(e): return int(e.get("peer_id", 0)))})  # T643
	# T563 (chaos_36): the joiner built every mech with full mags and ammo syncs only on change -- send it
	# each mech's as broadcast (after the resync, which adds the mechs it lacked: one ordered stream)
	for t in 2:
		for m in _team_mechs[t]:
			if is_instance_valid(m):
				m.send_ammo_to(id)

# Joiner: build the match as the server has it (the roster came with it, Game).
func _apply_late_state(st: Dictionary) -> void:
	var me := int(st["you"])
	var old := int(st.get("rejoin_old", 0))
	if old > 0:
		_remap_peer(old, me)
	for e in st["mechs"]:
		_late_mech(e, me, old)
	_peer_slot_used = st["slot_used"]
	if old > 0 and _peer_slot_used.has(old):
		_peer_slot_used[me] = _peer_slot_used[old]
		_peer_slot_used.erase(old)

## One mech of a late state, appended to its team's list (null for a server-side gap: indices must match).
func _late_mech(e: Dictionary, me: int, old: int) -> void:
	var t := clampi(int(e.get("t", 0)), 0, 1)
	var def = _load_mech_def(e.get("def", ""))
	if def == null:
		_team_mechs[t].append(null)
		return
	var m: CharacterBody3D = _spawn_one_mech(def, t, 0, 1, e["w"], e["name"])
	var owner: int = int(e["owner"])
	m.owner_peer_id = me if old > 0 and owner == old else owner
	m.roster_idx = int(e["ri"])
	_apply_skills(m)
	m.health = float(e["hp"])
	m.position = e["pos"]
	m.rotation.y = float(e.get("ry", m.rotation.y))  # T564: spawned at spawn 0's heading; the server's may differ
	if e["dead"]:
		m.is_dead = true
		m.visible = false
		m.process_mode = Node.PROCESS_MODE_DISABLED
		(m.get_node("CollisionShape3D") as CollisionShape3D).disabled = true
	else:
		m.apply_wall_state(e.get("wall", []))  # T669: a wall already standing (its _rpc_wall came before we did)
		_sync_staged(m, e)

# T557 (chaos_10): between a late joiner's hello (its late state) and its connect, broadcasts don't
# reach it -- it loads the Arena meanwhile (seconds on a big map): a spawn there left it a mech short
# (RPC errors; snapshots, by team index, landing on the wrong mechs), a death unseen. At connect the
# server sends a fresh state; the joiner adds the mechs it lacks in the server's order, plays the
# deaths it missed, takes the beacons and spawn slots. Later broadcasts follow it in order (one stream).
# ponytail: its OWN mech dying inside the gap isn't replayed (the picker logic is the hello state's).
# Also for a client of the match start (_on_client_in): one that loads slower than the host missed every one-time RPC
# sent meanwhile (drops, landings, start picks, spawns, deaths) for good: first mechs stayed staged -- unseen, not
# targetable --, a swapped or respawned one never existed, and the later ones landed a list index off. RPCs that did
# reach it come before this state, so mechs are matched by name and the lists take the server's order.
@rpc("authority", "reliable")
func _rpc_late_resync(st: Dictionary) -> void:
	var mechs = st.get("mechs")
	if multiplayer.is_server() or not mechs is Array:
		return
	# T643 (chaos_63): another player's rejoin ("takes back the slot") broadcast its reassign inside this joiner's
	# hello-to-connect gap, so it still knew that player by the old peer id -- their next spawn found no roster
	# entry and spawned nothing (Node not found RPC errors). The server's roster ids now come with the resync.
	var peers = st.get("peers")
	if peers is Array:
		var roster: Array = Game.mp_active_match["roster"]
		for i in mini(roster.size(), peers.size()):
			var now := int(roster[i].get("peer_id", 0))
			if peers[i] is int and int(peers[i]) > 0 and now > 0 and int(peers[i]) != now:
				print("[Arena] late resync: peer %d is now %d" % [now, int(peers[i])])
				_remap_peer(now, int(peers[i]))
	var have := {}
	for m in _team_mechs[0] + _team_mechs[1]:
		if is_instance_valid(m):
			have[String(m.name)] = m
	for e in mechs:
		if not e is Dictionary:
			return  # V41: malformed
		if _start_pick_open and is_instance_valid(player_mech) and e.get("name") == String(player_mech.name) \
				and (not e.get("staged", false) or float(e.get("drop", -1.0)) >= 0.0):
			_close_start_pick()  # we came too late for it: the first mech is in play
	var was := [_team_mechs[0].duplicate(), _team_mechs[1].duplicate()]
	_team_mechs[0].clear()
	_team_mechs[1].clear()
	for e in mechs:
		var t := clampi(int(e.get("t", 0)), 0, 1)
		var m = have.get(String(e.get("name", "")))
		if m == null:
			_late_mech(e, multiplayer.get_unique_id(), 0)
			print("[Arena] late resync: added %s" % String(e.get("name", "?")))
			continue
		_team_mechs[t].append(m)
		if m.is_dead:
			continue
		if bool(e.get("retired", false)):
			_retire(m)
		elif bool(e.get("dead", false)):
			if e.get("pos") is Vector3 and (e["pos"] as Vector3).is_finite():
				m.position = e["pos"]  # where it died, not where the hello state had it (its blast, the wreck)
			m.call("_sync_death")
		else:
			# T669: a wall raised, or dropped, inside the gap (those broadcasts never reached us) -- as the server has it now
			m.call("apply_wall_state", e.get("wall", []))
			_sync_staged(m, e)
	for t in 2:
		if _team_mechs[t] != was[t]:
			_refresh_team_bars(t)  # the HUD's bars / tags follow the team lists (as a spawn does)
	if st.get("slot_used") is Dictionary:
		_peer_slot_used = st["slot_used"]
	if st.get("beacons") is Array and st.get("scores") is Array:
		_apply_late_beacons(st)

func _apply_late_beacons(st: Dictionary) -> void:
	for b in st["beacons"]:
		var node := _map.get_node_or_null(String(b[0]))
		if node != null:
			node.call("_sync_state", int(b[1]), int(b[2]), float(b[3]))
	match_node.set("scores", st["scores"])
	match_node.set("elapsed", float(st.get("elapsed", 0.0)))  # T285: the match clock

func _setup_late_player(st: Dictionary) -> void:
	var me := multiplayer.get_unique_id()
	for entry in Game.mp_active_match["roster"]:
		if int(entry.get("peer_id", 0)) != me:
			continue
		var t: int = entry["team"]
		var mine: Node = null
		for m in _team_mechs[t]:
			if is_instance_valid(m) and m.owner_peer_id == me and not m.is_dead:
				mine = m
		var lives: int = int(st["lives"].get(int(st["rejoin_old"]), _squad_lives(entry)))
		_make_local_player(t, lives, mine)
		if mine != null:
			player_mech = mine
			_setup_hud(t, mine)
			mine.damaged.connect(hud.show_damage)
			for weapon in mine.get_weapons():
				if weapon.has_signal("hit_confirmed"):
					weapon.hit_confirmed.connect(hud.register_hit)
				weapon.reload_done.connect(hud.register_reload)  # T717
		else:
			_late_spectate(t)
			if lives > 0:
				_on_local_mech_died_mp()  # its mech died while it was away: the picker
		print("[Arena] rejoined as peer %d (mech %s, lives %d)" % [me, mine.name if mine else "none", lives])
		return
	_late_spectate(0)

func _late_spectate(team: int) -> void:
	for t in [team, 1 - team]:
		for m in _team_mechs[t]:
			if is_instance_valid(m) and not m.is_dead:
				_setup_hud(team, m)
				_switch_spectator(m)
				return

# Peer `old` came back as `new`: its roster entry, mechs and slots follow it (V35 T206).
func _remap_peer(old: int, new: int) -> void:
	for entry in Game.mp_active_match["roster"]:
		if int(entry.get("peer_id", 0)) == old:
			entry["peer_id"] = new
	for t in 2:
		for m in _team_mechs[t]:
			if is_instance_valid(m) and m.owner_peer_id == old:
				m.owner_peer_id = new
	if _peer_slot_used.has(old):
		_peer_slot_used[new] = _peer_slot_used[old]
		_peer_slot_used.erase(old)

@rpc("authority", "call_local", "reliable")
func _rpc_reassign(old: int, new: int) -> void:
	_remap_peer(old, new)  # the joiner applied it already; a no-op there
	if not multiplayer.is_server():
		return
	_disconnected_peers.erase(old)
	var lobby: Dictionary = Game.mp_lobby["peers"]
	if lobby.has(old):
		var e: Dictionary = lobby[old]
		lobby.erase(old)
		e["ready"] = false
		lobby[new] = e
	var rp := get_node_or_null("RemotePlayer_%d" % old)
	if rp == null:
		return
	rp.name = "RemotePlayer_%d" % new
	_restore_input(rp, new)

## The peer's live mechs go back from their bot to its network input (a rejoin, or T744's hand-back).
func _restore_input(rp: Node, pid: int) -> void:
	for t in 2:
		for m in _team_mechs[t]:
			if is_instance_valid(m) and m.owner_peer_id == pid and not m.is_dead:
				var ai: Node = rp.get("input_source")
				var net_input := Node.new()
				net_input.set_script(load("res://scripts/NetworkInputSource.gd"))
				rp.add_child(net_input)
				rp.set("input_source", net_input)
				rp.call("possess", m)
				m.last_input_ms = Time.get_ticks_msec()
				if ai != null and ai != net_input:
					ai.queue_free()

# T744 (user 2026-12-12: "one new instance of the first mech unable to fire, or use ability, could move and look.
# Crosshair was too low" -- a client): the host's log had 4 "peer silent for 5 s: bot takes over" today, each ~5 s
# into a match (a client still loading). The bot kept the mech for good: the client's fire / ability went nowhere
# while its own view still moved and looked (T519's symptom). A bot-held peer that is sending input again gets its
# mechs back (called from Mech._rpc_input).
func hand_back(pid: int) -> void:
	if not multiplayer.is_server() or _match_over or not _disconnected_peers.has(pid):
		return
	var rp := get_node_or_null("RemotePlayer_%d" % pid)
	if rp == null:
		return  # ponytail: the mech-parented bot (no RemotePlayer node) stays a bot; never seen for a live peer
	_disconnected_peers.erase(pid)
	_held.erase(Game.peer_token(pid))
	_restore_input(rp, pid)
	var net_input := rp.get("input_source") as NetworkInputSource
	if net_input != null:  # null: no live mech to give back
		net_input.mid_life = true  # else every press of this life ran again at once
	print("[Arena] peer %d is back: its mech is its own again" % pid)

func _on_mp_match_ended(winner_team: int, stats: Array) -> void:
	if not is_inside_tree():
		return  # T843
	_last_snapshot_ms = 0  # T214: the stream stops at match end by design
	# T205/T206: the server froze every mech (_on_match_ended); a predicting client stops too
	if not multiplayer.is_server() and is_instance_valid(player_mech):
		player_mech.call("snap_to_server")  # T270: where the server froze it, not where we predicted
		# T491 (dedicated_server: a client logged Jolt "ref_count <= 0" at match end, B145's error): the
		# capture zones stop monitoring before our mech leaves the physics space -- as freeze_mechs does
		freeze_mechs(get_tree(), [player_mech])
	for team in range(2):  # T667: every mech here, not just ours -- a remote beam's loop too
		for m in _team_mechs[team]:
			if is_instance_valid(m):
				silence_guns(m)
	hud.hide_squad_picker_mp()
	hud.show_result_mp(winner_team, stats)
	print("[Arena] MP match over. Team %d wins." % winner_team)

# T167 (B59): a client that crashes or loses its link stops streaming input (every 2nd
# tick, V47). ENet needs ~20 s to time it out (Game.PEER_TIMEOUT_MS notes why it can't be
# cut further); after this much silence the bot takes the mech (T123); ENet drops the
# dead peer itself later. Outages shorter than this (outage_recovery: 1.5 s) ride through.
# ponytail: no kick (disconnect_peer on a dead peer floods 'Unable to send packet' until
# ENet gives up); a client that merely froze 5 s keeps watching its bot -- kick + reason
# message if that ever matters.
const INPUT_SILENCE_MS := 5000
# T269 (B106): a mech whose owner has never sent input is timed from the first live check
# that saw it (since T245 a client sends nothing until its first snapshot, so one that
# dies before that never set last_input_ms and was skipped until ENet's 45 s timeout).
# Per mech, not from match start: a late joiner's / respawned mech gets the same grace.
var _silence_since: Dictionary = {}  # mech instance id -> first live check with no input yet

func _check_input_silence() -> void:
	if _match_over:
		return
	var now := Time.get_ticks_msec()
	for team in range(2):
		for m in _team_mechs[team]:
			if not is_instance_valid(m) or m.get("is_dead"):
				continue
			var pid: int = m.owner_peer_id
			if m.get_meta("staged", false):
				# T745: staged for its pilot's start pick -- the client takes the mech's input away while it
				# picks (Arena._open_start_pick, up to START_PICK_S 10 s), so a slow picker was botted at 5 s and
				# its kept first mech never fired (T519 / T744). Picking counts as talking: the grace restarts
				# when the mech is revealed.
				m.last_input_ms = now
				continue
			var last: int = m.last_input_ms
			if last == 0 and pid >= 2:
				last = int(_silence_since.get(m.get_instance_id(), now))
				_silence_since[m.get_instance_id()] = last
			if pid < 2 or _disconnected_peers.has(pid) or now - last < INPUT_SILENCE_MS:
				continue
			print("[Arena] peer %d silent for %d ms: bot takes over" % [pid, now - last])
			_on_peer_disconnected_in_match(pid)

## T501: the server refused a pick at a beacon lost meanwhile -- pick again.
@rpc("authority", "reliable")
func _rpc_repick() -> void:
	_reopen_picker()

func _reopen_picker() -> void:
	if _match_over or not is_inside_tree():
		return
	var my_id := multiplayer.get_unique_id()
	if not _peer_slot_used.has(my_id):
		return
	var squad: Array = []
	for entry in Game.mp_active_match["roster"]:
		if entry.get("peer_id", 0) == my_id:
			squad = entry["squad"]
			break
	hud.hide_spawn_picker()
	hud.show_squad_picker_mp(squad, _peer_slot_used[my_id], "BEACON LOST -- PICK AGAIN")

# T127: show squad picker when local mech dies and lives remain.
func _on_local_mech_died_mp() -> void:
	if _match_over or _player == null:
		return
	if _player.get("lives") <= 0:
		# T128: squad exhausted — spectate an alive teammate until match ends.
		# T694 (user 2026-12-10: "Camera switches instantly upon last death instead of riding the escape pod."):
		# the ride first, like any death
		var last_pod = player_mech.get("ejected_pod") if is_instance_valid(player_mech) else null
		if is_instance_valid(last_pod):
			_ride_pod(last_pod)
			get_tree().create_timer(POD_RIDE_S).timeout.connect(_spectate_after_last_death)
			return
		_spectate_after_last_death()
		return
	var my_id := multiplayer.get_unique_id()
	if not _peer_slot_used.has(my_id):
		return
	var pod = player_mech.get("ejected_pod") if is_instance_valid(player_mech) else null
	if is_instance_valid(pod):
		_ride_pod(pod)  # T267: up with the canister first, then the picker
		get_tree().create_timer(POD_RIDE_S).timeout.connect(_show_picker_after_death)
		return
	_show_picker_after_death()

func _spectate_after_last_death() -> void:
	if _match_over or not is_inside_tree():
		return
	for m in _team_mechs[_local_team]:
		if is_instance_valid(m) and m.visible and m != player_mech:
			_switch_spectator(m)
			return

func _show_picker_after_death() -> void:
	if _match_over or not is_inside_tree() or _player == null:
		return
	var my_id := multiplayer.get_unique_id()
	if not _peer_slot_used.has(my_id):
		return
	var squad: Array = []
	for entry in Game.mp_active_match["roster"]:
		if entry.get("peer_id", 0) == my_id:
			squad = entry["squad"]
			break
	Game.set_mouse_captured(false)
	hud.show_squad_picker_mp(squad, _peer_slot_used[my_id])

# T267 (user 2026-11-05: "When a player dies, camera should launch upward with it for .5-1
# seconds before switching to the mech picker"): a camera starts from the dead mech's view and
# climbs with the canister, looking at it, for POD_RIDE_S; it stays put under the picker and
# is freed once the next mech's camera takes over (_process).
# T584 (HUMAN_FOUND 2026-11-28: "Death animation only shows on self-destruct if it's your first robot."):
# a respawned mech connects _on_spectated_mech_died AFTER _on_local_mech_died_mp, so the spectator camera
# (on a teammate, for under the picker) took over as the ride began -- the ride now holds the camera each
# frame. It runs in _process (no coroutine left waiting if the game quits mid-ride).
const POD_RIDE_S := 0.75
const RIDE_TURN_S := 0.25  # from the pilot's view onto the canister: it snapped 15 degrees in a frame
var _ride_cam: Camera3D = null
var _ride_of: Node3D = null
var _ride_last := Vector3.ZERO
var _ride_left := 0.0
var _ride_from := Quaternion.IDENTITY

func _ride_pod(pod: Node3D) -> void:
	var from: Camera3D = player_mech.get("camera") if is_instance_valid(player_mech) else null
	if is_instance_valid(_ride_cam):
		_ride_cam.queue_free()
	_ride_cam = Camera3D.new()
	_ride_cam.name = "PodRideCam"
	add_child(_ride_cam)
	if from != null:
		_ride_cam.global_transform = from.global_transform
		_ride_cam.fov = from.fov
		if player_mech.call("first_person"):
			_ride_cam.global_position += _behind_first_person(from)
	_ride_from = _ride_cam.global_basis.get_rotation_quaternion()
	_ride_cam.current = true
	_ride_of = pod
	_ride_last = pod.global_position
	_ride_left = POD_RIDE_S

## T822 (user 2026-12-30: "Eject pod in first-person looks silly."): the canister starts where the pilot's eye was, so its
## ride is seen from the usual place behind the mech -- closer if a wall is in the way.
const RIDE_BEHIND := Vector3(0.0, 1.2, 5.0)
func _behind_first_person(from: Camera3D) -> Vector3:
	var level := Basis(Vector3.UP, from.global_rotation.y)
	var back := level * RIDE_BEHIND * player_mech.scale.y
	var q := PhysicsRayQueryParameters3D.create(from.global_position, from.global_position + back, 1)
	q.exclude = [player_mech.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return back if hit.is_empty() else (hit.position - from.global_position) * 0.85

func _ride_step(delta: float) -> void:
	_ride_left -= delta
	if not is_instance_valid(_ride_of) or not _ride_of.is_inside_tree() or not is_instance_valid(_ride_cam):
		_ride_left = 0.0  # T559: the pod left the tree mid-ride
		return
	_ride_cam.current = true
	var p := _ride_of.global_position
	_ride_cam.global_position += (p - _ride_last) * 0.9  # ride up with it, a touch behind
	_ride_last = p
	if _ride_cam.global_position.distance_to(p) > 0.5:
		_ride_cam.look_at(p, Vector3.UP)
		var to := _ride_cam.global_basis.get_rotation_quaternion()
		_ride_cam.global_basis = Basis(_ride_from.slerp(to, smoothstep(0.0, RIDE_TURN_S, POD_RIDE_S - _ride_left)))

# Server-side validation and dispatch for squad slot selection (V35, V41).
func _process_pick_next_mech(sender: int, slot_idx: int, spawn: int) -> void:
	if _match_over or not _peer_slot_used.has(sender):
		Game.net_refuse(sender, "pick: not a player in this match")
		return
	# V61 (T384): one live mech per player -- the next one only once the current one is gone
	# (a modified client asked for all five squad mechs at once and got them)
	for t in 2:
		for m in _team_mechs[t]:
			if is_instance_valid(m) and int(m.owner_peer_id) == sender and not m.is_dead:
				Game.net_refuse(sender, "pick: its mech is still alive")
				return
	var slot_used: Array = _peer_slot_used[sender]
	if slot_idx < 0 or slot_idx >= slot_used.size():
		Game.net_refuse(sender, "pick: no such slot")
		return
	if slot_used[slot_idx]:
		Game.net_refuse(sender, "pick: slot already used")
		return
	var roster: Array = Game.mp_active_match["roster"]
	var squad: Array = []
	var peer_team := -1
	for entry in roster:
		if entry.get("peer_id", 0) == sender:
			squad = entry["squad"]
			peer_team = entry.get("team", -1)
			break
	if squad.is_empty() or slot_idx >= squad.size():
		return
	if squad[slot_idx].get("mech", "") == "":
		Game.net_refuse(sender, "pick: empty slot")
		return
	if spawn < 0 or spawn >= spawn_points(peer_team).size():
		Game.net_refuse(sender, "pick: no such spawn point")
		return
	if not spawn_owned(peer_team, spawn):
		# T501: the beacon was lost outright while picking -- back to the picker (the slot unspent),
		# never a spawn at home; contested is fine (spawn_owned)
		if sender == multiplayer.get_unique_id():
			_reopen_picker()
		else:
			_rpc_repick.rpc_id(sender)
		return
	_peer_slot_used[sender][slot_idx] = true
	_rpc_spawn_next_mech.rpc(sender, slot_idx, peer_team, spawn)

# Client -> server: request next squad mech (V41).
@rpc("any_peer", "reliable")
func _rpc_pick_next_mech(slot_idx: int, spawn: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	_process_pick_next_mech(sender, slot_idx, spawn)

# Server -> all: spawn a peer's next squad mech (V35).
@rpc("authority", "call_local", "reliable")
func _rpc_spawn_next_mech(peer_id: int, slot_idx: int, team: int, spawn: int) -> void:
	var roster: Array = Game.mp_active_match["roster"]
	var squad: Array = []
	var team_size: int = 0
	var roster_idx := -1
	var tidx := 0  # lane in the spawn line: the entry's place in its team (T203; was the slot)
	for ri in roster.size():
		var entry: Dictionary = roster[ri]
		if entry.get("peer_id", 0) == peer_id:
			squad = entry["squad"]
			roster_idx = ri
			tidx = team_size
		if entry.get("team", -1) == team:
			team_size += 1
	if squad.is_empty() or slot_idx >= squad.size():
		return
	var mech_path: String = squad[slot_idx].get("mech", "")
	if mech_path == "":
		return
	var mech_def = _load_mech_def(mech_path)
	if mech_def == null:
		push_error("[Arena] _rpc_spawn_next_mech: cannot load '%s'" % mech_path)
		return
	if _peer_slot_used.has(peer_id) and slot_idx < _peer_slot_used[peer_id].size():
		_peer_slot_used[peer_id][slot_idx] = true  # B80: clients' pickers read their own copy
	var wpn_paths: Array = squad[slot_idx].get("weapons", [])
	if spawn < 0 or spawn >= spawn_points(team).size():
		spawn = 0
	var new_mech: CharacterBody3D = _spawn_one_mech(mech_def, team, tidx, team_size, wpn_paths,
		"Mech_r%d_s%d" % [roster_idx, slot_idx], spawn)
	new_mech.owner_peer_id = peer_id
	new_mech.roster_idx = roster_idx
	_spawn_ack(new_mech)  # T462
	_apply_skills(new_mech)
	var my_id := multiplayer.get_unique_id()
	if peer_id == my_id:
		player_mech = new_mech
		_player.call("possess", new_mech)
		# T185 (B76): before _on_local_mech_died_mp, which reads the lives this decrements.
		# Missing, only the first squad mech cost a life: the picker came back after the
		# last one and the team could never be eliminated.
		new_mech.died.connect(Callable(_player, "on_pawn_destroyed"))
		new_mech.damaged.connect(hud.show_damage)
		new_mech.died.connect(_on_local_mech_died_mp)
		# Audit #27: mirror _setup_players_mp -- without this, landing hits after
		# a squad respawn no longer flashes the hit-confirm X.
		for weapon in new_mech.get_weapons():
			if weapon.has_signal("hit_confirmed"):
				weapon.hit_confirmed.connect(hud.register_hit)
			weapon.reload_done.connect(hud.register_reload)  # T717
		# Reconnect spectated-mech died tracking without switching to spec cam.
		if _spectated_mech != null and is_instance_valid(_spectated_mech):
			if _spectated_mech.died.is_connected(_on_spectated_mech_died):
				_spectated_mech.died.disconnect(_on_spectated_mech_died)
		_spectated_mech = new_mech
		new_mech.died.connect(_on_spectated_mech_died)
		if _spec_cam != null and is_instance_valid(_spec_cam):
			_spec_cam.current = false
		new_mech.make_camera_current()
		hud.hide_squad_picker_mp()
		hud.stop_spectating()
		hud.switch_player_mech(new_mech)
	elif multiplayer.is_server():
		var net_input := Node.new()
		net_input.set_script(load("res://scripts/NetworkInputSource.gd"))
		net_input.name = "NetInput_%d_%d" % [peer_id, slot_idx]
		for p in _players:
			if p.name == "RemotePlayer_%d" % peer_id:
				p.add_child(net_input)
				p.set("input_source", net_input)
				p.call("possess", new_mech)
				new_mech.died.connect(Callable(p, "on_pawn_destroyed"))
				break
	if drops:  # T754: every peer; its pilot rides it down
		_begin_drop(new_mech, DROP_START_S if _start_swaps.has(peer_id) else DROP_RESPAWN_S)
	_start_swaps.erase(peer_id)
	_refresh_team_bars(team)

# ---- T187: first mech pick ----
# Everyone still spawns in squad slot 0 (harness, oracles and snapshot order rely on it);
# the local player then gets the squad picker over the live start. Keeping slot 0 just
# closes it; another slot retires the first mech (no death, no life lost, its slot back
# in the pool) and spawns the pick through the normal respawn path. SP pauses until the
# pick; MP closes the picker after START_PICK_S (keeps slot 0) so nobody stalls a match.
const START_PICK_S := 10.0
var _start_pick_open := false
var _start_picked: Dictionary = {}  # server: peer_id -> true once its start pick is spent

func _my_squad() -> Array:
	for entry in Game.mp_active_match["roster"]:
		if entry.get("peer_id", 0) == multiplayer.get_unique_id():
			return entry["squad"]
	return []

func _open_start_pick() -> void:
	var my_id := multiplayer.get_unique_id()
	if _player == null or player_mech == null or not _peer_slot_used.has(my_id) or (Game.has_node("MPHarness") and not Game.harness_start_pick):
		return  # scripted runs drive slot 0 from tick 0 and check the HUD
	var squad := _my_squad()
	if squad.filter(func(sq) -> bool: return sq.get("mech", "") != "").size() < 2:
		return
	_start_pick_open = true
	# T216: the mech you're standing in waits for the pick (MP doesn't pause): no input
	# until the start + spawn pick close (_close_start_pick hands it back)
	player_mech.set_input_source(null)
	var used: Array = _peer_slot_used[my_id].duplicate()
	used[0] = false  # the mech you're standing in is a choice too
	hud.show_squad_picker_mp(squad, used, "SELECT FIRST MECH")
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		(hud.get("_squad_picker") as Node).process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().paused = true
	else:
		get_tree().create_timer(START_PICK_S).timeout.connect(func() -> void:
			if _start_pick_open:  # a mech already chosen still goes in, at spawn 0
				_send_pick(maxi(_pending_slot, 0), 0))

func _close_start_pick() -> void:
	_start_pick_open = false
	_pending_slot = -1
	hud.hide_squad_picker_mp()
	hud.hide_spawn_picker()
	if _player != null and is_instance_valid(player_mech) and not player_mech.is_dead:
		_player.call("possess", player_mech)  # T216: input back (a swap re-possesses the new one)
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		get_tree().paused = false
	Game.set_mouse_captured(true)

# T203: mech first, then where: the squad picker hands over to the spawn picker (the
# minimap, full size), and the pair goes to the server together.
var _pending_slot := -1

func _on_squad_slot_selected(si: int) -> void:
	_pending_slot = si
	hud.hide_squad_picker_mp()
	_spawn_shown = spawn_choices(_local_team)
	hud.show_spawn_picker(_spawn_shown)

## T677 (HUMAN_FOUND 2026-12-09: "Beacon captured after death but before respawn in rush is not an eligible spawn
## point."): the picker's points were fixed when it opened. While it's open, a beacon taken (or lost, or
## contested) redraws it -- the buttons only; the T471 arm delay keeps running from the first open. Every peer
## (a client sees beacons change through the sync); the server still checks the pick (spawn_open / spawn_owned).
var _spawn_shown: Array = []
func _refresh_spawn_picker() -> void:
	if _pending_slot < 0 or not hud.call("spawn_picker_open"):
		return
	var now := spawn_choices(_local_team)
	if now != _spawn_shown:
		_spawn_shown = now
		hud.show_spawn_picker(now, false)

func _on_spawn_selected(sp: int) -> void:
	var si := _pending_slot
	if si < 0:
		return
	_pending_slot = -1
	hud.hide_spawn_picker()
	_send_pick(si, sp)

func _send_pick(si: int, sp: int) -> void:
	var my_id := multiplayer.get_unique_id()
	if _start_pick_open:
		_close_start_pick()
		if not Game.host_in:  # the host is still loading: it goes out when there is an Arena to take it
			Game.host_is_in.connect(_send_start_pick.bind(my_id, si, sp), CONNECT_ONE_SHOT)
			return
		_send_start_pick(my_id, si, sp)
	elif multiplayer.is_server():
		_process_pick_next_mech(my_id, si, sp)
	else:
		_rpc_pick_next_mech.rpc_id(1, si, sp)

func _send_start_pick(my_id: int, si: int, sp: int) -> void:
	if not is_inside_tree():
		return  # T843
	if si == 0 and sp == 0:  # keep the mech you're in, where it stands: the server reveals it (T279)
		if multiplayer.is_server():
			_reveal_first(my_id)
		else:
			_rpc_keep_first.rpc_id(1)
	elif multiplayer.is_server():
		_process_start_pick(my_id, si, sp)
	else:
		_rpc_start_pick.rpc_id(1, si, sp)

# Server: one swap per peer, only out of an untouched first mech, only early.
# Slot 0 at another spawn = the same mech, moved (retire + respawn, no life lost).
func _process_start_pick(sender: int, slot: int, spawn: int) -> void:
	if _match_over or _start_picked.has(sender) or not _peer_slot_used.has(sender):
		return
	_start_picked[sender] = true
	var used: Array = _peer_slot_used[sender]
	var squad: Array = []
	var team := -1
	for entry in Game.mp_active_match["roster"]:
		if entry.get("peer_id", 0) == sender:
			squad = entry["squad"]
			team = entry.get("team", -1)
	if team < 0 or slot < 0 or slot >= used.size() or (slot > 0 and used[slot]) or slot >= squad.size() \
			or squad[slot].get("mech", "") == "" or match_node.elapsed - float(_pick_from.get(sender, 0.0)) > START_PICK_S + 2.0 \
			or not spawn_open(team, spawn) or (slot == 0 and spawn == 0):
		_reveal_first(sender)  # T279: a refused swap keeps (and shows) the first mech
		return
	var first_idx := -1
	for i in _team_mechs[team].size():
		var m: Node = _team_mechs[team][i]
		if is_instance_valid(m) and m.owner_peer_id == sender and not m.get("is_dead"):
			first_idx = i
	if first_idx < 0 or not _team_mechs[team][first_idx].get_meta("staged", false) or _team_mechs[team][first_idx].get_meta("dropping", false):
		_reveal_first(sender)  # T279
		return  # no swapping out of a fight
	_rpc_retire_first_mech.rpc(sender, team, first_idx)
	_rpc_spawn_next_mech.rpc(sender, slot, team, spawn)

# ---- T754: drop pods ----
# (user 2026-12-14: "Upon spawning, an animation of the mech getting closed into a pod, dropping out a retina door in
# the floor, then camera switches to riding the mech down through the atmosphere and impacting into the ground, pod
# splitting open" + asked: the full sequence at match start, a short drop on respawns, never skippable, the same for
# everyone; others see the pod land, no impact damage.) A mech coming into play -- every first mech at the start
# (a pilot's once its start pick is made), every respawn, bots too -- drops: STAGED on every peer (unseen, no
# collision, not a target, no input: T279's state) for DROP_START_S / DROP_RESPAWN_S, then the server's _rpc_land
# puts it in play. Every peer but a dedicated server shows the pod (DropPod); its pilot rides it.
const DropPod := preload("res://scripts/DropPod.gd")
const DROP_START_S := 5.5  # T765 (user: "Both of those animations are a bit too long."): was 8
const DROP_RESPAWN_S := 3.0
var drops := false  # real matches (Game.load_arena); probes / harness runs opt in
var _pick_from: Dictionary = {}  # server: peer -> match clock its start pick runs from
var _start_swaps: Dictionary = {}  # peer -> its start pick swapped mechs (the next spawn is its full drop)

## Server / single player: every client is in (or had its 5 s) -- the first mechs drop, the start picks run. From the
## host's own load (before) a client a few seconds slower saw nothing drop, and could lose its pick.
func _on_live() -> void:
	if not is_inside_tree():
		return  # T843
	for entry in Game.mp_active_match["roster"]:
		_pick_clock(int(entry.get("peer_id", 0)))
	if drops:
		_rpc_start_drops.rpc()

## Server: T279's safety net -- a first mech still staged once its pilot's start pick is long over is revealed (paused
## with SP's start pick). A pilot who comes in late starts it again.
func _pick_clock(pid: int) -> void:
	for entry in Game.mp_active_match["roster"]:
		if pid == 0 or int(entry.get("peer_id", 0)) != pid:
			continue
		var from: float = match_node.elapsed
		_pick_from[pid] = from
		get_tree().create_timer(START_PICK_S + 4.0, false).timeout.connect(func() -> void:
			if _pick_from[pid] == from:
				_reveal_first(int(entry["peer_id"])))  # its id now: a rejoin moves the slot to a new one

# Server -> all: every first mech drops in; one staged for its pilot's start pick drops once that's made (T754).
@rpc("authority", "call_local", "reliable")
func _rpc_start_drops() -> void:
	for m in _team_mechs[0] + _team_mechs[1]:
		if is_instance_valid(m) and m.get_meta("staged", false) and not m.get_meta("dropping", false) and not m.get_meta("picking", false):
			_begin_drop(m, DROP_START_S)

func _begin_drop(m: Node, secs: float) -> void:
	if not is_instance_valid(m) or m.get("is_dead"):
		return
	_stage(m, true)
	m.set_meta("dropping", true)
	if not Game.dedicated:
		add_child(DropPod.new(m, secs, secs >= DROP_START_S, m == player_mech))
	if multiplayer.is_server():
		var landing := get_tree().create_timer(secs, false)
		m.set_meta("drop_timer", landing)  # what's left of it, for a late client
		landing.timeout.connect(_land_by_server.bind(m))

func _land_by_server(m: Node) -> void:
	if _match_over or not is_instance_valid(m) or m.get("is_dead") or not m.get_meta("dropping", false):
		return
	var t := int(m.get("team"))
	var i: int = _team_mechs[t].find(m)
	if i >= 0:
		_rpc_land.rpc(t, i)

# Server -> all: the pod is open, the mech is in play.
@rpc("authority", "call_local", "reliable")
func _rpc_land(team: int, idx: int) -> void:
	if team < 0 or team > 1 or idx < 0 or idx >= _team_mechs[team].size():
		return
	var m: Node = _team_mechs[team][idx]
	if is_instance_valid(m) and m.get_meta("dropping", false):
		_land(m)

func _land(m: Node) -> void:
	m.remove_meta("dropping")
	_stage(m, false)
	if Game.has_node("MPHarness"):
		print("[Arena] landed %s" % m.name)  # T754: the drop_pods scenario checks its run had drops
	if m == player_mech and not m.get("is_dead"):
		var pod: Node = null  # T787: off the pod's ride camera -- a glide, not a cut
		for c in get_children():
			if c.get_script() == DropPod and c.get("mech") == m and not c.is_queued_for_deletion():
				pod = c
		if pod != null:
			pod.call("hand_over", m.get("camera"))
		else:
			m.make_camera_current()
		hud.visible = true  # hidden for the ride

# T279 (HUMAN_FOUND 2026-11-05: "Don't spawn the first mech until it's picked (currently spawns the
# first mech then switches)"): a human who gets a start pick has the first mech STAGED on every
# peer -- unseen, no collision, not a target -- until the pick resolves: a swap retires it unseen,
# keeping it (or a refused / timed-out pick) reveals it everywhere via the server.
func _picks_at_start(squad: Array) -> bool:  # the same test _open_start_pick makes, on every peer
	return (not Game.has_node("MPHarness") or Game.harness_start_pick) and squad.filter(func(sq) -> bool: return sq.get("mech", "") != "").size() >= 2

func _stage(m: Node, on: bool) -> void:
	m.visible = not on
	m.set("is_stealthy", on)  # targeting, locks and the enemy minimap skip it
	# T519: nothing detects it (layer 0) but it still lands on the world (mask kept) -- with the shape
	# off it floated (server, T374) or fell through the floor (the owner's prediction); standing on the
	# floor on both, revealing it moves nothing
	if on:
		if not m.has_meta("unstaged_layer"):
			m.set_meta("unstaged_layer", (m as CollisionObject3D).collision_layer)
		m.set_deferred("collision_layer", 0)
	else:
		m.set_deferred("collision_layer", int(m.get_meta("unstaged_layer", 1)))
	m.set_meta("staged", on)

func _reveal_first(pid: int) -> void:  # server
	for t in 2:
		for i in _team_mechs[t].size():
			var m: Node = _team_mechs[t][i]
			if is_instance_valid(m) and int(m.owner_peer_id) == pid and not m.get("is_dead") and m.get_meta("staged", false) \
					and not m.get_meta("dropping", false):  # T754: already on its way down
				_rpc_reveal_first.rpc(t, i)

@rpc("authority", "call_local", "reliable")
func _rpc_reveal_first(team: int, idx: int) -> void:
	if idx >= 0 and idx < _team_mechs[team].size() and is_instance_valid(_team_mechs[team][idx]):
		var m: Node = _team_mechs[team][idx]
		if not drops:
			_stage(m, false)
		elif not m.get_meta("dropping", false):
			_begin_drop(m, DROP_START_S)  # T754: kept -> the full drop

@rpc("any_peer", "reliable")
func _rpc_keep_first() -> void:
	if multiplayer.is_server():
		_reveal_first(multiplayer.get_remote_sender_id())

# Client -> server: start pick (V41: server validates).
@rpc("any_peer", "reliable")
func _rpc_start_pick(slot: int, spawn: int) -> void:
	if multiplayer.is_server():
		_process_start_pick(multiplayer.get_remote_sender_id(), slot, spawn)

# Server -> all: the first mech leaves without a death (no life, no VFX); slot 0 is free again.
@rpc("authority", "call_local", "reliable")
func _rpc_retire_first_mech(peer_id: int, team: int, idx: int) -> void:
	_start_swaps[peer_id] = true  # T754: the mech spawned next is its start pick -- the full drop
	if idx < 0 or idx >= _team_mechs[team].size():
		return
	_retire(_team_mechs[team][idx])
	if _peer_slot_used.has(peer_id):
		_peer_slot_used[peer_id][0] = false

func _retire(m: Node) -> void:
	m.is_dead = true  # out of snapshots, targeting and input-silence checks
	m.set_meta("retired", true)  # but it didn't die (stats)
	m.visible = false
	m.process_mode = Node.PROCESS_MODE_DISABLED
	(m.get_node("CollisionShape3D") as CollisionShape3D).set_deferred("disabled", true)

func _refresh_team_bars(team: int) -> void:
	if team == _local_team:
		var ally_mechs: Array = []
		for m in _team_mechs[team]:
			if m != player_mech:
				ally_mechs.append(m)
		hud.setup_ally_bars(ally_mechs)
	else:
		hud.setup_bot_bars(_team_mechs[team])

func _squad_lives(entry: Dictionary) -> int:
	var n := 0
	for sq in entry.get("squad", []):
		if sq.get("mech", "") != "":
			n += 1
	return maxi(1, n)

# ---- T198: bot squads ----
# A dead bot comes back in its next squad mech after about the time a human spends in
# the picker. Physics-tick timer (deterministic in ticks, V-determinism) and pause-aware.
const BOT_RESPAWN_S := 3.0
var _bot_slots_used: Dictionary = {}  # roster_idx -> squad slots spent (slot 0: the first spawn)

func _on_bot_mech_died(bp: Node, ri: int) -> void:
	if _match_over or bp.get("lives") <= 0:
		return
	await get_tree().create_timer(BOT_RESPAWN_S, false, true).timeout
	if _match_over or not is_instance_valid(bp):
		return
	var roster: Array = Game.mp_active_match["roster"]
	if ri < 0 or ri >= roster.size():  # B138: the roster changed during the wait (match over, back to the lobby)
		return
	var squad: Array = roster[ri]["squad"]
	var used: Array = _bot_slots_used.get(ri, [0])
	var free: Array = []
	for i in squad.size():
		if not used.has(i) and squad[i].get("mech", "") != "":
			free.append(i)
	if free.is_empty():
		return
	var slot := respawn_pick(int(roster[ri]["team"]), squad, free)
	used.append(slot)
	_bot_slots_used[ri] = used
	var md: Resource = load(String(squad[slot]["mech"]))
	_rpc_spawn_next_bot.rpc(ri, slot, bot_spawn(roster[ri]["team"], float(md.walk_speed)))  # T750

## T678 (user 2026-12-10: "bots should pick their next mech on respawn by how they're doing on beacons, and whether
## those beacons are defended, far away from available spawn points, etc."): of a bot's unspent squad slots --
## a beacon of ours with an enemy within PICK_NEAR_M (and we hold at least as many as they do) -> the toughest
## (health + shield); behind on beacons, or the nearest one not ours over PICK_FAR_M from where it will spawn -> the
## fastest; otherwise (and in a death match) the next in order, as before.
const PICK_NEAR_M := 30.0  # calibration knob
const PICK_FAR_M := 70.0   # calibration knob

func respawn_pick(team: int, squad: Array, free: Array) -> int:
	if deathmatch or free.size() == 1:
		return free[0]
	var pts := spawn_points(team)
	var from: Vector3 = pts[bot_spawn(team)] if not pts.is_empty() else Vector3.ZERO
	var ours := 0
	var theirs := 0
	var threatened := 0
	var open_d := INF
	for b in get_tree().get_nodes_in_group("beacons"):
		var bp: Vector3 = (b as Node3D).global_position
		var o := int(b.get("owner_team"))
		if o == team:
			ours += 1
			for m in _team_mechs[1 - team]:
				if is_instance_valid(m) and not m.is_dead and bp.distance_to(m.global_position) < PICK_NEAR_M:
					threatened += 1
					break
		else:
			theirs += 1 if o == 1 - team else 0
			open_d = minf(open_d, from.distance_to(bp))
	var want := ""
	if threatened > 0 and ours >= theirs:
		want = "tough"
	elif theirs > ours or open_d > PICK_FAR_M:
		want = "fast"
	if want == "":
		return free[0]
	var best: int = free[0]
	var best_v := -INF
	for i in free:
		var md: Resource = load(String(squad[i]["mech"]))
		var v: float = float(md.walk_speed) if want == "fast" else float(md.max_health) \
				+ (float(md.shield_max_hp) if md.has_shields else 0.0) + (float(md.energy_shield_max_hp) if md.has_energy_shield else 0.0)
		if v > best_v:
			best_v = v
			best = i
	return best

# ---- T264: drops from destroyed bots (HUMAN_FOUND 2026-11-05; user: coins by bot difficulty
# + powerups repair / ammo / damage boost / speed boost) ----
# Server-authoritative: the server rolls the drop, every peer shows it (_rpc_spawn_pickup),
# the server sees a mech walk over it, applies it and removes it everywhere. Coins are
# tallied per peer and paid with the match result (Game._apply_match); bots take powerups
# but never coins (T352).
# ponytail: pickups already on the ground aren't in the late-join snapshot; a late joiner
# sees only drops made after it joined.
const Pickup := preload("res://scripts/Pickup.gd")
const DROP_COINS := [2, 4, 6, 10, 16]  # by bot difficulty, EASY .. ELITE
const POWERUPS := ["repair", "ammo", "damage", "speed"]
# T362 (HUMAN_FOUND 2026-11-08 late: "Powerups should randomly spawn on the battlefield, not be
# dropped by bots"): the server puts one at a random spot on the navmesh (somewhere a mech can
# walk) every POWERUP_EVERY_S, never more than POWERUP_CAP on the ground. Bots still drop coins.
const POWERUP_EVERY_S := 10.0   # calibration knob; T414 (HUMAN_FOUND: "50% more often"): was 15
const POWERUP_CAP := 6          # calibration knob; T414: was 4, grows with the rate
const KILL_BOUNTY_SHARE := 0.5  # T364: share of a kill's worth the killer adds to its own bounty (calibration knob)
var kills_by_ri := {}       # T364 server: roster idx -> kills this match
var kill_coins_by_ri := {}  # T364 server: roster idx -> coins its kills are worth (paid at match end)
var powerup_every_s := POWERUP_EVERY_S  # probes shorten it
var _powerup_t := 0.0
const PICKUP_R := 2.2       # m, horizontal reach of a mech walking over it
const PICKUP_LIFE_S := 120.0  # T351 60 s; T383 (user 2026-11-09: "Increase drop despawning time to 2 minutes")
# T343 (HUMAN_FOUND Q6, user: Pegasus "healed full from 20% ... Only happened once"): bots dying
# close together leave several repair kits within one step's reach, and every kit in reach was
# taken the same tick -- three kits = +105%. A mech takes one repair kit per REPAIR_GAP_S; the
# rest stay on the ground.
const REPAIR_GAP_S := 2.0
var coins_picked := {}      # server: peer_id -> coins picked up this match
var _pickups := {}          # every peer: id -> Pickup
var _next_pickup_id := 1
var _drop_rng: RandomNumberGenerator = null  # its own stream: drops don't shift Game.rng

func _on_bot_drop(mech: Node3D) -> void:
	if _match_over or not multiplayer.is_server():
		return
	if _drop_rng == null:
		_drop_rng = RandomNumberGenerator.new()
		_drop_rng.seed = hash(["drops", Game.mp_lobby.get("match_seed", 0)])
	var at: Vector3 = mech.global_position
	# T470 (HUMAN_FOUND 2026-11-18: "Coins don't appear to be modified by kill count, just give base
	# coins"): the coin a bot drops is worth what the bot is worth to its killer -- its base plus the
	# bounty it built this life (T364; it was the base alone)
	_rpc_spawn_pickup.rpc(_next_pickup_id, "coin", at + Vector3(1.5, 0, 0), kill_coins(mech))
	_next_pickup_id += 1

## T362 / T364: a mech's worth to its killer -- its base (a bot's by its difficulty, a player's 0)
## plus the bounty it built up this life.
func kill_coins(victim: Node) -> int:
	var bounty: int = int(victim.get("bounty")) if victim.get("bounty") != null else 0
	if int(victim.get("owner_peer_id")) > 0:
		return bounty
	var src: Node = victim.get("_input_source")
	var diff: int = int(src.get("difficulty")) if src != null and src.get("difficulty") != null and int(src.get("difficulty")) >= 0 \
		else int(Game.settings.get("bot_difficulty", 1))
	return DROP_COINS[clampi(diff, 0, DROP_COINS.size() - 1)] + bounty

## T362: one powerup (`kind`, or a random one) at a random walkable spot. Server. False when
## there's no navmesh to place it on (yet).
func spawn_map_powerup(kind := "") -> bool:
	if _drop_rng == null:
		_drop_rng = RandomNumberGenerator.new()
		_drop_rng.seed = hash(["drops", Game.mp_lobby.get("match_seed", 0)])
	if _nav_region == null or _nav_region.navigation_mesh == null or _nav_region.navigation_mesh.get_polygon_count() == 0:
		return false
	# T415 (HUMAN_FOUND: "On Badlands, a damage powerup spawned in the sky and floated there."): the
	# navmesh also covers ruin roofs and wall tops; only a point a mech can walk to from a spawn counts
	var navmap := get_world_3d().navigation_map
	var from: Vector3 = spawn_points(0)[0]
	var at := Vector3.INF
	for _try in 8:
		var p: Vector3 = NavigationServer3D.map_get_random_point(navmap, 1, true)
		var path := NavigationServer3D.map_get_path(navmap, from, p, true)
		if not path.is_empty() and path[path.size() - 1].distance_to(p) <= 1.5:
			at = p
			break
	if at == Vector3.INF:
		return false
	if kind == "":
		kind = POWERUPS[_drop_rng.randi() % POWERUPS.size()]
	_rpc_spawn_pickup.rpc(_next_pickup_id, kind, at, 0)
	_next_pickup_id += 1
	return true

func _tick_map_powerups(delta: float) -> void:
	_powerup_t += delta
	if _powerup_t < powerup_every_s:
		return
	_powerup_t = 0.0
	var on_ground := _pickups.values().filter(func(p): return is_instance_valid(p) and (p as Pickup).kind != "coin").size()
	if on_ground < POWERUP_CAP:
		spawn_map_powerup()

@rpc("authority", "call_local", "reliable")
func _rpc_spawn_pickup(id: int, kind: String, pos: Vector3, value: int) -> void:
	var pk := Pickup.new()
	pk.name = "Pickup_%d" % id
	pk.setup(kind, value)
	add_child(pk)
	pk.global_position = pos
	_pickups[id] = pk

# Server: drop it here at once, then tell the clients (a call_local RPC from inside the
# physics loop let the same pickup be collected again -- and touched after its free).
func _remove_pickup(id: int) -> void:
	_drop_pickup_local(id)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_remove_pickup.rpc(id)

@rpc("authority", "call_remote", "reliable")
func _rpc_remove_pickup(id: int) -> void:
	_drop_pickup_local(id)

func _drop_pickup_local(id: int) -> void:
	var pk = _pickups.get(id)
	_pickups.erase(id)
	if is_instance_valid(pk):
		pk.queue_free()

func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or _match_over:
		return
	_tick_map_powerups(_delta)  # T362
	if _pickups.is_empty():
		return
	var hits: Array = []  # [id, mech] -- applied after the scan, never mid-iteration
	var expired: Array = []
	for id in _pickups:
		var pk = _pickups[id]
		# T413 (HUMAN_FOUND: "Coins should not vanish."): only powerups time out
		if not is_instance_valid(pk) or ((pk as Pickup).age > PICKUP_LIFE_S and (pk as Pickup).kind != "coin"):
			expired.append(id)
			continue
		var p: Vector3 = (pk as Node3D).global_position
		var taker: Node = null
		for t in 2:
			for m in _team_mechs[t]:
				# T352: bots take powerups too; coins are for players only
				if taker == null and is_instance_valid(m) and not m.is_dead \
						and (int(m.owner_peer_id) > 0 or (pk as Pickup).kind != "coin"):
					var d: Vector3 = (m as Node3D).global_position - p
					if Vector2(d.x, d.z).length() < PICKUP_R and absf(d.y) < 4.0:
						taker = m
		if taker != null:
			hits.append([id, taker])
	for id in expired:
		_remove_pickup(id)  # expired: just gone
	for h in hits:
		if _pickups.has(h[0]):
			if (_pickups[h[0]] as Pickup).kind == "repair" and Engine.get_physics_frames() \
					- int(h[1].get_meta("repair_frame", -1000000)) < int(REPAIR_GAP_S * Engine.physics_ticks_per_second):
				continue  # T343: one kit at a time
			_collect(h[0], _pickups[h[0]], h[1])

func _collect(id: int, pk: Pickup, m: Node) -> void:
	var pid: int = int(m.owner_peer_id)
	match pk.kind:
		"coin":
			coins_picked[pid] = int(coins_picked.get(pid, 0)) + pk.value
		"repair":
			m.set_meta("repair_frame", Engine.get_physics_frames())  # T343
			m.health = minf(m.health + m.max_health * 0.35, m.max_health)
			if multiplayer.has_multiplayer_peer():
				m.rpc(&"_sync_health", m.health)  # at once (the snapshots carry it too, T474)
		"ammo":
			m.call("refill_ammo")
		"damage", "speed":  # T332: powerup_duration is the pilot's own skill
			m.rpc(&"_rpc_boost", pk.kind, 10.0 * (1.0 + float(m.call("skill", "powerup_duration"))))
	# T351: taken, not expired -- every peer plays the pop, the taker gets the toast and the sound.
	# Server: at once here (no call_local RPC inside the physics loop, see _remove_pickup), then the clients.
	_pickups.erase(id)
	_collect_fx(pk, pid, pk.kind, pk.value)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_collect_pickup.rpc(id, pid, pk.kind, pk.value)

@rpc("authority", "call_remote", "reliable")
func _rpc_collect_pickup(id: int, taker_peer: int, kind: String, value: int) -> void:
	var pk = _pickups.get(id)
	_pickups.erase(id)
	_collect_fx(pk, taker_peer, kind, value)

func _collect_fx(pk, taker_peer: int, kind: String, value: int) -> void:
	if is_instance_valid(pk):
		pk.call("collect")
		SoundManager.play_sfx("pickup", (pk as Node3D).global_position)  # T351 hook: silent until the file arrives
	if taker_peer > 0 and taker_peer == multiplayer.get_unique_id() and hud != null:
		hud.call("pickup_toast", PICKUP_TOASTS.get(kind, kind.to_upper()) if kind != "coin" else "+%d COINS" % value,
			Pickup.COLORS.get(kind, Color.WHITE))

const PICKUP_TOASTS := {"repair": "REPAIR  +35% HP", "ammo": "AMMO REFILLED", "damage": "DAMAGE x1.5  (10 s)",
	"speed": "SPEED x1.3  (10 s)"}

# T203: a bot spawns where its team is needed: near beacons the team doesn't hold
# (neutral, enemy, contested), away from enemies already standing there. Server-only
# (beacon state + positions are authoritative there), result rides the spawn RPC.
# T750 (user 2026-12-14: "spawning strategically, and paying attention to what it looks like the teammates are
# doing"): nearness is walk time at the mech's own speed (`walk`; the default 2.0 keeps the old 30 m scale), and a
# beacon a teammate's bot will reach sooner than this one could from there counts spawn_taken_w as much -- unless an
# enemy is near it (SPAWN_THREAT_R / 2): a defended beacon wants more guns.
const SPAWN_THREAT_R := 40.0
var spawn_taken_w := 0.1  # calibration knob (probes set 1.0 for the bare geometry)
func bot_spawn(team: int, walk := 2.0) -> int:
	var best := 0
	var best_s := -INF
	var pts := spawn_points(team)
	var beacons := get_tree().get_nodes_in_group("beacons")
	var first_eta: Array = []
	for b in beacons:
		first_eta.append(Game.ai_director_first_eta(b, team, null))
	for i in pts.size():
		if not spawn_open(team, i):
			continue
		var p: Vector3 = pts[i]
		var s := 0.0
		for k in beacons.size():
			var b: Node3D = beacons[k]
			if b.get("state") != team + 1:
				var t := p.distance_to(b.global_position) / maxf(walk, 0.1)
				var taken := float(first_eta[k]) < t and not _foe_near(team, b.global_position, SPAWN_THREAT_R * 0.5)
				s += (spawn_taken_w if taken else 1.0) * 15.0 / (15.0 + t)
		for m in _team_mechs[1 - team]:
			if is_instance_valid(m) and not m.is_dead and p.distance_to(m.global_position) < SPAWN_THREAT_R:
				s -= 0.5
		if s > best_s:
			best_s = s
			best = i
	return best

func _foe_near(team: int, p: Vector3, r: float) -> bool:
	for m in _team_mechs[1 - team]:
		if is_instance_valid(m) and not m.is_dead and p.distance_to(m.global_position) < r:
			return true
	return false

## T462 (see Mech.rpc_fx): a respawn mid-match -- the server holds its unreliable RPCs a moment.
func _spawn_ack(m: Node) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		m.call("hold_fx_after_respawn")

# Server -> all: spawn a bot's next squad mech (same order on every peer: snapshots
# address mechs by their index in _team_mechs).
@rpc("authority", "call_local", "reliable")
func _rpc_spawn_next_bot(ri: int, slot: int, spawn: int) -> void:
	var roster: Array = Game.mp_active_match["roster"]
	if ri < 0 or ri >= roster.size() or slot >= roster[ri]["squad"].size():
		return
	var entry: Dictionary = roster[ri]
	var mech_def = _load_mech_def(entry["squad"][slot].get("mech", ""))
	if mech_def == null:
		push_error("[Arena] _rpc_spawn_next_bot: cannot load squad slot %d of roster %d" % [slot, ri])
		return
	var team: int = entry["team"]
	var team_size := 0
	var tidx := -1
	for i in roster.size():
		if roster[i].get("team", -1) == team:
			if i == ri:
				tidx = team_size
			team_size += 1
	if spawn < 0 or spawn >= spawn_points(team).size():
		spawn = 0
	var m: CharacterBody3D = _spawn_one_mech(mech_def, team, tidx, team_size,
		entry["squad"][slot].get("weapons", []), "Mech_r%d_s%d" % [ri, slot], spawn)
	m.owner_peer_id = 0
	m.roster_idx = ri
	_spawn_ack(m)  # T462
	_apply_skills(m)
	if drops:
		_begin_drop(m, DROP_RESPAWN_S)  # T754
	var bp: Node = get_node_or_null("BotPlayer_%d_%d" % [team, tidx])
	if bp != null:
		_add_nav_agent(m)
		bp.call("possess", m)
		m.died.connect(Callable(bp, "on_pawn_destroyed"))
		if multiplayer.is_server():
			m.died.connect(_on_bot_mech_died.bind(bp, ri))
			m.died.connect(_on_bot_drop.bind(m))  # T264
	_refresh_team_bars(team)

# T203: spawn height = the real floor under the spot. The Penrose terraces don't follow
# the bowl formula's circles exactly: a lane near a riser spawned mechs inside the step above
# (stuck, falling in place). The match-start spawn runs before the floor exists = formula.
func _ground_y(x: float, z: float, y0: float = NAN) -> float:
	if is_nan(y0):
		y0 = _map.ground_y(x, z)
	if not is_inside_tree():
		return y0
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, y0 + 4.5, z), Vector3(x, y0 - 4.0, z))
	var ex: Array[RID] = []
	for m in get_tree().get_nodes_in_group("mechs"):
		ex.append((m as CollisionObject3D).get_rid())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if not hit.is_empty() else y0




func _create_nav_region() -> void:
	_nav_region = NavigationRegion3D.new()
	var nav_mesh := NavigationMesh.new()
	# Agent dimensions: mechs are ~3m tall and 2m wide; keep radius snug so
	# bots fit through Penrose wall gaps.
	nav_mesh.agent_radius     = 0.75  # whole cells: Godot ceils to cell_size (0.8 -> 1.5 m)
	if _map != null and _map.get("nav_agent_radius") != null:  # T488: per map (Corvette's corners)
		nav_mesh.agent_radius = float(_map.get("nav_agent_radius"))
	nav_mesh.agent_height     = 3.9   # 13 x cell_height
	# B67: a mech steps up at most Mech._MAX_STEP (0.37 m); the old 2.2 m climb let paths
	# run up ledges no mech can climb. 0.6 m (2 cells) still reaches every beacon by stairs.
	nav_mesh.agent_max_climb  = 0.6
	# T740 (user: bots try to climb a Badlands hill / the Giza pyramids): a mech stands on 45 deg at
	# most (CharacterBody3D floor_max_angle); 60 sent paths up 46-56 deg ground (Badlands' canyon ends
	# and edge berm, the small pyramid's corner edges) where bots slid back. Just under 45 for margin.
	nav_mesh.agent_max_slope  = 44.0
	# 0.75m cells give good wall-gap resolution without blowing up bake time.
	nav_mesh.cell_size        = 0.75
	nav_mesh.cell_height      = 0.3
	# B67: the default source is the region's own children (none) -> 0 polygons, every
	# bot path came back empty and bots steered straight into walls. Bake from the
	# arena's static colliders instead (mechs are CharacterBody3D, not parsed).
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_collision_mask = 1  # T803: the map's layer; an Everest's shield (layer 2) baked in as a wall at its spawn
	nav_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nav_mesh.geometry_source_group_name = &"nav_source"
	add_to_group(&"nav_source")
	_nav_region.navigation_mesh = nav_mesh
	add_child(_nav_region)
	# Bake on a background thread so the first frame isn't blocked.
	_nav_region.bake_finished.connect(func():
		_prune_nav_islands()
		print("[Arena] NavMesh baked OK"))
	_nav_region.bake_navigation_mesh(true)

## T464: drop navmesh pieces no spawn point is on (box and roof tops, sealed pockets). Nothing walks
## there, and Godot's path search into one logs "It's not expect to not find the most reachable
## polygons" (map_stuck kept hitting it as maps gained cover). Pieces join where two polygons share
## an edge, as the navigation map joins them.
func _prune_nav_islands() -> void:
	var nm := _nav_region.navigation_mesh
	var verts := nm.get_vertices()
	var n := nm.get_polygon_count()
	var vid := {}  # quantized position -> one id (vertices may repeat per polygon)
	var ids := PackedInt32Array()
	for v in verts:
		var key := Vector3i((v * 100.0).round())
		if not vid.has(key):
			vid[key] = vid.size()
		ids.append(vid[key])
	var root: Array = range(n)
	var edge_poly := {}
	for i in n:
		var poly := nm.get_polygon(i)
		for k in poly.size():
			var a := ids[poly[k]]
			var b := ids[poly[(k + 1) % poly.size()]]
			var e := mini(a, b) * 4194304 + maxi(a, b)
			if edge_poly.has(e):
				root[_nav_root(root, i)] = _nav_root(root, edge_poly[e])
			else:
				edge_poly[e] = i
	var keep := {}
	for t in 2:
		for s in spawn_points(t):
			var best := -1
			var best_d := INF
			for i in n:
				var poly := nm.get_polygon(i)
				var c := Vector3.ZERO
				for k in poly:
					c += verts[k]
				var d := (c / poly.size()).distance_squared_to(s)
				if d < best_d:
					best_d = d
					best = i
			if best >= 0:
				keep[_nav_root(root, best)] = true
	if keep.is_empty():
		return
	var polys: Array = []
	for i in n:
		if keep.has(_nav_root(root, i)):
			polys.append(nm.get_polygon(i))
	if polys.size() == n:
		return
	nm.clear_polygons()
	for p in polys:
		nm.add_polygon(p)
	nm.emit_changed()
	print("[Arena] navmesh: %d island polygons dropped of %d" % [n - polys.size(), n])

func _nav_root(root: Array, i: int) -> int:
	while root[i] != i:
		root[i] = root[root[i]]
		i = root[i]
	return i

func _start_snapshot_timer() -> void:
	var t := Timer.new()
	t.name = "SnapshotTimer"
	t.wait_time = 1.0 / 20.0
	t.autostart = true
	t.timeout.connect(_snapshot_tick)
	add_child(t)

func _snapshot_tick() -> void:
	if not Game.mp_live:
		return  # T159/V52: a client hasn't loaded Arena yet, or everyone is leaving
	_check_input_silence()
	var snapshots := snapshot_entries()
	# T558: no mech alive (all in the picker) still sends one -- empty -- so a client's silence check
	# (_check_host_silence) never takes a quiet match for a dead server
	for p in Game.stream_peers():  # T511: not into a client still loading the Arena
		_rpc_snapshot.rpc_id(p, snapshots)

## One snapshot: an entry per living mech (T664: split out of _snapshot_tick so a probe can read it).
func snapshot_entries() -> Array:
	var snapshots: Array = []
	var st := Time.get_ticks_msec() * 0.001  # T150: server send time, the interpolation timeline
	for team in range(2):
		for idx in range(_team_mechs[team].size()):
			var m = _team_mechs[team][idx]
			if not is_instance_valid(m) or m.get("is_dead"):
				continue
			var e := {
				"st": st,
				"team": team,
				"idx": idx,
				"pos": m.global_position,
				"quat": m.global_transform.basis.get_rotation_quaternion(),
				"vel": m.velocity,
				"torso_y": m.torso.rotation.y,
				"pitch": m.get("_camera_pitch"),  # T329: guns tilt with the aim on every peer
				"hp": m.health,  # T474: health rides every snapshot (Mech.receive_snapshot)
			}
			# T504: and the lock state (names), when there is one -- absent = none
			var lk_t = m.get("locked_target")
			var lk_e = m.get("lock_eligible_target")
			if is_instance_valid(lk_t) or is_instance_valid(lk_e):
				e["lk"] = [String(lk_t.name) if is_instance_valid(lk_t) else "", String(lk_e.name) if is_instance_valid(lk_e) else ""]
			var rl := {}  # T512: each reloading slot's time left
			var ws: Array = m.get_weapons()
			for wi in ws.size():
				if is_instance_valid(ws[wi]) and ws[wi].has_method("is_reloading") and ws[wi].is_reloading():
					rl[wi] = float(ws[wi].get("_reload_timer"))
			if not rl.is_empty():
				e["rl"] = rl
			if float(m.get("frost_lv")) > 0.0:  # T664 / T682: RIME's frost level, for the owner's prediction (Mech.frost)
				e["fz"] = float(m.get("frost_lv"))
			if m.get("lunging") and m.get("_charge"):  # T499: the set-off speed carries turn losses -> glow / pose
				e["lv"] = m.get("_charge_v0")
				e["ll"] = m.get("_charge_l0")  # T513: the charge level (ram / glow)
			if m.owner_peer_id > 1:  # T205: a client's mech -> its prediction's reference
				e["ack"] = m.input_ack
				e["ackt"] = m.input_ack_ticks
				if float(m.get("flight_t")) >= 0.0:  # T790: the leap's clock, and that one is coming
					e["af"] = m.get("flight_t")
				elif float(m.get("_aval_in")) >= 0.0:
					e["aw"] = true
				if m.get("lunging"):  # B131: the owner's lunge clock rides the snapshot too
					e["lt"] = m.get("lunge_t")
					e["ld"] = m.get("_lunge_dir")
					if m.get("_charge"):  # T473: and the charge's set-off speed, end clock, impact
						e["lv"] = m.get("_charge_v0")
						var ce: float = m.get("_charge_end_t")
						e["le"] = -1.0 if is_inf(ce) else ce
						e["lh"] = m.get("_lunge_hit")
			snapshots.append(e)
	return snapshots

# T150: client clock offset = min(receive - server send) ~ clock offset + minimum
# one-way delay. Mapping server send times through it strips network jitter from
# the interpolation timeline. Relaxes upward slowly so clock drift can't strand it.
var _snap_clock_offset: float = INF

# T214 (B90): a client notices a dead or unreachable server by silence: the server streams
# snapshots at 20 Hz all match long, so this long without one means it's gone (ENet's own
# timeout is a 45 s backstop now, Game.PEER_TIMEOUT_MS). Armed by the first snapshot (a
# client waits silently for live), off at match end (the stream stops by design).
const HOST_SILENCE_MS := 6000
var _last_snapshot_ms := 0

func _check_host_silence() -> void:
	if _last_snapshot_ms == 0 or _match_over or multiplayer.is_server() \
			or not multiplayer.multiplayer_peer is WebSocketMultiplayerPeer:  # T558: was ENet, dead since T422
		return
	if Time.get_ticks_msec() - _last_snapshot_ms > HOST_SILENCE_MS:
		_last_snapshot_ms = 0
		print("[Arena] no snapshot from the server for %.0f s: leaving" % (HOST_SILENCE_MS / 1000.0))
		Game._leave_server()

# T465 (B148): its own ENet channel (transfer channel 1). Every unreliable_ordered RPC on channel 0
# shares one ENet sequence, and a reordering link drops whatever arrives behind a newer packet: a
# firefight's effect RPCs knocked out ~1/3 of the snapshots (remote mechs froze 0.3-0.6 s on the bad
# link, dedicated_server@bad interp_smoothness). net_security rule 7 keeps the channel to itself.
@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _rpc_snapshot(snapshots: Array) -> void:
	_last_snapshot_ms = Time.get_ticks_msec()  # T214
	Game.server_heard = true  # B101: the server has us connected; our input may flow
	if snapshots.is_empty():
		return  # T558: the heartbeat of a match with no mech alive -- nothing to place, no clock sample
	var now := Time.get_ticks_msec() * 0.001
	var st: float = float(snapshots[0].get("st", now))
	_snap_clock_offset = minf(_snap_clock_offset + 0.0002, now - st)
	var local_t := st + _snap_clock_offset
	for entry in snapshots:
		var t: int = entry.get("team", -1)
		var i: int = entry.get("idx", -1)
		if t < 0 or t >= 2 or i < 0 or i >= _team_mechs[t].size():
			continue
		var m = _team_mechs[t][i]
		if is_instance_valid(m):
			m.receive_snapshot(entry, local_t)

