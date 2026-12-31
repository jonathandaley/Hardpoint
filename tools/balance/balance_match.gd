extends Node
# T209: one headless all-bot match for the balance tester (tools/balance_eval.py, T589: tools/balance/run_v3.py).
# Every roster slot is an Elite bot with a 5-mech squad; bots respawn into their squads as in a real match (T198).
# User args: seed=<n> size=<team size> max_s=<sim seconds> mode=beacons|deathmatch (timer off: the natural
# length) map=<MapDef path> diff=<0..4, Elite>
# T589 (balance suite v3): aim=elite|human (AIInputSource.HUMAN_AIM: calibrated on recorded human play);
# team0= / team1= a SETUP for every mech of that side: "random" (seeded random mech + one-family picks from
# the live catalogs, as T209) or "<Mech>:<FAMILY>" (that weapon family in every slot) or "<Mech>:STOCK".
# T836: "heavyfirst" / "heavylater" (see _order_squad; tools/balance/heavy_first.py).
# Prints one line per mech life, then the match:
#   [bal] {"mech", "wpn", "setup", "team", "dealt", "taken", "kills", "assists", "alive_s", "won", "shots",
#          "hits", "abil", "beacon_s", "caps", "band" {range band m: damage dealt}, ...}
#   [bal-pair] {"att", "vic", "dmg", "kills"}       attacker setup -> victim setup (T243; T589: setups)
#   [bal-aim] {"band": [n, p50, p75, p90] deg}       aim error at each shot, as tools/balance/aim_calibrate.py
#   [bal-match] {"winner", "t", "map", "size", "mode", "aim", "team0", "team1"}

const Lobby := preload("res://scripts/Lobby.gd")
const AI := preload("res://scripts/AIInputSource.gd")
const MechS := preload("res://scripts/Mech.gd")
const BANDS := [25.0, 50.0, 100.0, INF]  # damage / aim range bands, upper edges (m)
const ASSIST_S := 10.0

var _arg := {"seed": "1", "size": "3", "max_s": "420", "mode": "beacons", "map": "", "diff": "4",
	"aim": "elite", "ai0": "0", "ai1": "0", "team0": "random", "team1": "random"}
var _born: Dictionary = {}  # mech -> tick first seen
var _gone: Dictionary = {}  # mech -> tick first seen dead
var _map_name := "?"
var _pairs: Dictionary = {}  # "att|vic" setups -> [damage, kills]
var _still: Dictionary = {}  # mech -> [census samples alive, of them not moving, last pos]
var _lock: Dictionary = {}  # T339: lock-weapon mech -> [samples a lock was possible, of them locked]
const TRADE_S := 5.0  # T679: a death is traded when its killer dies within this
var _deaths: Array = []  # T679: [victim, killer, tick]
var _slower: Dictionary = {}  # T679: mech -> the enemy that last slowed it
var _st: Dictionary = {}  # T589: mech -> {shots, hits, abil, beacon_s, caps, assists, band: [4], hurt: {att: t}}
var _cool: Dictionary = {}  # weapon -> cooling last frame (a shot = its cooldown starting)
var _abil_was: Dictionary = {}  # mech -> {ability key: busy at the last census}
var _ammo: Dictionary = {}  # T592: weapon -> ammo last frame
var _aim_err: Array = [[], [], [], []]  # per band: |aim error| deg at shots
var _t := 0
var _fam_of: Dictionary = {}  # weapon scene path -> family ("RIFLE")

static func _mech_name(m: Node) -> String:
	if m == null or not is_instance_valid(m):
		return "?"
	var spawn: Resource = load(m.get_meta("spawn", [""])[0]) if m.has_meta("spawn") else null
	return String(spawn.display_name) if spawn != null else String(m.name)

## "Pegasus:RIFLE": the mech and its weapon family (MIX when its guns differ).
func _setup(m: Node) -> String:
	if m == null or not is_instance_valid(m):
		return "?"
	var fams := {}
	for w in m.get_weapons():
		fams[_fam_of.get(w.scene_file_path, "?")] = true
	return "%s:%s" % [_mech_name(m), fams.keys()[0] if fams.size() == 1 else "MIX"]

