extends Node
# A gun pressed into a wall fired through it, any thickness (audit 2026-12-24; T801 covered a gun standing clear of the
# wall): a heavy's guns sit outside its hit capsule, so touching a wall they are inside it, and a ray that starts inside
# a body never hits it. An Eiger walks up to its own WALL and fires every gun type at a target 10 m behind it, its
# crosshair over the wall (raised view) and straight ahead: none hurts it. Every mech with a gun past its capsule
# presses it into a 10 m block: its round stays out. The shots that must still land: over a wall lower than the gun,
# past a wall's end, along a wall the gun is inside at the side, at an enemy touching the shooter (its raised shield
# takes the shot, not the body behind it), from inside a teammate; a mortar lobs over the WALL it touches.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const DECK_Y := 400.0
const GUNS := ["RifleHeavy", "MachineGunHeavy", "ShotgunHeavy", "SniperHeavy", "MissileLauncherHeavy", "LaserCannonHeavy",
	"PatienceHeavy", "FrostBeamHeavy", "FlamerHeavy", "ArcWeaponHeavy", "RocketLauncherLight", "SwarmHeavy"]  # not the mortar: it lobs over the wall it stands behind
const HOMING := ["RocketLauncherLight", "SwarmHeavy"]  # they climb first: tried further out, longer in flight
const EIGER_GUN := Vector3(1.04, 1.4222, -0.696)

class Idle extends InputSource:
	pass

var arena: Node
var bad: Array = []

