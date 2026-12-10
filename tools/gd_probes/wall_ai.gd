extends Node
# T663 probe (Eiger WALL, bots; user 2026-12-09: the wall "Lets slow heavies hold beacons on open maps (Giza,
# Glacier) against snipers"): a Hard bot Eiger B held on a deck 3 m from a beacon. With nothing to shoot (every
# enemy below the deck, no line to any) it never raises its wall. Enemy T steps onto the deck 35 m off (a ranged
# trade, in its guns' reach): B turns on it and raises the wall between them. The hurt rule (AIInputSource.
# wall_wanted): T at 15 m (no ranged trade) -- healthy, no wall; under half health and hit just now, a wall.

const DECK_Y := 400.0

func _fail(msg: String) -> void:
	push_error("[probe] wall_ai FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: stop sounds before quitting
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	get_tree().paused = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _inert(m: Node) -> void:
	var src: Node = InputSource.new()
	add_child(src)
	m.call("set_input_source", src)

## `s` seconds of physics with B held at `spot` (it turns and aims on its own); true once B has a wall.
func _hold(b: Node3D, spot: Vector3, s: float) -> bool:
	for k in int(s * Engine.physics_ticks_per_second):
		b.global_position = spot
		b.set("velocity", Vector3.ZERO)
		await get_tree().physics_frame
		if is_instance_valid(_wall_of(b)):
			return true
	return false

## T674: a mech's newest standing wall (walls is a list since WALL has 2 charges), null for none.
static func _wall_of(m: Node3D) -> Node3D:
	var ws: Array = (m.get("walls") as Array).filter(func(x): return is_instance_valid(x) and not x.is_queued_for_deletion())
	return ws.back() if not ws.is_empty() else null

func _ready() -> void:
	Game.fixed_bots = "Eiger"
	Game.settings["bot_difficulty"] = 3
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "beacons"
	Game.mp_active_match["roster"] = []
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(600, DECK_Y - 1.0, 0)
	var t1: Array = arena.get("_team_mechs")[1]
	var t0: Array = arena.get("_team_mechs")[0]
	var b: Node3D = t1[0]
	var t: Node3D = t0[1]
	var ai: Node = b.get("_input_source")
	if not ai.has_method("wall_wanted"):
		_fail("no wall rule on the bots' AI")
		return
	for m in [t0[0], t, t1[1]]:
		_inert(m)
	t.set("max_health", 1.0e5)
	t.set("health", 1.0e5)
	t1[1].global_position = Vector3(900, DECK_Y + 0.5, 150)  # B's teammate, out of the way
	var spot := Vector3(0, DECK_Y + 0.5, 0)
	var beacon: Node3D = get_tree().get_nodes_in_group("beacons")[0]
	beacon.global_position = Vector3(3, DECK_Y, 0)
	# nothing to shoot: every enemy is down on the map, under the deck
	if await _hold(b, spot, 3.0):
		_fail("B raised its wall with nothing to shoot")
		return
	# a ranged trade: T 35 m off on the deck
	t.global_position = spot + Vector3(-25, 0, 25)
	t.set("velocity", Vector3.ZERO)
	if not await _hold(b, spot, 6.0):
		_fail("B never raised its wall at T 35 m off, 3 m from a beacon (target %s, clear shot %s)" % [ai.get("_target"), ai.get("_has_clear_shot")])
		return
	var wl: Node3D = _wall_of(b)
	var to_t := t.global_position - spot
	to_t.y = 0.0
	var to_w := wl.global_position - spot
	to_w.y = 0.0
	var ang := to_t.angle_to(to_w)
	if ang > 0.35:
		_fail("B's wall went up %.0f deg off T's direction" % rad_to_deg(ang))
		return
	# the hurt rule, asked directly: T at 15 m, aim on it, a clear line
	b.call("_drop_walls")
	t.global_position = spot + to_t.normalized() * 15.0
	await get_tree().physics_frame
	ai.set("_target", t)
	ai.set("_has_clear_shot", true)
	var fr: float = ai.call("_fire_range", b)
	ai.set("_hurt_frame", -100000)
	var healthy: bool = ai.call("wall_wanted", b, true, 15.0, 0.9, fr)
	var hurt_quiet: bool = ai.call("wall_wanted", b, true, 15.0, 0.3, fr)
	ai.set("_hurt_frame", Engine.get_physics_frames())
	var hurt_hit: bool = ai.call("wall_wanted", b, true, 15.0, 0.3, fr)
	if healthy or hurt_quiet or not hurt_hit:
		_fail("at 15 m: healthy %s, hurt but not hit lately %s, hurt and hit %s (want false, false, true)" % [healthy, hurt_quiet, hurt_hit])
		return
	print("[probe] wall_ai done (wall %.0f deg off T's line; hurt rule ok)" % rad_to_deg(ang))
	_quit(0)