static func _band(d: float) -> int:
	for i in BANDS.size():
		if d < BANDS[i]:
			return i
	return BANDS.size() - 1

func _attacker(source: Node) -> Node:
	var att: Node = source
	while att != null and is_instance_valid(att) and not att.is_in_group("mechs") and att.get("owner_mech") == null:
		att = att.get_parent()
	if att != null and is_instance_valid(att) and att.get("owner_mech") != null:
		att = att.get("owner_mech")
	return att if att != null and is_instance_valid(att) and att.is_in_group("mechs") else null

func _on_damage(amount: float, source: Node, victim: Node) -> void:
	var att := _attacker(source)
	var key := "%s|%s" % [_setup(att), _setup(victim)]
	var p: Array = _pairs.get(key, [0.0, 0])
	p[0] += amount
	_pairs[key] = p
	if att != null and _st.has(att) and _st.has(victim):
		var bd: Array = _st[att]["band"]
		bd[_band((att as Node3D).global_position.distance_to((victim as Node3D).global_position))] += amount
		_st[victim]["hurt"][att] = _t
		# T679: damage on an enemy holding a beacon (on it, among its capturers)
		for b in get_tree().get_nodes_in_group("beacons"):
			if ((b.get("_capturers") as Dictionary).get(int(victim.get("team")), []) as Array).has(victim):
				_st[att]["dmg_holders"] += amount
				break
		# T679: who slowed it last -- RIME's frost or an AVALANCHE landing (the slow_s it leaves)
		if source != null and (source == att or (source.get_script() != null and String(source.get_script().resource_path).contains("Frost"))):
			_slower[victim] = att
	# T679: what ANCHOR kept off it (the hit would have been amount / ANCHOR_DAMAGE_IN unplanted)
	# T842: by `anchored`, which is what cuts the damage; since T703 the timer read here only ran while it wore off
	if _st.has(victim) and victim.get("anchored"):
		_st[victim]["soaked"] += amount * (1.0 / MechS.ANCHOR_DAMAGE_IN - 1.0)

func _on_died(victim: Node) -> void:
	var killer: Node = victim.get("last_attacker")
	if killer != null and is_instance_valid(killer) and _st.has(victim):
		# T679: a traded death -- its killer died to its team within TRADE_S
		for r in _deaths:
			if r[1] == victim and _t - int(r[2]) <= int(TRADE_S * 60.0) and is_instance_valid(r[0]) and _st.has(r[0]) \
					and int(r[0].get("team")) == int(killer.get("team")):
				_st[r[0]]["traded"] += 1
		_deaths.append([victim, killer, _t])
		# T679: a kill set up -- it died slowed (frost / avalanche) by a teammate of its killer
		var sl = _slower.get(victim)
		if sl != null and is_instance_valid(sl) and sl != killer and _st.has(sl) and int(sl.get("team")) == int(killer.get("team")) \
				and (float(victim.get("frost_lv")) > 0.0 or float(victim.get("slow_s")) > 0.0):
			_st[sl]["setups"] += 1
	_slower.erase(victim)
	for att in _st[victim]["hurt"]:
		if att != killer and is_instance_valid(att) and _st.has(att) and _t - int(_st[victim]["hurt"][att]) <= int(ASSIST_S * 60.0):
			_st[att]["assists"] += 1

func _on_hit(m: Node) -> void:
	if _st.has(m):
		_st[m]["hits"] += 1

func _on_captured(team: int, b: Node) -> void:
	for body in (b.get("_capturers") as Dictionary).get(team, []):
		if _st.has(body):
			_st[body]["caps"] += 1

## T836: "heavyfirst" / "heavylater": the same seeded hangar (2 heavies, 3 others) for the n-th bot of either side, opening
## in a heavy or in another mech; the rest of the order is the same.
var _nth := [0, 0]