func _t(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _slab(size: Vector3, at: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var x := BoxShape3D.new()
	x.size = size
	c.shape = x
	b.add_child(c)
	arena.add_child(b)
	b.global_position = at
	return b

func _plain(m: Node) -> void:
	m.set("invincible", false)
	m.set("max_health", 1.0e5)
	m.set("health", 1.0e5)

func _spawn(mech: String, team: int, at: Vector3) -> Node3D:
	var m: Node3D = arena.call("_spawn_one_mech", load("res://resources/mechs/%s.tres" % mech), team, 9, 10, [], "X%s%d" % [mech, team], 0)
	_idle(m)
	_plain(m)
	arena.call("_refresh_team_bars", team)
	m.global_position = at
	m.global_rotation = Vector3.ZERO
	return m

func _idle(m: Node) -> void:
	var idle := Idle.new()
	add_child(idle)
	m.call("set_input_source", idle)

func _arm(m: Node, gun: String, at: Vector3) -> Node3D:
	var slot := SlotDef.new()
	slot.slot_size = 0 if gun.ends_with("Light") else 1
	slot.position = at
	slot.weapon_scene = load("res://scenes/weapons/%s.tscn" % gun)
	m.call("configure_weapons", [slot])
	return (m.call("get_weapons") as Array)[0]

func _push(m: CharacterBody3D, dir: Vector3, ticks := 150) -> void:  # walk it into the wall for real
	for k in ticks:
		m.velocity = Vector3(dir.x * 3.0, m.velocity.y, dir.z * 3.0)
		await _t(1)
	m.velocity = Vector3.ZERO

func _clear_shots() -> void:
	for c in get_tree().current_scene.get_children():
		if c is Projectile or c is HomingProjectile:
			c.free()

## One shot of `gun` from s with its crosshair on t's middle (or, `pitch` given, straight ahead at it): t's damage, and
## its shield's.
func _shot(s: Node3D, t: Node3D, gun: String, at: Vector3, aim := true, ticks := 60) -> Vector2:
	_clear_shots()
	var p0 := t.global_position
	var w := _arm(s, gun, at)
	await _t(2)
	var cam := s.get("camera") as Camera3D
	if aim:
		cam.look_at(t.call("center_mass"))
	else:
		cam.rotation = Vector3.ZERO
	if "_charge_time" in w:
		w.set("_charge_time", 12.0)
	s.set("locked_target", t)
	s.set("lob_range", Vector2(t.global_position.x - s.global_position.x, t.global_position.z - s.global_position.z).length())
	var h0: float = t.get("health")
	var sh: Node = t.get("_shield")
	var s0: float = sh.get("shield_hp")
	w.call("_do_fire")
	var left := ticks
	while left > 0:
		t.global_position = p0
		t.set("velocity", Vector3.ZERO)
		await _t(1)
		left -= 1
		if float(t.get("health")) < h0 or float(sh.get("shield_hp")) < s0:
			left = mini(left, 10)  # it landed: only the rest of the volley to wait for (the suite's 20000 frames ran out)
	t.set("burn_s", 0.0)
	cam.rotation = Vector3.ZERO
	return Vector2(h0 - float(t.get("health")), s0 - float(sh.get("shield_hp")))

func _want(what: String, got: float, hit: bool) -> void:
	if (got > 0.0) != hit:
		bad.append("%s: %.1f damage (want %s)" % [what, got, "a hit" if hit else "none"])

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	arena = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	get_tree().current_scene = arena
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	await _t(10)
	_slab(Vector3(400, 2, 400), Vector3(0, DECK_Y - 1.0, 0))
	for side in 2:
		for m in arena.get("_team_mechs")[side]:
			_idle(m)
			m.global_position = Vector3(150, DECK_Y + 0.5, 150.0 + 10.0 * side)
	var t := _spawn("Pegasus", 1, Vector3(100, DECK_Y + 0.05, 100))
	var e := _spawn("Eiger", 0, Vector3(0, DECK_Y + 0.05, 0))
	await _t(10)
	# --- its own WALL, walked up to
	e.call("_raise_wall", 600.0)
	await _t(2)
	var wl: Node3D = (e.get("walls") as Array)[0]
	await _push(e, Vector3.FORWARD)
	if e.global_position.z - wl.global_position.z > 1.1:
		bad.append("setup: the Eiger stopped %.2f m from its wall" % (e.global_position.z - wl.global_position.z))
	for gun in GUNS:
		var homing: bool = gun in HOMING
		t.global_position = Vector3(1.3, DECK_Y + 0.05, wl.global_position.z - (40.0 if homing else 10.0))
		_want("%s through the WALL it touches, crosshair on the target" % gun, (await _shot(e, t, gun, EIGER_GUN, true, 400 if homing else 60)).x, false)
		if not gun in ["ArcWeaponHeavy", "RocketLauncherLight", "SwarmHeavy"]:  # those don't use the crosshair
			_want("%s through the WALL it touches, crosshair on the wall" % gun, (await _shot(e, t, gun, EIGER_GUN, false)).x, false)
	# the same from the first-person eye (T802), which sits at the guns' own height
	e.set("owner_peer_id", 77)
	e.set("shoulder", Mech.FIRST)
	await _t(90)
	t.global_position = Vector3(1.3, DECK_Y + 0.05, wl.global_position.z - 10.0)
	for gun in ["RifleHeavy", "LaserCannonHeavy", "PatienceHeavy", "FrostBeamHeavy", "ShotgunHeavy"]:
		_want("%s through the WALL it touches, first person" % gun, (await _shot(e, t, gun, EIGER_GUN)).x, false)
	e.global_position = Vector3(60, DECK_Y + 0.05, 0)
	t.global_position = Vector3(60, DECK_Y + 0.05, -10.0)
	for gun in ["RifleHeavy", "LaserCannonHeavy", "PatienceHeavy", "FrostBeamHeavy", "ShotgunHeavy"]:
		_want("%s in the open, first person" % gun, (await _shot(e, t, gun, EIGER_GUN)).x, true)
	e.set("shoulder", 0.0)
	await _t(90)
	e.set("owner_peer_id", 0)
	e.global_position = wl.global_position * Vector3(1, 0, 1) + Vector3(0, DECK_Y + 0.05, 0.9)
	t.global_position = Vector3(0, DECK_Y + 0.05, e.global_position.z - 30.0)
	_want("MortarHeavy lobbed over the WALL it touches", (await _shot(e, t, "MortarHeavy", EIGER_GUN, true, 200)).x, true)
	e.call("_drop_walls")
	# --- shots that must still land
	var cases := {"over a low wall": [Vector3(20, 1.3, 1.0), Vector3(0, 0.65, -1.15), Vector3.FORWARD],
		"past a wall's end": [Vector3(4, 6, 1.0), Vector3(-1.1, 3, -1.15), Vector3.FORWARD],
		"along a wall at its side": [Vector3(1.0, 6, 60), Vector3(1.15, 3, -20.0), Vector3.RIGHT]}
	for c in cases:
		e.global_position = Vector3(0, DECK_Y + 0.05, 0)
		var b := _slab(cases[c][0], Vector3(0, DECK_Y, 0) + cases[c][1])
		await _t(2)
		await _push(e, cases[c][2], 30)
		for gun in GUNS:
			var homing: bool = gun in HOMING
			t.global_position = Vector3(4.0 if c == "past a wall's end" else 0.0, DECK_Y + 0.05, -40.0 if homing else -10.0)
			if homing:
				t.global_position.x *= 4.0
			_want("%s %s" % [gun, c], (await _shot(e, t, gun, EIGER_GUN, true, 400 if homing else 60)).x, true)
		b.free()
	e.global_position = Vector3(0, DECK_Y + 0.05, 0)
	t.global_position = Vector3(0.0, DECK_Y + 0.05, -1.15)
	for gun in GUNS:
		if not gun in ["RocketLauncherLight", "SwarmHeavy", "FlamerHeavy"]:  # climbing first; the flame cone's aim point is behind a gun this close
			_want("%s at an enemy touching it" % gun, (await _shot(e, t, gun, Vector3(0, 1.4222, -0.696))).x, true)
	var ally := _spawn("Pegasus", 0, Vector3(1.0, DECK_Y + 0.05, -0.9))
	t.global_position = Vector3(1.0, DECK_Y + 0.05, -10.0)
	await _t(2)
	ally.global_position = Vector3(1.0, DECK_Y + 0.05, -0.9)
	_want("RifleHeavy from inside a teammate", (await _shot(e, t, "RifleHeavy", EIGER_GUN)).x, true)
	ally.global_position = Vector3(120, DECK_Y + 0.05, 100)
	t.global_position = Vector3(100, DECK_Y + 0.05, 100)
	var ev := _spawn("Everest", 1, Vector3(0, DECK_Y + 0.05, -1.75))
	ev.global_rotation.y = PI  # its shield toward the Eiger, the Eiger's gun in it
	await _t(3)
	ev.global_position = Vector3(0, DECK_Y + 0.05, -1.75)
	for gun in ["RifleHeavy", "MachineGunHeavy", "ShotgunHeavy", "SniperHeavy", "LaserCannonHeavy", "PatienceHeavy", "FrostBeamHeavy"]:
		var d := await _shot(e, ev, gun, Vector3(0, 1.4222, -0.696))
		if d.y <= 0.0 or d.x > 0.0:
			bad.append("%s at an Everest whose shield touches the gun: shield took %.1f, body %.1f" % [gun, d.y, d.x])
	ev.global_position = Vector3(140, DECK_Y + 0.05, 100)
	# --- every mech whose guns reach past its capsule, into a 10 m block
	_slab(Vector3(60, 12, 10), Vector3(0, DECK_Y + 6, -45.0))
	for mn in ["Hippogriff", "Eiger", "Everest", "Denali", "Vesuvius", "Kanchenjunga"]:
		var s := e if mn == "Eiger" else _spawn(mn, 0, Vector3.ZERO)
		if mn == "Eiger":
			s.call("configure_weapons", load("res://resources/mechs/Eiger.tres").weapon_slots)
		s.global_position = Vector3(0, DECK_Y + 0.05, -38.0)
		s.global_rotation = Vector3.ZERO
		await _t(2)
		await _push(s, Vector3.FORWARD, 60)
		for w in s.call("get_weapons"):
			_clear_shots()
			w.call("_do_fire")
			var n := 0
			for c in arena.get_children():
				if c is Projectile:
					n += 1
					if (c as Node3D).global_position.z < -40.0:
						bad.append("%s's %s round starts %.2f m into the block" % [mn, w.name, -40.0 - (c as Node3D).global_position.z])
			await _t(3)
			for c in arena.get_children():
				if c is Projectile:
					bad.append("%s's %s round flew on into the block" % [mn, w.name])
					break
			if n == 0:
				bad.append("setup: %s's %s fired no round" % [mn, w.name])
		s.global_position = Vector3(-150, DECK_Y + 0.05, 100)
	if not bad.is_empty():
		push_error("[probe] gun_in_wall FAIL (%d):\n  %s" % [bad.size(), "\n  ".join(bad)])
		get_tree().quit(1)
		return
	print("[probe] gun_in_wall done (%d guns)" % GUNS.size())
	get_tree().quit(0)
