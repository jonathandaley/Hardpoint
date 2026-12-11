extends Node
# T695 probe (HUMAN_FOUND 2026-12-10: "New pilot skill, increases healing of healing abilities (repair rate passive
# unchanged)"): skill heal_power at level 12 (+36%) -- JUMP+HEAL's heal and a second of FIELD REPAIR heal 1.36x; the
# passive Repair Rate heals the same with or without it; the skill sits under Repair Rate; elite medic Halcyon has it.

const BotNames := preload("res://scripts/BotNames.gd")

func _fail(msg: String) -> void:
	push_error("[probe] heal_power FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var bad: Array = []
	var me: Node = arena.get("player_mech")
	me.set("invincible", false)
	me.set("max_health", 1000.0)
	var k: float = 1.0 + 12.0 * float(Game.SKILL_TREE["heal_power"]["per_level"])
	var gains := {}
	for lv in [0, 12]:
		me.set("pilot_skills", {"heal_power": lv, "repair_rate": 12})
		me.set("health", 100.0)
		me.call("_activate_ability", load("res://resources/abilities/JumpHeal.tres"))
		var jump: float = float(me.get("health")) - 100.0
		me.set("health", 100.0)
		me.call("_field_repair_tick", 1.0)
		var field: float = float(me.get("health")) - 100.0
		# the passive: 3 s out of fire, then repair_rate HP/s
		me.set("health", 100.0)
		me.set("_no_damage_timer", 3.0)
		var h0: float = me.get("health")
		for i in 30:
			await get_tree().physics_frame
		gains[lv] = [jump, field, float(me.get("health")) - h0]
	var want: Array = [Mech.JUMP_HEAL * k, Mech.FIELD_HPS * k]
	for i in 2:
		if absf(gains[12][i] - want[i]) > 0.01 or absf(gains[0][i] - want[i] / k) > 0.01:
			bad.append("%s healed %.2f at level 0, %.2f at 12 (want %.2f, %.2f)" % [["jump heal", "field repair"][i], gains[0][i], gains[12][i], want[i] / k, want[i]])
	if gains[0][2] <= 0.0 or absf(gains[12][2] - gains[0][2]) > 0.05 * gains[0][2]:
		bad.append("passive repair %.2f without heal power, %.2f with (want the same)" % [gains[0][2], gains[12][2]])
	if Game.SKILL_TREE["heal_power"]["parents"] != ["repair_rate"]:
		bad.append("heal_power's parents %s (want Repair Rate)" % [Game.SKILL_TREE["heal_power"]["parents"]])
	if int(BotNames.ELITE["Halcyon"].get("heal_power", 0)) < 12:
		bad.append("Halcyon (the medic) has no heal_power")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] heal_power done (x%.2f: jump %.1f, field %.1f/s; passive %.2f / %.2f)" % [k, gains[12][0], gains[12][1], gains[0][2], gains[12][2]])
	get_tree().quit(0)