func _order_squad(spec: String, team: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_arg["seed"]) * 100 + int(_nth[team])
	_nth[team] += 1
	var out: Array = []
	for heavy in [true, false, false, true, false]:
		var pool: Array = Lobby.ROSTER.filter(func(p) -> bool: return (float(load(p).max_health) >= Lobby.HEAVY_HP) == heavy)
		var md: Resource = load(pool[rng.randi() % pool.size()])
		out.append({"mech": md.resource_path, "weapons": Lobby.bot_weapon_paths(md, rng)})
	if spec == "heavylater":
		out.push_front(out.pop_at(1))
	return out

func _squad(spec: String, rng: RandomNumberGenerator) -> Array:
	var squad: Array = []
	for _i in 5:
		if spec == "random":
			var md: Resource = load(Lobby.ROSTER[rng.randi() % Lobby.ROSTER.size()])
			squad.append({"mech": md.resource_path, "weapons": Lobby.bot_weapon_paths(md, rng)})
		else:
			squad.append(setup_squad_entry(spec))
	return squad

## "<Mech>:<FAMILY>" / "<Mech>:STOCK" -> {mech, weapons}; empty weapons when the family doesn't fit.
static func setup_squad_entry(spec: String) -> Dictionary:
	var parts := spec.split(":")
	var md: Resource = load("res://resources/mechs/%s.tres" % parts[0])
	if parts[1] == "STOCK":
		return {"mech": md.resource_path, "weapons": md.weapon_slots.map(func(sl) -> String: return sl.weapon_scene.resource_path)}
	var by_size := {}
	for w in Lobby.WEAPON_CATALOG:
		if String(w["name"]).get_slice(" ", 0) == parts[1]:
			by_size[int(w["slot_size"])] = w["path"]
	var guns: Array = md.weapon_slots.map(func(sl) -> String: return by_size.get(int(sl.slot_size), ""))
	return {"mech": md.resource_path, "weapons": [] if guns.has("") else guns}

