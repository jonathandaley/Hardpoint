extends Node
# T682 probe (user 2026-12-10: "Shields should also block rime's effects (not avalanche)."): a mech whose energy
# shield is up takes no frost from RIME's ticks; down, it frosts; AVALANCHE's landing slows the energy-shielded mech
# all the same. (A slab shield takes the spray as before: FrostBeam's ray meets the slab, not the mech -- the suite's
# bots are all Pegasus, so no slab here.)

func _fail(msg: String) -> void:
	push_error("[probe] rime_shields FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "deathmatch"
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
	var foe: Node3D = arena.get("_team_mechs")[1][0]
	var me: Node3D = arena.get("_team_mechs")[0][0]
	foe.set("invincible", false)
	# energy shield: up -> no frost; down -> frost
	var es: Node = load("res://scripts/EnergyShield.gd").new()
	foe.add_child(es)
	es.call("activate", 200.0, 0.0, 99.0)
	var keep = foe.get("_energy_shield")
	foe.set("_energy_shield", es)
	foe.call("frost", 1.0, 0.5)
	if float(foe.get("frost_lv")) > 0.0:
		bad.append("an energy shield up, RIME still frosted it (%.2f)" % float(foe.get("frost_lv")))
	es.set("shield_hp", 0.0)
	foe.call("frost", 1.0, 0.5)
	if float(foe.get("frost_lv")) < 1.0:
		bad.append("its energy shield down, RIME didn't frost it (%.2f)" % float(foe.get("frost_lv")))
	foe.set("frost_lv", 0.0)
	# avalanche ignores the shield: K lands beside it
	es.set("shield_hp", 200.0)
	me.global_position = foe.global_position + Vector3(4, 0, 0)
	foe.set("slow_s", 0.0)
	me.call("_stomp_land")
	if float(foe.get("slow_s")) <= 0.0 or float(foe.get("frost_lv")) < 0.99:
		bad.append("AVALANCHE's landing didn't slow and freeze the energy-shielded mech")
	foe.set("frost_lv", 0.0)
	foe.set("_energy_shield", keep)
	es.queue_free()
	foe.set("slow_s", 0.0)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] rime_shields done")
	get_tree().quit(0)
