extends Node
# T689 probe (user 2026-12-10: "Eiger doesn't show the recharge timer for the second charge" / "I thought it worked
# for swift but it doesn't"): with one of two charges spent, the HUD's ability line shows the count AND the spent
# charge's recharge ("READY 1/2  +1 IN 19.9s"), for WALL (Eiger) and DASH (Swift); full again, just the count.

const Wall := preload("res://resources/abilities/Wall.tres")
const Dash := preload("res://resources/abilities/Dash.tres")

func _quit(code: int) -> void:  # B124: stop sounds before quitting
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	get_tree().paused = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _label(hud: Node) -> String:
	for i in 3:
		await get_tree().process_frame
	return String((hud.get("ability_label") as Label).text)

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
	var hud: Node = arena.get("hud")
	var me: Node = arena.get("player_mech")
	var bad: Array = []
	var seen: Array = []
	for ab in [Wall, Dash]:
		me.call("configure_abilities", [ab])
		var full: String = await _label(hud)
		var ch: Array = (me.get("_ability_charges") as Dictionary)[ab.effect_key]
		ch[0] = int(ch[2]) - 1  # one spent, recharging
		ch[1] = 12.3
		var one: String = await _label(hud)
		seen.append(one)
		if not ("READY 1/2" in one and "+1 IN" in one):
			bad.append("%s with a charge spent reads \"%s\" (want READY 1/2 and the +1 IN time)" % [ab.ability_name, one])
		if "+1 IN" in full:
			bad.append("%s full reads \"%s\" (no recharge to show)" % [ab.ability_name, full])
	if not bad.is_empty():
		push_error("[probe] hud_charges FAIL: " + "; ".join(bad))
		_quit(1)
		return
	print("[probe] hud_charges done (%s)" % " | ".join(seen))
	_quit(0)