func _ready() -> void:
	for kv in OS.get_cmdline_user_args():
		var p: PackedStringArray = kv.split("=", true, 1)
		if p.size() == 2:
			_arg[p[0]] = p[1]
	for w in Lobby.WEAPON_CATALOG:
		_fam_of[w["path"]] = String(w["name"]).get_slice(" ", 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_arg["seed"])
	Game.loadout["team_size"] = int(_arg["size"])
	Game.loadout["sp_bots"] = []  # T602: a saved SP bot count would override size (fill to team_size instead)
	Game.settings["bot_difficulty"] = int(_arg["diff"])
	Game.loadout["mode"] = _arg["mode"]
	if _arg["map"] != "":
		Game.loadout["map_def"] = load(_arg["map"])
	Game.setup_sp_match()
	var md0 = Game.loadout.get("map_def")
	_map_name = String(md0.map_name) if md0 != null else "?"
	var first := {}  # T601: "<setup>+random" -- that setup is one bot's whole squad; every other bot on the side is random
	for e in Game.mp_active_match["roster"]:
		e["peer_id"] = 0  # the human slot plays as a bot too
		var spec := String(_arg["team%d" % int(e.get("team", 0))])
		if spec.ends_with("+random"):
			spec = spec.trim_suffix("+random") if not first.has(int(e.get("team", 0))) else "random"
			first[int(e.get("team", 0))] = true
		e["squad"] = _order_squad(spec, int(e.get("team", 0))) if spec.begins_with("heavy") else _squad(spec, rng)
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var won := [-1]
	arena.match_node.match_ended.connect(func(w: int) -> void: won[0] = w)
	arena.match_node.time_limit = 0.0  # T285: measure how long a death match runs on its own
	for b in get_tree().get_nodes_in_group("beacons"):
		b.captured.connect(_on_captured.bind(b))
	var max_ticks := int(float(_arg["max_s"]) * 60.0)
	while _t < max_ticks and won[0] < 0:
		await get_tree().physics_frame
		_t += 1
		_shots(arena)
		if _t % 30 == 0:
			_census(arena, _t)
	_census(arena, _t)
	var t := _t
	var kills := {}
	for team in 2:
		for m in arena.get("_team_mechs")[team]:
			if is_instance_valid(m) and m.is_dead and is_instance_valid(m.last_attacker):
				kills[m.last_attacker] = int(kills.get(m.last_attacker, 0)) + 1
				var key := "%s|%s" % [_setup(m.last_attacker), _setup(m)]
				var p: Array = _pairs.get(key, [0.0, 0])
				p[1] += 1
				_pairs[key] = p
	for team in 2:
		for m in arena.get("_team_mechs")[team]:
			if not is_instance_valid(m) or not _born.has(m):
				continue
			var wpn := "?"
			for w in m.get_weapons():
				wpn = w.scene_file_path.get_file().get_basename().trim_suffix("Light").trim_suffix("Heavy")
			var s: Dictionary = _st[m]
			print("[bal] " + JSON.stringify({"mech": _mech_name(m), "wpn": wpn, "setup": _setup(m), "team": team,
				"dealt": snappedf(m.damage_dealt_total, 0.1),
				"taken": snappedf(m.damage_taken_total, 0.1), "kills": int(kills.get(m, 0)), "assists": s["assists"],
				"alive_s": snappedf((int(_gone.get(m, t)) - int(_born[m])) / 60.0, 0.1), "won": won[0] == team, "died": bool(m.is_dead),
				"stall": snappedf(float(_still[m][1]) / maxf(1.0, float(_still[m][0])), 0.01) if _still.has(m) else 0.0,
				"map": _map_name, "lock_opp_s": (_lock[m][0] * 0.5) if _lock.has(m) else 0.0,
				"lock_s": (_lock[m][1] * 0.5) if _lock.has(m) else 0.0,
				"shots": s["shots"], "hits": s["hits"], "abil": s["abil"], "beacon_s": s["beacon_s"], "healed": float(m.get("healed_others_total")),
				"near_ally_s": s["near_ally_s"], "press_allies": s["press_allies"], "press_hurt": s["press_hurt"], "caps": s["caps"],
				"target_s": s["target_s"], "ready_s": s["ready_s"], "fire_s": s["fire_s"], "claim_s": s["claim_s"], "close_s": s["close_s"],  # T651
				"attn_s": s["attn_s"], "attn_n": s["attn_n"], "drawn_n": s["drawn_n"], "contest_s": s["contest_s"],  # T679
				"stomp_n": int(m.get("stomp_hits")), "soaked": snappedf(s["soaked"], 0.1),  # T680: stomp_n = enemies its AVALANCHE landings caught
				# T679: taken = health lost; shield_blk = what its shields took on top ("taken X, of which shield blocked Y")
				"hold_s": s["hold_s"], "dmg_holders": snappedf(s["dmg_holders"], 0.1), "shield_blk": snappedf(float(m.get("shield_blocked_total")), 0.1),
				"wall_enemy": int(m.get("wall_blocks")[0]), "wall_friendly": int(m.get("wall_blocks")[1]),
				"traded": s["traded"], "setups": s["setups"],
				"band": (s["band"] as Array).map(func(x): return snappedf(x, 0.1))}))
	for key in _pairs:
		var ab: PackedStringArray = String(key).split("|")
		print("[bal-pair] " + JSON.stringify({"att": ab[0], "vic": ab[1], "dmg": snappedf(_pairs[key][0], 0.1),
			"kills": _pairs[key][1], "map": _map_name}))
	var aim := {}
	for i in BANDS.size():
		var v: Array = _aim_err[i]
		v.sort()
		aim[str(i)] = [v.size()] + ([0.5, 0.75, 0.9].map(func(q): return snappedf(v[mini(v.size() - 1, int(q * v.size()))], 0.01)) if not v.is_empty() else [])
	print("[bal-aim] " + JSON.stringify(aim))
	print("[bal-match] " + JSON.stringify({"winner": won[0], "scores": arena.match_node.scores, "t": snappedf(t / 60.0, 0.1), "map": _map_name,
		"size": int(_arg["size"]), "mode": _arg["mode"], "aim": _arg["aim"], "team0": _arg["team0"], "team1": _arg["team1"]}))
	get_tree().quit(0)

