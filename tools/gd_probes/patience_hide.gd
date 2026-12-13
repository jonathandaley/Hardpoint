extends Node
# T725 probe (HUMAN_FOUND: "Bots with patience don't get out of the line of fire correctly, instead just jinking."):
# the T635 hide rule (cover when every gun is spent and the bot is being shot) counts a Patience short of its firing
# charge as spent -- so a Patience bot under fire hides while it charges -- and as back only at that charge; a hide
# may last as long as the charge still needs; a Patience + rifle bot still has a gun (no hiding: it fights).

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const AI := preload("res://scripts/AIInputSource.gd")

func _fail(msg: String) -> void:
	push_error("[probe] patience_hide: " + msg)

func _slot(scene: String, size: int, x: float) -> Resource:
	var s := SlotDef.new()
	s.slot_size = size
	s.position = Vector3(x, 1.8, 0)
	s.weapon_scene = load(scene)
	return s

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = ["res://resources/mechs/Taurus.tres"]
	Game.loadout["team_size"] = 1
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 30:
		await get_tree().physics_frame
	var m: Node = arena.get("player_mech")
	m.invincible = true
	var ai: Node = AI.new()  # never in the tree: only its decisions are asked
	m.call("configure_weapons", [_slot("res://scenes/weapons/PatienceHeavy.tscn", 1, 0.6)])
	await get_tree().physics_frame
	var p: Node = m.call("get_weapons")[0]
	p.set("_charge_time", 0.3 * float(p.get("max_charge_time")))
	if not ai.call("_guns_spent", m):
		_fail("a Patience at 30% charge isn't 'spent' -- a bot under fire won't take cover while it charges")
	if ai.call("_guns_back", m):
		_fail("a Patience at 30% charge counts as back -- the bot would step out before it can shoot")
	var lim: float = ai.call("_hide_limit", m)
	if lim < 0.6 * float(p.get("max_charge_time")):
		_fail("a hide may last only %.1f s, the charge needs %.1f" % [lim, 0.6 * float(p.get("max_charge_time"))])
	p.set("_charge_time", float(p.get("max_charge_time")))
	if ai.call("_guns_spent", m) or not ai.call("_guns_back", m):
		_fail("a fully charged Patience: spent=%s back=%s (want false, true)" % [ai.call("_guns_spent", m), ai.call("_guns_back", m)])
	m.call("configure_weapons", [_slot("res://scenes/weapons/PatienceHeavy.tscn", 1, 0.6), _slot("res://scenes/weapons/RifleLight.tscn", 0, -0.6)])
	await get_tree().physics_frame
	for w in m.call("get_weapons"):
		if w.has_method("get_charge_progress"):
			w.set("_charge_time", 0.0)
	if ai.call("_guns_spent", m):
		_fail("Patience + a loaded rifle counts as spent (it should fight with the rifle)")
	ai.free()
	print("[probe] patience_hide done (hide limit %.1f s at 30%%)" % lim)
	get_tree().quit(0)
