extends Node
# T678 probe (user 2026-12-10: "bots should pick their next mech on respawn by how they're doing on beacons, and
# whether those beacons are defended, far away from available spawn points, etc."): Arena.respawn_pick over a squad
# of Pegasus / Hornet / Slip / Denali -- an owned beacon with an enemy on it -> Denali (toughest); behind on beacons
# -> Slip (fastest); the open beacons far from the spawn -> Slip; even and near -> the next in order; a death match
# -> the next in order whatever the beacons.

const M := "res://resources/mechs/%s.tres"

func _fail(msg: String) -> void:
	push_error("[probe] respawn_pick FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "beacons"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var squad: Array = ["Pegasus", "Hornet", "Slip", "Denali"].map(func(n): return {"mech": M % n})
	var free := [1, 2, 3]
	var team := 0
	var pts: Array = arena.call("spawn_points", team)
	var home: Vector3 = pts[0]
	var bs: Array = get_tree().get_nodes_in_group("beacons")
	var foe: Node3D = arena.get("_team_mechs")[1][0]
	var place := func(owners: Array, d: float) -> void:
		for i in bs.size():
			bs[i].set("owner_team", owners[i])
			(bs[i] as Node3D).global_position = home + Vector3(d + 2.0 * i, 0, 0)
		foe.global_position = home + Vector3(0, 0, 400)
	var bad: Array = []
	var cases := [["even and near", [0, 0, 1, 1, -1], 20.0, false, 1],
		["behind on beacons", [0, 1, 1, 1, -1], 20.0, false, 2],
		["open beacons far off", [0, 0, -1, -1, -1], 150.0, false, 2],
		["an owned beacon under attack", [0, 0, 0, 1, -1], 20.0, true, 3]]
	for c in cases:
		place.call(c[1], c[2])
		if c[3]:
			foe.global_position = (bs[0] as Node3D).global_position + Vector3(0, 0, 5)
		var got: int = arena.call("respawn_pick", team, squad, free)
		if got != c[4]:
			bad.append("%s: picked %s, want %s" % [c[0], squad[got]["mech"].get_file(), squad[c[4]]["mech"].get_file()])
	arena.set("deathmatch", true)
	place.call([0, 1, 1, 1, -1], 20.0)
	if int(arena.call("respawn_pick", team, squad, free)) != 1:
		bad.append("a death match didn't take the next in order")
	arena.set("deathmatch", false)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] respawn_pick done (%d cases + death match)" % cases.size())
	get_tree().quit(0)