## Every frame: shots (a weapon's cooldown starting, or its ammo dropping) and, at each, the aim error as aim_calibrate.py
## measures a human's -- the flat angle from the torso's aim to the nearest enemy within 20 deg / 400 m.
func _shots(arena: Node) -> void:
	for team in 2:
		for m in arena.get("_team_mechs")[team]:
			if not is_instance_valid(m) or m.is_dead or not _st.has(m):
				continue
			var shot := false
			for w in m.get_weapons():
				var c: bool = float(w.get("_cooldown")) > 0.0
				var a: int = int(w.get("ammo"))
				# T592: or a round used -- PATIENCE's cooldown (fire_rate 100) ends inside one frame
				if (c and not _cool.get(w, false)) or a < int(_ammo.get(w, a)):
					_st[m]["shots"] += 1
					shot = true
				_cool[w] = c
				_ammo[w] = a
			if shot:
				_aim_sample(arena, m, team)

func _aim_sample(arena: Node, m: Node3D, team: int) -> void:
	var fwd: Vector3 = -(m.get("torso") as Node3D).global_transform.basis.z
	var best := INF
	var best_d := 0.0
	for o in arena.get("_team_mechs")[1 - team]:
		if not is_instance_valid(o) or o.is_dead:
			continue
		var to: Vector3 = (o as Node3D).global_position - m.global_position
		var d := Vector2(to.x, to.z).length()
		if d < 1.0 or d > 400.0:
			continue
		var e := absf(rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z))))
		if e <= 20.0 and e < best:
			best = e
			best_d = d
	if best < INF:
		(_aim_err[_band(best_d)] as Array).append(best)

const CLOSE_M := 9.0  # T651: 0.75 x Mech.STOMP_R (12 m)

