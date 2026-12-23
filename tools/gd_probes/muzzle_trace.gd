extends Node
# T801 probe (user 2026-12-22: "Laser can shoot through its own Eiger shield, not sure if others are affected." + "I
# think weapons want to consistently trace their fire from the weapon location, not along the camera."). Shooter S
# 30 m from target T on a deck. Controls: the laser, Patience and a rifle round each hurt T. Then a slab stands 8 m
# ahead of S's gun with its top halfway between the gun's line to T and the camera's (the camera, ~6 m back and up,
# sees over it; the gun is behind it): none of them gets through -- the slab takes the shot.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const DECK_Y := 400.0
const GUNS := {"laser": "res://scenes/weapons/LaserCannonHeavy.tscn", "patience": "res://scenes/weapons/PatienceHeavy.tscn",
	"rifle": "res://scenes/weapons/RifleHeavy.tscn"}

class Idle extends InputSource:
	pass

func _fail(msg: String) -> void:
	push_error("[probe] muzzle_trace FAIL: " + msg)
	get_tree().quit(1)

func _plain(m: Node) -> void:
	var es: Node = m.get("_energy_shield")
	if es != null:
		es.set("_active", false)
	var ps: Node = m.get("_shield")
	if is_instance_valid(ps) and ps.visible:
		ps.call("_break")
	m.set("invincible", false)
	m.set("max_health", 1.0e5)
	m.set("health", 1.0e5)

func _arm(m: Node, path: String) -> Node:
	var slot := SlotDef.new()
	slot.slot_size = 1
	slot.position = Vector3(0, 2.0, 0)
	slot.weapon_scene = load(path)
	m.call("configure_weapons", [slot])
	return (m.call("get_weapons") as Array)[0]

## One shot from s at t's middle (its camera aimed there, as a player's crosshair): the damage it did.
func _shot(s: Node3D, t: Node3D, path: String) -> float:
	var w: Node = _arm(s, path)
	for k in 2:
		await get_tree().physics_frame
	var hp0: float = t.get("health")
	(s.get("camera") as Camera3D).look_at(t.call("center_mass"))
	w.call("_do_fire")
	for k in int(1.5 * Engine.physics_ticks_per_second):  # a rifle round's flight
		await get_tree().physics_frame
	return hp0 - float(t.get("health"))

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
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var s: Node3D = arena.get("_team_mechs")[0][0]
	var t: Node3D = arena.get("_team_mechs")[1][0]
	var far := 0
	for side in 2:
		for m in arena.get("_team_mechs")[side]:
			var idle := Idle.new()
			add_child(idle)
			m.call("set_input_source", idle)
			if m != s and m != t:
				m.global_position = Vector3(150.0 + 30.0 * far, DECK_Y + 0.5, 150.0)
				far += 1
	_plain(s)
	_plain(t)
	s.global_position = Vector3(0, DECK_Y + 0.5, 0)
	for k in 3:
		await get_tree().physics_frame
	var fwd: Vector3 = -(s.call("get_aim_basis") as Basis).z
	fwd.y = 0.0
	fwd = fwd.normalized()
	t.global_position = s.global_position + fwd * 30.0
	for m in [s, t]:
		m.set("velocity", Vector3.ZERO)
	for k in 3:
		await get_tree().physics_frame
	var bad: Array = []
	for g in GUNS:
		var d: float = await _shot(s, t, GUNS[g])
		if d <= 0.0:
			bad.append("control: %s did no damage in the open" % g)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	# the slab: 8 m ahead of the gun, its top halfway between the gun's line and the camera's at that distance
	var gun: Node3D = _arm(s, GUNS["laser"])
	await get_tree().physics_frame
	var cam := s.get("camera") as Camera3D
	cam.look_at(t.call("center_mass"))
	var tc: Vector3 = t.call("center_mass")
	var at := func(from: Vector3, ahead: float) -> float:  # the line from -> tc's height `ahead` m along fwd from the gun
		var k: float = ((gun.global_position + fwd * ahead) - from).dot(fwd) / maxf((tc - from).dot(fwd), 0.01)
		return lerpf(from.y, tc.y, k)
	var yg: float = at.call(gun.global_position, 8.0)
	var yc: float = at.call(cam.global_position, 8.0)
	if yc - yg < 0.4:
		_fail("setup: the camera's line is only %.2f m over the gun's 8 m out (no wall can part them)" % (yc - yg))
		return
	var top := 0.5 * (yg + yc)
	var slab := StaticBody3D.new()
	var scs := CollisionShape3D.new()
	var sbox := BoxShape3D.new()
	sbox.size = Vector3(8.0, top - DECK_Y, 0.5)
	scs.shape = sbox
	slab.add_child(scs)
	arena.add_child(slab)
	slab.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), Vector3(0, 0.5 * (top + DECK_Y), 0) + (gun.global_position + fwd * 8.0) * Vector3(1, 0, 1))
	for k in 2:
		await get_tree().physics_frame
	var through: Array = []
	for g in GUNS:
		var d: float = await _shot(s, t, GUNS[g])
		if d > 0.0:
			through.append("%s (%.0f)" % [g, d])
	if not through.is_empty():
		_fail("through a slab the gun is behind (the camera sees over it, %.2f m clear): %s" % [yc - top, ", ".join(through)])
		return
	print("[probe] muzzle_trace done (gun line %.2f m, camera line %.2f m at the slab 8 m out; laser, Patience, rifle all stopped)" % [yg - DECK_Y, yc - DECK_Y])
	get_tree().quit(0)
