extends Node
# T619 probe (HUMAN_FOUND 2026-12-03: "Taurus bots do not use charge for mobility."): a lone Hard Taurus bot on
# open Badlands with nobody to fight, heading for a beacon, charges on the way (a straight run of path ahead) and
# gets further than walking could (0.9 m/s): it turns to face down its path (no target to aim at) and charges
# along straight runs of 25 m+, pulling up 8 m before each run ends.
# T769 (user 2026-12-15: "Taurus bots turn off charge sometimes, they should use it continually like a human would
# (no penalty anyway)."): it never pulls up -- a charge only ends on an impact -- and is charging most of the trip.

func _fail(msg: String) -> void:
	push_error("[probe] taurus_travel FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "beacons"
	Game.loadout["sp_bots"] = [1, 0]
	Game.loadout["map_def"] = load("res://resources/maps/Badlands.tres")
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		if int(e["peer_id"]) == 0:
			e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Taurus.tres", "weapons": ["res://scenes/weapons/ShotgunLight.tscn", "res://scenes/weapons/ShotgunLight.tscn"]})
			e["difficulty"] = 3
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var bot: Node3D = null
	for m in arena.get("_team_mechs")[0]:
		if m != arena.get("player_mech"):
			bot = m
	if bot == null or not (bot.get("_abilities") as Array).any(func(ab): return ab.effect_key == "charge"):
		_fail("no Taurus bot on our team")
		return
	var ai: Node = bot.get("_input_source")
	ai.set("difficulty", 3)
	var charged_ticks := 0
	var trips := 0
	var was := false
	var pullups := 0
	var start := bot.global_position
	for k in 60 * 40:
		await get_tree().physics_frame
		var on: bool = bot.call("charging")
		if was and not on and not bot.get("_lunge_hit"):
			pullups += 1
		if on and ai.get("_target") == null:
			charged_ticks += 1
			if not was:
				trips += 1
		was = on
	var moved := Vector2(bot.global_position.x - start.x, bot.global_position.z - start.z).length()
	if trips < 1 or charged_ticks < 60 or moved < 50.0:  # walking (0.9 m/s) covers 36 m in the 40 s
		_fail("the Taurus bot charged %d times (%.1f s) on its way with nobody to fight (want 1+, 1 s+); moved %.0f m" % [trips, charged_ticks / 60.0, moved])
		return
	if pullups > 0 or charged_ticks < 60 * 40 * 0.7:
		_fail("the Taurus bot pulled up %d times / charged %.0f%% of the 40 s (want 0 / 70%%+)" % [pullups, 100.0 * charged_ticks / (60 * 40)])
		return
	print("[probe] taurus_travel done (%d pull-ups, " % pullups + " %d charges, %.1f s charging, %.0f m from its drop)" % [trips, charged_ticks / 60.0, moved])
	get_tree().quit(0)