func _census(arena: Node, t: int) -> void:
	var beacons := get_tree().get_nodes_in_group("beacons")
	for team in 2:
		for m in arena.get("_team_mechs")[team]:
			if not is_instance_valid(m):
				continue
			if not _born.has(m) and not m.is_dead:
				_born[m] = t
				m.damage_event.connect(_on_damage.bind(m))
				m.died.connect(_on_died.bind(m))
				_st[m] = {"shots": 0, "hits": 0, "abil": 0, "beacon_s": 0.0, "caps": 0, "assists": 0, "band": [0.0, 0.0, 0.0, 0.0], "hurt": {},
					"near_ally_s": 0.0, "press_allies": 0, "press_hurt": 0,  # T601
					"target_s": 0.0, "ready_s": 0.0, "fire_s": 0.0, "claim_s": 0.0, "close_s": 0.0,  # T651
					"attn_s": 0.0, "attn_n": 0.0, "drawn_n": 0.0, "contest_s": 0.0, "stomp_n": 0, "soaked": 0.0,  # T679
					"hold_s": 0.0, "dmg_holders": 0.0, "traded": 0, "setups": 0}
				for w in m.get_weapons():
					w.hit_confirmed.connect(_on_hit.bind(m))
				var src: Node = m.get("_input_source")
				if src != null and "ab" in src:  # T840: tools/balance/ai_ab.py
					src.set("ab", int(_arg["ai%d" % team]))
				if src != null and _arg["aim"] == "human":
					src.set("aim_model", "human")
			if not m.is_dead and _born.has(m):  # stall share: alive, < 0.15 m since the last census
				var st: Array = _still.get(m, [0, 0, m.global_position])
				# T651: a planted ANCHOR stands still on purpose -- not a stall (v3_r4 read Denali 27% "stuck")
				# T707: since T703 the toggle plant is `anchored`; the timer only runs in the 3 s wear-off
				var planted: bool = bool(m.get("anchored")) or float((m.get("_ability_active_timers") as Dictionary).get("anchor", 0.0)) > 0.0
				if not planted:
					st[0] += 1
				if not planted and (m.global_position - (st[2] as Vector3)).length() < 0.15:
					st[1] += 1
				st[2] = m.global_position
				_still[m] = st
				# T589: ability presses (a cooldown / active timer / charge starting), time on a beacon
				var busy := {}
				for d in [m.get("_ability_cooldowns"), m.get("_ability_active_timers")]:
					for k in (d as Dictionary):
						busy[k] = busy.get(k, false) or float(d[k]) > 0.0
				if m.has_method("charging"):
					busy["charge"] = m.charging()
				var was: Dictionary = _abil_was.get(m, {})
				# T601: allies in a Heron's repair reach (18 m) -- all the time, and hurt ones (< 90%) at each press
				var near := 0
				var hurt := 0
				for a in arena.get("_team_mechs")[team]:
					if a != m and is_instance_valid(a) and not a.is_dead and (a as Node3D).global_position.distance_to(m.global_position) <= 18.0:
						near += 1
						hurt += 1 if float(a.health) < 0.9 * float(a.max_health) else 0
				if near > 0:
					_st[m]["near_ally_s"] += 0.5
				for k in busy:
					if busy[k] and not was.get(k, false):
						_st[m]["abil"] += 1
						_st[m]["press_allies"] += near
						_st[m]["press_hurt"] += hurt
				_abil_was[m] = busy
				for b in beacons:
					if ((b.get("_capturers") as Dictionary).get(team, []) as Array).has(m):
						_st[m]["beacon_s"] += 0.5
						if int(b.get("owner_team")) == team:
							_st[m]["hold_s"] += 0.5  # T679: on one its team owns (holding, not taking)
						if not ((b.get("_capturers") as Dictionary).get(1 - team, []) as Array).is_empty():
							_st[m]["contest_s"] += 0.5  # T679: holding it against an enemy on it
				# T679: attention drawn -- enemy bots with this mech as their target, and those firing at it
				var eyes := 0
				for e in arena.get("_team_mechs")[1 - team]:
					var eai: Node = e.get("_input_source") if is_instance_valid(e) and not e.is_dead else null
					if eai != null and eai.get("_target") == m:
						eyes += 1
						if eai.get("_firing"):
							_st[m]["drawn_n"] += 0.5
				if eyes > 0:
					_st[m]["attn_s"] += 0.5
					_st[m]["attn_n"] += 0.5 * eyes
				# T651 (bot play checker): what the bot's own AI saw -- a target; that target in its gun's range with a
				# clear shot (it could fire); firing; heading for a beacon (a claim) -- sampled every census (0.5 s)
				var ai: Node = m.get("_input_source")
				if ai != null and ai.has_method("_fire_range"):
					var tgt = ai.get("_target")
					if tgt != null and is_instance_valid(tgt) and not tgt.get("is_dead"):
						_st[m]["target_s"] += 0.5
						if ai.get("_has_clear_shot") and m.global_position.distance_to(tgt.global_position) <= float(ai.call("_fire_range", m)):
							_st[m]["ready_s"] += 0.5
					if ai.get("_firing"):
						_st[m]["fire_s"] += 0.5
					var cb = ai.get("_claimed_beacon")
					if cb != null and is_instance_valid(cb):
						_st[m]["claim_s"] += 0.5
				# T651: an enemy within CLOSE_M -- stomp's reach (0.75 x Mech.STOMP_R) and about a flamer's: tells
				# "never got close" (a balance question, the user) from "close and didn't use it" (an AI one)
				for e in arena.get("_team_mechs")[1 - team]:
					if is_instance_valid(e) and not e.is_dead and (e as Node3D).global_position.distance_to(m.global_position) <= CLOSE_M:
						_st[m]["close_s"] += 0.5
						break
				# T339: a lock is possible when the bot's target is in sight and inside lock range
				if m.has_lock_weapon():
					var src: Node = m.get("_input_source")
					var tg = src.get("_target") if src != null else null
					if tg != null and is_instance_valid(tg) and src.get("_has_clear_shot") \
							and m.global_position.distance_to(tg.global_position) <= m.lock_weapon_range():
						var lk: Array = _lock.get(m, [0, 0])
						lk[0] += 1
						var lt = m.get("locked_target")
						if lt != null and is_instance_valid(lt):
							lk[1] += 1
						_lock[m] = lk
			if m.is_dead and _born.has(m) and not _gone.has(m):
				_gone[m] = t
