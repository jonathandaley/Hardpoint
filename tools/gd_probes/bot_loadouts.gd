extends Node
# T365 probe (user 2026-11-09: "Regular difficulties have random mechs, with weapons weighted to make
# sense with the mech"): regular bot squads mix mechs (not one mech repeated), and over many draws a
# mech's favorite families come up most -- Slip / Seeker snipe, Cesh brawls (never a sniper),
# Hippogriff fires missiles -- while every family that fits still turns up sometimes.

const Lobby := preload("res://scripts/Lobby.gd")

func _fail(msg: String) -> void:
	push_error("[probe] bot_loadouts FAIL: " + msg)
	get_tree().quit(1)

func _family(path: String) -> String:
	for w in Lobby.WEAPON_CATALOG:
		if w["path"] == path:
			return String(w["name"]).get_slice(" ", 0)
	return "?"

func _ready() -> void:
	Game.fixed_bots = ""  # T376: this probe tests the random draw itself
	var bad: Array = []
	Game.settings["bot_difficulty"] = 3
	var mixed := 0
	for i in 20:
		var squad: Array = Lobby._default_bot_squad(i)
		var mechs := {}
		for e in squad:
			mechs[e["mech"]] = true
		if mechs.size() > 1:
			mixed += 1
	if mixed < 15:
		bad.append("only %d of 20 squads mix mechs (want random mechs per slot)" % mixed)
	var rng := RandomNumberGenerator.new()
	rng.seed = 365
	for name in ["Slip", "Seeker", "Cesh", "Hippogriff"]:
		var md: Resource = load("res://resources/mechs/%s.tres" % name)
		var count := {}
		for i in 400:
			var fam := _family(Lobby.bot_weapon_paths(md, rng)[0])
			count[fam] = int(count.get(fam, 0)) + 1
		var top: String = count.keys().reduce(func(a, b): return a if count[a] >= count[b] else b)
		var want: String = {"Slip": "SNIPER", "Seeker": "SNIPER", "Cesh": "SHOTGUN", "Hippogriff": "MISSILE"}[name]
		if top != want:
			bad.append("%s's most common family is %s, want %s (%s)" % [name, top, want, count])
		if name == "Cesh" and count.has("SNIPER"):
			bad.append("Cesh drew a sniper (weight 0)")
		if count.size() < 4:
			bad.append("%s only ever gets %s (want variety)" % [name, count.keys()])
	# T833 (user 2026-12-30: "Everest should never have orbital strikes"): not in a random squad, not in an Elite's hangar
	var everest: Resource = load("res://resources/mechs/Everest.tres")
	var strikes := 0
	for i in 400:
		strikes += int(_family(Lobby.bot_weapon_paths(everest, rng)[0]) == "ORBITAL")
	if strikes > 0:
		bad.append("Everest drew ORBITAL %d of 400 times" % strikes)
	# T836 (user 2026-12-30: "at least in Rush no one should ever pick heavy as their first"): named and random pilots
	Game.loadout["team_size"] = 5
	var scouts: Array = Lobby.ROSTER.duplicate()  # the fastest three, by the mechs' own speeds
	scouts.sort_custom(func(a, b): return load(a).walk_speed > load(b).walk_speed)
	scouts.resize(3)
	for mode in ["rush", "beacons"]:  # beacons: T836(a)
		Game.loadout["mode"] = mode
		var heavy_first := {}
		var slow_teams := {}  # T838 ("at least two players should open with a mech in the fastest three"): difficulty -> teams short
		for d in [1, 2, 3, 4]:
			Game.settings["bot_difficulty"] = d
			for i in 12:
				Game.mp_active_match["roster"] = []
				Game.setup_sp_match()
				var fast := [0, 0]
				var bots := [0, 0]
				for e in Game.mp_active_match["roster"]:
					if int(e["peer_id"]) == 0:
						bots[e["team"]] += 1
						fast[e["team"]] += int(e["squad"][0]["mech"] in scouts)
						if (e["squad"] as Array).size() != 5:
							bad.append("a bot's hangar has %d mechs" % e["squad"].size())
					if int(e["peer_id"]) == 0 and float(load(e["squad"][0]["mech"]).max_health) >= 850.0:
						heavy_first[d] = int(heavy_first.get(d, 0)) + 1
				for t in 2:
					if d >= 3 and fast[t] < mini(2, bots[t]):  # Hard and Elite: the set hangars
						slow_teams[d] = int(slow_teams.get(d, 0)) + 1
		if not slow_teams.is_empty():
			bad.append("%s teams with fewer than two openers in %s (by difficulty, of 24): %s" % [mode, scouts.map(func(p): return p.get_file()), slow_teams])
		if not heavy_first.is_empty():
			bad.append("bots opened %s in a heavy (by difficulty): %s" % [mode, heavy_first])
	Game.loadout["mode"] = "beacons"
	var kits: Dictionary = load("res://scripts/BotNames.gd").ELITE_KIT
	for pilot in kits:
		for key in ["squad", "squad_dm", "squad_rush"]:
			if ["Everest", "ORBITAL"] in kits[pilot][key]:
				bad.append("%s %s: Everest with ORBITAL" % [pilot, key])
	for key in ["squad_dm", "squad_rush"]:  # "so it should be a Vesuvius instead"
		if not ["Vesuvius", "ORBITAL"] in kits["Deadlock"][key]:
			bad.append("Deadlock %s: no Vesuvius with ORBITAL" % key)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] bot_loadouts done (%d / 20 squads mixed)" % mixed)
	get_tree().quit(0)
