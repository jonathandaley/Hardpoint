extends Node
# T596 probe (user 2026-12-02: SNIPER / PATIENCE / LASER near-misses "Fit to visible, lasers are fine to be a bit wider
# but not much, and don't ever count weapons in hitbox"): every roster mech's visible body measured against its capsule
# (printed); on the mech whose body reaches furthest past it -- a shot through a body part outside the capsule hits, one
# just past every body part misses, LASER's +0.1 m catches 0.05 m past and not 0.15 m, a shot through a weapon alone can
# miss, a wall in front blocks, an ally is never hit; then PATIENCE, LASER and a sniper round fired for real.
const DECK_Y := 400.0
const WB := preload("res://scripts/WeaponBase.gd")

var bad: Array = []

func _fail(msg: String) -> void:
	push_error("[probe] near_miss FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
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
	var dcs := CollisionShape3D.new()
	dcs.shape = BoxShape3D.new()
	(dcs.shape as BoxShape3D).size = Vector3(400, 2, 400)
	deck.add_child(dcs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var InputSource := load("res://scripts/InputSource.gd")
	for team in 2:
		for m in arena.get("_team_mechs")[team]:
			var src: Node = InputSource.new()
			add_child(src)
			m.call("set_input_source", src)
			(m as Node3D).global_position = Vector3(150 * (team * 2 - 1), DECK_Y + 0.5, 150)

	# every roster mech, stock guns, 40 m apart on the deck: measure its body against its capsule
	var roster: Array = (load("res://scripts/Lobby.gd") as Script).get_script_constant_map()["ROSTER"]
	var reach_best := 0.0
	var target: Node3D = null
	var lines: Array = []
	for i in roster.size():
		var def: Resource = load(roster[i])
		var m: CharacterBody3D = def.scene.instantiate()
		m.team = 0
		m.name = String(def.display_name)
		m.scale = Vector3.ONE * def.body_scale
		m.max_health = 5000.0
		MechVisuals.apply(m, def.display_name)
		arena.add_child(m)
		m.configure_shield(false)
		m.configure_energy_shield(false, 0.0, 0.0, 0.0)
		m.weapon_scale = def.weapon_scale
		m.configure_weapons(def.weapon_slots)
		var src: Node = InputSource.new()
		add_child(src)
		m.call("set_input_source", src)
		m.global_position = Vector3(-120 + 40 * (i % 7), DECK_Y + 0.5, -60 + 40 * (i / 7))
		m.set("health", 5000.0)
		m.set("invincible", false)
		await get_tree().process_frame
		var r := _measure(m, def.display_name)
		lines.append(r["line"])
		if r["side"] > reach_best:
			reach_best = r["side"]
			target = m
	print("[probe] near_miss bodies (m, world; capsule = the movement / hit capsule):\n  " + "\n  ".join(lines))
	if target == null or reach_best < 0.05:
		_fail("no mech's visible body reaches past its capsule -- nothing to test")
		return
	await _checks(arena, target)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] near_miss done (target %s, body %.2f m past its capsule)" % [target.name, reach_best])
	get_tree().quit(0)

## Side / front reach of the union of body boxes in the mech's frame vs the capsule, and weapon meshes left out.
func _measure(m: Node3D, name: String) -> Dictionary:
	var inv := m.global_transform.affine_inverse()
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var body := WB.body_meshes(m)
	for mi in body:
		var b: AABB = (mi as MeshInstance3D).get_aabb()
		for k in 8:
			var p: Vector3 = inv * ((mi as MeshInstance3D).global_transform * b.get_endpoint(k))
			lo = lo.min(p)
			hi = hi.max(p)
	var cs := m.get_node("CollisionShape3D") as CollisionShape3D
	var cap := cs.shape as CapsuleShape3D
	var s: float = m.scale.x
	var side: float = maxf(absf(lo.x - cs.position.x), absf(hi.x - cs.position.x)) * s
	var front: float = maxf(absf(lo.z - cs.position.z), absf(hi.z - cs.position.z)) * s
	var guns := 0
	for w in m.get_weapons():
		guns += (w as Node).find_children("*", "MeshInstance3D", true, false).size()
	var counted_guns := body.filter(func(mi): return _under_weapon(mi)).size()
	if counted_guns > 0:
		bad.append("%s: %d weapon meshes counted as body" % [name, counted_guns])
	if body.size() < 4:
		bad.append("%s: only %d body meshes found" % [name, body.size()])
	var r: float = cap.radius * s
	return {"side": side - r, "line": "%-13s capsule r %.2f | body to the side %.2f (+%.2f), front/back %.2f (+%.2f) | %d body meshes, %d weapon meshes left out" % [
		name, r, side, side - r, front, front - r, body.size(), guns]}

func _under_weapon(n: Node) -> bool:
	var p := n.get_parent()
	while p != null:
		if p is WeaponBase:
			return true
		p = p.get_parent()
	return false

## A line straight through the target front to back at `x`, `y` (target-local, unscaled): from, to (world).
func _line(t: Node3D, x: float, y: float) -> Array:
	return [t.to_global(Vector3(x, y, 20)), t.to_global(Vector3(x, y, -20))]

func _ray(t: Node3D, a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b)
	return t.get_world_3d().direct_space_state.intersect_ray(q)

func _hits(t: Node3D, ln: Array, grow: float, team := 1) -> bool:
	var r := WB.near_miss_hit(get_tree(), ln[0], ln[1], _ray(t, ln[0], ln[1]), team, grow)
	return not r.is_empty() and r.collider == t

## The outermost run of lines at height `y` (local) that miss the capsule but hit the visible body: (start, end) x.
## Scanned in one frame -- an idle mech's parts bob, so a shot is lined up the frame it fires.
func _run_at(t: Node3D, y: float) -> Vector2:
	var cs := t.get_node("CollisionShape3D") as CollisionShape3D
	var x := cs.position.x + (cs.shape as CapsuleShape3D).radius + 0.02
	var run := Vector2(-1, -1)
	var on := false
	while x < 4.0:
		var ln := _line(t, x, y)
		var h := _hits(t, ln, 0.0) and _ray(t, ln[0], ln[1]).is_empty()
		if h and not on:
			run = Vector2(x, x)
		if h:
			run.y = x
		on = h
		x += 0.01
	return run

## Through the middle of that run: well inside a body part, well outside the capsule.
func _mid(t: Node3D, y: float) -> Array:
	var r := _run_at(t, y)
	return _line(t, (r.x + r.y) * 0.5, y)

func _checks(arena: Node, t: Node3D) -> void:
	var cs := t.get_node("CollisionShape3D") as CollisionShape3D
	var cap_r := (cs.shape as CapsuleShape3D).radius
	# the widest body box sideways: scan its height for the furthest-out line that still hits
	var best := Vector2.ZERO  # x, y (local)
	for yi in range(1, 30):
		var y := 0.1 * yi
		var x := cs.position.x + cap_r + 0.02
		var last := -1.0
		while x < 4.0:
			var ln := _line(t, x, y)
			if _hits(t, ln, 0.0) and _ray(t, ln[0], ln[1]).is_empty():
				last = x
			x += 0.01
		if last > best.x:
			best = Vector2(last, y)
	if best.x <= 0.0:
		bad.append("no line beside the capsule hits the visible body")
		return
	var y := best.y
	var s: float = t.scale.x
	var inside := _line(t, best.x - 0.03 / s, y)  # just inside the outermost body part, outside the capsule
	if not _ray(t, inside[0], inside[1]).is_empty():
		bad.append("the test line meets the capsule")
	if not _hits(t, inside, 0.0):
		bad.append("a shot through the visible body %.2f m past the capsule misses" % ((best.x - cs.position.x - cap_r) * s))
	var past1 := _line(t, best.x + 0.05 / s, y)
	var past2 := _line(t, best.x + 0.15 / s, y)
	if _hits(t, past1, 0.0):
		bad.append("an exact shot 0.05 m past the body hits")
	if not _hits(t, past1, 0.1):
		bad.append("LASER (+0.1 m) misses 0.05 m past the body")
	if _hits(t, past2, 0.1):
		bad.append("LASER (+0.1 m) hits 0.15 m past the body (want not much wider)")
	if _hits(t, inside, 0.0, int(t.get("team"))):
		bad.append("an ally's body stops the shot")
	# a wall in front of it
	var wall := StaticBody3D.new()
	var wcs := CollisionShape3D.new()
	wcs.shape = BoxShape3D.new()
	(wcs.shape as BoxShape3D).size = Vector3(6, 6, 0.5)
	wall.add_child(wcs)
	arena.add_child(wall)
	wall.global_transform = Transform3D(t.global_transform.basis.orthonormalized(), t.to_global(Vector3(0, 1, 8)))
	await get_tree().physics_frame
	var wr := WB.near_miss_hit(get_tree(), inside[0], inside[1], _ray(t, inside[0], inside[1]), 1, 0.0)
	if wr.is_empty() or wr.collider != wall:
		bad.append("a wall in front doesn't block the near-miss")
	wall.free()
	await get_tree().physics_frame
	# a weapon alone: some line through a gun's middle misses (if guns counted, every one would hit)
	var gun_ok := false
	for w in t.get_weapons():
		for mi in (w as Node).find_children("*", "MeshInstance3D", true, false):
			var c: Vector3 = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb().get_center()
			for d in [Vector3.UP, Vector3.RIGHT, Vector3.BACK, Vector3(1, 1, 0).normalized(), Vector3(0, 1, 1).normalized()]:
				var g: Vector3 = t.global_transform.basis.orthonormalized() * d
				var a := c - g * 15.0
				var b := c + g * 15.0
				var r := WB.near_miss_hit(get_tree(), a, b, _ray(t, a, b), 1, 0.0)
				if r.is_empty():
					gun_ok = true
					break
			if gun_ok:
				break
		if gun_ok:
			break
	if not gun_ok:
		bad.append("every line through a weapon hits (weapons counted as body?)")
	await _fired(arena, t, y)

## The real guns: PATIENCE (exact) and LASER (+0.1 m) from a camera on the line, a sniper round flying it.
func _fired(arena: Node, t: Node3D, y: float) -> void:
	var s: float = t.scale.x
	var inside := _mid(t, y)
	var shooter: Node3D = arena.get("_team_mechs")[1][0]
	var slots: Array = []
	for p in ["PatienceHeavy", "LaserCannonHeavy", "SniperHeavy"]:
		var slot = load("res://scripts/WeaponSlotDef.gd").new()
		slot.slot_size = 1
		slot.position = Vector3(0.7, 1.5, 0.3)
		slot.weapon_scene = load("res://scenes/weapons/%s.tscn" % p)
		slots.append(slot)
	shooter.call("configure_weapons", slots)
	var back: Vector3 = (inside[0] - inside[1]).normalized()
	shooter.global_position = Vector3(inside[0].x, DECK_Y + 0.5, inside[0].z) + Vector3(back.x, 0, back.z) * 4.0
	for i in 3:
		await get_tree().physics_frame
	var ws: Array = shooter.get_weapons()
	var cam := shooter.get("camera") as Camera3D
	for c in [[ws[0], "PATIENCE through the body"], [ws[1], "LASER 0.05 m past the body"]]:
		var w: Node = c[0]
		var ln: Array = _mid(t, y) if w == ws[0] else _line(t, _run_at(t, y).y + 0.05 / s, y)  # lined up this frame
		w.set("_charge_time", 3.0)
		var h0: float = t.get("health")
		cam.global_transform = Transform3D(Basis.looking_at(ln[1] - ln[0]), ln[0])
		w.call("_do_fire")
		if float(t.get("health")) >= h0:
			bad.append("%s did no damage" % c[1])
	# a sniper round down the line, and the same round with near-misses off (it really does pass the capsule);
	# each lined up once the target has stopped moving (the hits above shove it a little)
	for on in [true, false]:
		var still := 0
		var last: Vector3 = t.global_position
		for i in 180:
			await get_tree().physics_frame
			still = still + 1 if t.global_position.distance_to(last) < 0.001 else 0
			last = t.global_position
			if still >= 10:
				break
		var h0: float = t.get("health")
		var proj := (load("res://scenes/weapons/ProjectileGrey.tscn") as PackedScene).instantiate()
		proj.set("damage", 60.0)
		proj.set("speed", 168.0)
		proj.set("lifetime", 1.0)
		proj.set("team", 1)
		proj.set("source_weapon", ws[2])
		proj.set("near_miss", float(ws[2].get("near_miss")) if on else -1.0)
		get_tree().current_scene.add_child(proj)
		inside = _mid(t, y)
		(proj as Node3D).global_transform = Transform3D(Basis(), inside[0]).looking_at(inside[1])
		for i in 40:
			await get_tree().physics_frame
		var took: bool = float(t.get("health")) < h0
		if on and not took:
			bad.append("a sniper round through the visible body did no damage")
		if not on and took:
			bad.append("the test line hits the capsule (a round with near-misses off still hit)")
	await _wired(shooter, t)

## T605 (user 2026-12-03: every weapon fits the visible body): each launcher hands its near-miss to the rounds it fires
## -- the round code itself is checked by the sniper round above (Projectile) and shares its two lines with HomingProjectile.
## Not here: arc (locks onto the target's center), flamer (a cone), orbital (an area) -- no shot line to test.
func _wired(shooter: Node3D, t: Node3D) -> void:
	var names := ["MachineGunHeavy", "RifleHeavy", "MissileLauncherHeavy", "MortarHeavy", "RocketLauncherLight", "ShotgunHeavy", "SwarmHeavy"]
	var slots: Array = []
	for p in names:
		var slot = load("res://scripts/WeaponSlotDef.gd").new()
		slot.slot_size = 0 if p.ends_with("Light") else 1
		slot.position = Vector3(0.7, 1.5, 0.3)
		slot.weapon_scene = load("res://scenes/weapons/%s.tscn" % p)
		slots.append(slot)
	shooter.call("configure_weapons", slots)
	for i in 3:
		await get_tree().physics_frame
	var seen: Array = []  # [source weapon, near_miss] as each round enters the tree
	var grab := func(n: Node) -> void:
		if "near_miss" in n and "source_weapon" in n:
			seen.append([n.get("source_weapon"), float(n.get("near_miss"))])
	get_tree().node_added.connect(grab)
	var ws: Array = shooter.get_weapons()
	shooter.set("locked_target", t)  # set now: the mech re-picks its lock every tick
	for w in ws:
		w.call("_do_fire")
	await get_tree().process_frame
	get_tree().node_added.disconnect(grab)
	if ws.size() != names.size():
		bad.append("only %d of %d T605 weapons mounted" % [ws.size(), names.size()])
	for w in ws:
		var wn: String = (w as Node).scene_file_path.get_file()
		var rounds := seen.filter(func(r): return r[0] == w)
		if rounds.is_empty():
			bad.append("%s fired no round the probe could see" % wn)
		elif rounds.any(func(r): return r[1] < 0.0):
			bad.append("%s's rounds have near-misses off" % wn)
	print("[probe] near_miss T605: %d rounds from %d weapons, all with near-misses" % [seen.size(), ws.size()])
