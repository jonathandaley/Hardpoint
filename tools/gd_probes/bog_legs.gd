extends Node
# T741 probe (HUMAN_FOUND: "Bogged everest is so slow his legs don't turn."): Everest wading (Swamp's WADE,
# terrain_speed 0.55) still walks like a mech: strafing, its legs swing round to face where it's going and the
# stride keeps a visible hip swing; walking forward it plants its feet.

func _fail(msg: String) -> void:
	push_error("[probe] bog_legs: " + msg)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = ["res://resources/mechs/Everest.tres"]
	Game.loadout["team_size"] = 1
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 90:
		await get_tree().physics_frame
	var m: CharacterBody3D = arena.get("player_mech")
	m.invincible = true
	var legs: Node3D = m.get_node("Legs")
	var steps := [0]
	legs.connect("stepped", func(_s: int) -> void: steps[0] += 1)
	m.set("terrain_speed", 0.55)
	var y0 := legs.rotation.y
	var max_speed := 0.0
	var max_hip := 0.0
	Input.action_press("move_right")
	for i in 240:
		await get_tree().physics_frame
		m.set("terrain_speed", 0.55)
		var v: Vector3 = m.velocity
		max_speed = maxf(max_speed, Vector2(v.x, v.z).length())
		max_hip = maxf(max_hip, absf(float(legs.get("left_hip").rotation.x) - float(legs.get("REST_HIP"))))
	Input.action_release("move_right")
	var turned := absf(angle_difference(y0, legs.rotation.y))
	print("[probe] bog_legs strafe: speed %.2f m/s, legs turned %.0f deg, hip swing %.2f rad" % [max_speed, rad_to_deg(turned), max_hip])
	if turned < deg_to_rad(60.0):
		_fail("strafing bogged, the legs turned only %.0f deg in 4 s (want them facing the way it walks)" % rad_to_deg(turned))
	if max_hip < 0.12:
		_fail("bogged hip swing %.2f rad (barely stepping)" % max_hip)
	steps[0] = 0
	Input.action_press("move_forward")
	for i in 360:
		await get_tree().physics_frame
		m.set("terrain_speed", 0.55)
	Input.action_release("move_forward")
	if steps[0] < 2:
		_fail("6 s walking bogged planted %d feet" % steps[0])
	m.set("terrain_speed", 1.0)
	print("[probe] bog_legs done (%d plants)" % steps[0])
	get_tree().quit(0)
