extends Node
# T350 probe (HUMAN_FOUND 2026-11-08: "Elites definitely should have preset hangars ... modified AI
# with personality ... a hangar that makes sense with their abilities and playstyles"): every Elite
# kit names real mechs and only weapons that fit their slots; an Elite match's named bots fly their
# own kit and carry their personality into the AI (role, fighting distance); below Elite nothing
# changes. T377: each Elite has a beacons hangar ("squad") and a death match one ("squad_dm"); a
# match flies the one for its mode. T434: and a BEACON RUSH one ("squad_rush").

const Lobby := preload("res://scripts/Lobby.gd")
const BotNames := preload("res://scripts/BotNames.gd")

func _fail(msg: String) -> void:
	push_error("[probe] elite_kits FAIL: " + msg)
	get_tree().quit(1)

## How many of `squad`'s mechs aren't in `kit`.
func _strangers(squad: Array, kit: Array) -> int:
	var left: Array = kit.map(func(k): return "res://resources/mechs/%s.tres" % k[0])
	var n := 0
	for s in squad:
		if s["mech"] in left:
			left.erase(s["mech"])
		else:
			n += 1
	return n

func _ready() -> void:
	var bad: Array = []
	for name in BotNames.ELITE.keys():
		if not BotNames.ELITE_KIT.has(name):
			bad.append("%s has no kit" % name)
			continue
		var kit: Dictionary = BotNames.ELITE_KIT[name]
		for key in ["squad", "squad_dm", "squad_rush"]:
			if not kit.has(key):
				bad.append("%s has no %s" % [name, key])
				continue
			var squad: Array = Lobby.kit_squad(kit[key])
			if squad.size() != 5:
				bad.append("%s %s: %d mechs" % [name, key, squad.size()])
			for i in squad.size():
				var fam: String = kit[key][i][1]
				for p in squad[i]["weapons"]:
					if not String(p).get_file().to_upper().begins_with(fam.replace("MG", "MACHINEGUN").replace("MISSILE", "MISSILELAUNCHER").replace("ROCKET", "ROCKETLAUNCHER").replace("LASER", "LASERCANNON").replace("ARC", "ARCWEAPON").replace("AERIAL", "AERIALSTRIKE").replace("INFERNO", "FLAMER")):  # T479: INFERNO = FlamerLight/Heavy.tscn
						bad.append("%s %s: %s slot got %s for %s" % [name, key, kit[key][i][0], String(p).get_file(), fam])
		# T833 (user 2026-12-30: "none of the first five mechs in the roster have any business in Deathmatch")
		for e in kit.get("squad_dm", []):
			if e[0] in ["Slip", "Seeker", "Swift", "Cesh", "Hornet"]:
				bad.append("%s flies a %s in a death match" % [name, e[0]])
		for key in ["squad", "squad_rush"]:  # T838 (user 2026-12-30: "Every pilot should have at least one of those, in beacon modes.")
			if not (kit[key] as Array).any(func(k): return k[0] in ["Slip", "Seeker", "Swift"]):
				bad.append("%s %s: none of the fastest three" % [name, key])
		if kit.get("squad_dm") == kit["squad"]:
			bad.append("%s: the death match hangar is the beacons one" % name)
		if kit.get("squad_rush") == kit["squad"] or kit.get("squad_rush") == kit.get("squad_dm"):
			bad.append("%s: the rush hangar repeats another mode's" % name)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	# an Elite match
	Game.settings["bot_difficulty"] = 4
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "deathmatch"
	Game.mp_active_match["roster"] = []
	Game.setup_sp_match()
	var named := 0
	for e in Game.mp_active_match["roster"]:
		if int(e["peer_id"]) != 0:
			continue
		var kit: Dictionary = BotNames.ELITE_KIT.get(e["name"], {})
		if kit.is_empty():
			bad.append("Elite bot %s has no kit" % e["name"])
			continue
		named += 1
		if (e["squad"] as Array).map(func(s): return s["mech"]) != (kit.get("squad_dm", []) as Array).map(func(k): return "res://resources/mechs/%s.tres" % k[0]):
			bad.append("%s flies %s, not its kit" % [e["name"], (e["squad"] as Array).map(func(s): return String(s["mech"]).get_file())])
		if e.get("personality", {}) != kit["personality"]:
			bad.append("%s carries no personality" % e["name"])
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var roster: Array = Game.mp_active_match["roster"]
	for t in 2:
		for m in arena.get("_team_mechs")[t]:
			var ri: int = int(m.get("roster_idx"))
			if ri < 0 or int(roster[ri]["peer_id"]) != 0:
				continue
			var src: Node = m.get("_input_source")
			var want: Dictionary = roster[ri].get("personality", {})
			if src == null or src.get("personality") != want:
				bad.append("%s's AI has personality %s, want %s" % [roster[ri]["name"], src.get("personality") if src else null, want])
			elif src.get("role") != want.get("role"):
				bad.append("%s's AI plays %s, want %s" % [roster[ri]["name"], src.get("role"), want.get("role")])
	# T377: a beacons match flies the beacons hangar
	Game.loadout["mode"] = "beacons"
	Game.mp_active_match["roster"] = []
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		var kit: Dictionary = BotNames.ELITE_KIT.get(e["name"], {})
		if int(e["peer_id"]) == 0 and not kit.is_empty() and (e["squad"] as Array).map(func(s): return s["mech"]) != (kit["squad"] as Array).map(func(k): return "res://resources/mechs/%s.tres" % k[0]):
			bad.append("%s flies %s in a beacons match, not its beacons kit" % [e["name"], (e["squad"] as Array).map(func(s): return String(s["mech"]).get_file())])
	# T434: a rush match flies the rush hangar
	Game.loadout["mode"] = "rush"
	Game.mp_active_match["roster"] = []
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		var kit: Dictionary = BotNames.ELITE_KIT.get(e["name"], {})
		if int(e["peer_id"]) == 0 and not kit.is_empty() and (e["squad"] as Array).map(func(s): return s["mech"]) != (kit["squad_rush"] as Array).map(func(k): return "res://resources/mechs/%s.tres" % k[0]):
			bad.append("%s flies %s in a rush match, not its rush kit" % [e["name"], (e["squad"] as Array).map(func(s): return String(s["mech"]).get_file())])
	Game.loadout["mode"] = "beacons"
	# T834 (user 2026-12-30: "Hard should stay at the old Elite, so those should have set hangars+names as well"): the same
	# pilots with their own builds; below Hard none
	Game.fixed_bots = ""  # the real draw
	for d in [3, 2]:
		Game.settings["bot_difficulty"] = d
		Game.mp_active_match["roster"] = []
		Game.setup_sp_match()
		for e in Game.mp_active_match["roster"]:
			if int(e["peer_id"]) != 0:
				continue
			var kit: Dictionary = BotNames.ELITE_KIT.get(e["name"], {})
			if d == 2:
				if not kit.is_empty() or e.has("personality"):
					bad.append("a Skilled bot (%s) is one of the named pilots" % e["name"])
			elif kit.is_empty():
				bad.append("a Hard bot is called %s, not one of the 12 pilots" % e["name"])
			elif e.get("personality", {}) != kit["personality"] or e.get("skills", {}) != BotNames.ELITE[e["name"]] \
					or _strangers(e["squad"], kit["squad"]) > 0:  # T838: only the order may change
				bad.append("Hard's %s doesn't fly its own hangar, build and style" % e["name"])
	if named == 0:
		bad.append("no named Elite bots in an Elite match")
	# T520(a) (user: "Beacon hangars should focus more on fast mechs than holders."): every named Elite's
	# beacons squad has at least 3 fast mechs (walk >= 2.0 m/s)
	for n in BotNames.ELITE_KIT:
		var fast := 0
		for sq in BotNames.ELITE_KIT[n]["squad"]:
			var md: Resource = load("res://resources/mechs/%s.tres" % sq[0])
			if md != null and float(md.walk_speed) >= 2.0:
				fast += 1
		if fast < 3:
			bad.append("%s's beacons squad has %d fast mechs (want >= 3)" % [n, fast])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] elite_kits done (%d named Elites checked)" % named)
	get_tree().quit(0)
