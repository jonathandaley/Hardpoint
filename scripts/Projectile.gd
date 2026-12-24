class_name Projectile
extends Node3D
# A fired projectile. Moves forward each physics tick, raycasting ahead to detect hits.
# Spawned by ProjectileGun; configure damage/speed/team before adding to the scene tree.

var speed: float = 40.0
var damage: float = 25.0
var lifetime: float = 3.0
var team: int = 0
var _exclude_rids: Array = []
var on_hit: Callable
var damage_override: Callable
var splash_radius: float = 0.0
var splash_damage: float = 0.0
var owner_body: Node3D = null
var source_weapon: Node3D = null  # T103/V28: weapon node for server-side damage clamp
var is_ghost: bool = false  # T100: client-side visual ghost; skips hit detection
var explode: bool = false   # T258: missiles burst into a fireball where they hit (ghosts too)
var gravity_y: float = 0.0  # T458: a mortar shell falls (m/s^2); 0 = a straight shot at `speed`
var missile_look: bool = false  # T692: drawn as a missile (FANCY EFFECTS) -- MissileLauncher's shots
const MISSILE_M := 0.7          # T692: its length
var tracer: bool = false    # T551: a bright streak behind it (Tracer Rounds), on every peer
var near_miss: float = -1.0  # T596: from its gun (WeaponBase.near_miss_hit); < 0 off
var _vel := Vector3.ZERO

## T458: a basis looking along v (a falling shell's nose follows its path).
static func basis_along(v: Vector3) -> Basis:
	var d := v.normalized()
	return Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.99 else Vector3.FORWARD)

@export var smoke_trail: bool = false

const _SMOKE_INTERVAL := 0.06
const _SMOKE_LIFETIME := 0.18
# T630 (HUMAN_FOUND 2026-12-03: "The smoke trails on rifle shots are choppy, probably because puffs are left at too
# regular an interval."): a 16 cm puff every _SMOKE_INTERVAL was a bead every 3.3 m on a 55 m/s rifle round; each
# interval now lays a segment from where the last one ended (one pooled box, as a puff was one pooled sphere)
const SMOKE_COLOR := Color(0.44, 0.44, 0.44)
const SMOKE_W := 0.12  # m, thinning to nothing as it fades
const SMOKE_ALPHA := 0.45  # T672 (HUMAN_FOUND 2026-12-09: "The new smoke trails are too strong, make them fainter."): was 1.0
var _smoke_from := Vector3.INF

static var _smoke_mesh: SphereMesh = null
static var _smoke_mat: StandardMaterial3D = null

var _age: float = 0.0
var _distance_traveled: float = 0.0
var _smoke_timer: float = 0.0


static func _init_smoke() -> void:
	if _smoke_mesh != null:
		return
	_smoke_mesh = SphereMesh.new()
	_smoke_mesh.radius = 0.08
	_smoke_mesh.height = 0.16
	_smoke_mat = StandardMaterial3D.new()
	_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_smoke_mat.albedo_color = Color(0.44, 0.44, 0.44)


func _spawn_smoke() -> void:
	var fx: Node = VFX._fx()
	if fx != null:  # T525: one pooled instance, not a node + draw call per puff
		if _smoke_from.distance_squared_to(global_position) > 0.0001:
			fx.beam(_smoke_from, global_position, SMOKE_W, 0.0, SMOKE_COLOR, 0.0, _SMOKE_LIFETIME, SMOKE_ALPHA)  # T630 / T672
		_smoke_from = global_position
		return
	_init_smoke()
	var mi := MeshInstance3D.new()
	mi.mesh = _smoke_mesh
	mi.set_surface_override_material(0, _smoke_mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(mi)
	mi.global_position = global_position
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ZERO, _SMOKE_LIFETIME)
	tw.tween_callback(mi.queue_free)


# T525: a plain-sphere bullet (ProjectileGrey) is drawn by the arena's FxPool -- one draw for all of
# them -- and hides its own mesh; other projectile looks (missiles) keep theirs.
func _ready() -> void:
	add_to_group("shots")  # T520(e) / T577: what bots sidestep (homing ones skipped there)
	if tracer and VFX._fx() != null:
		VFX._fx().streak(self)  # T551: the pool draws it with the bullets (no extra draw)
	var mi := get_node_or_null("Mesh") as MeshInstance3D
	if missile_look and VFX.fancy() and VFX._fx() != null:  # T692
		VFX._fx().missile(self, MISSILE_M)
		if mi != null:
			mi.visible = false
		return
	if mi == null or not (mi.mesh is SphereMesh):
		return
	var fx: Node = VFX._fx()
	if fx == null:
		return
	var mat := mi.get_surface_override_material(0) as StandardMaterial3D
	fx.follow(self, (mi.mesh as SphereMesh).radius, mat.albedo_color if mat != null else Color(0.58, 0.58, 0.6))
	mi.visible = false

func _physics_process(delta: float) -> void:
	if not Game.prof_on:  # T165 profiling shim
		_physics_process_impl(delta)
		return
	var t0 := Time.get_ticks_usec()
	_physics_process_impl(delta)
	Game.prof_add("projectile", Time.get_ticks_usec() - t0)

func _physics_process_impl(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		# T272 (HUMAN_FOUND 2026-11-05: "Missiles should explode once they hit maximum range,
		# regardless of whether they hit anything"): a missile bursts where its range ends --
		# splash on the server's real shot, the fireball on every peer (ghosts too).
		if explode:
			if not is_ghost:
				_splash(null)
			_explode_at(global_position)
		queue_free()
		return

	if smoke_trail:
		if _smoke_from == Vector3.INF:
			_smoke_from = global_position  # the trail starts where the round first is
		_smoke_timer += delta
		if _smoke_timer >= _SMOKE_INTERVAL:
			_smoke_timer = 0.0
			_spawn_smoke()

	var step := -global_transform.basis.z * speed * delta
	if gravity_y > 0.0:  # T458
		if _vel == Vector3.ZERO:
			_vel = step / delta
		_vel.y -= gravity_y * delta
		step = _vel * delta
		global_transform.basis = basis_along(_vel)
	_distance_traveled += step.length()

	if is_ghost:
		# cosmetic only: a ghost never damages, it just ends (a missile bursts) on what it meets -- bullets too: they
		# flew on through the wall that had stopped the server's
		var gq := PhysicsRayQueryParameters3D.create(global_position, global_position + step)
		gq.exclude = _exclude_rids
		var gr := get_world_3d().direct_space_state.intersect_ray(gq)
		if gr:
			if explode:
				_explode_at(gr.position)
			queue_free()
			return
		global_position += step
		return

	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position + step)
	if not _exclude_rids.is_empty():
		query.exclude = _exclude_rids
	var result := space.intersect_ray(query)
	if near_miss >= 0.0 and is_instance_valid(source_weapon):  # T596 / T605: the round lands on a visible body it passed
		result = source_weapon.near_miss_hit(get_tree(), global_position, global_position + step, result, team, near_miss)

	if result:
		if result.collider.has_method("note_block"):
			result.collider.note_block(team)  # T679: a WALL stopped it
		if result.collider.has_method("take_damage"):
			var target_team: int = result.collider.get("team") if "team" in result.collider else -1
			if target_team != team:
				# a lambda from a freed gun still says is_valid() (Godot 4.6): check the object it is bound to too
				var actual: float = damage_override.call(_distance_traveled) if damage_override.is_valid() and is_instance_valid(damage_override.get_object()) else damage
				# a gun freed while its round flew (its mech re-armed / gone) is no attacker -- passing it was a script error
				result.collider.take_damage(actual, source_weapon if is_instance_valid(source_weapon) else null)
				if on_hit.is_valid() and is_instance_valid(on_hit.get_object()):
					on_hit.call(result.collider, result.position)
		_splash(result.collider)
		if explode:
			_explode_at(result.position)
		queue_free()
		return

	global_position += step

# Splash: enemy mechs (not `direct`, already hit, nor the shooter) within splash_radius of
# here take splash_damage falling off linearly with distance to their body (T327).
func _splash(direct: Object) -> void:
	if splash_radius <= 0.0:
		return
	for mech in get_tree().get_nodes_in_group("mechs"):
		if mech == direct or (is_instance_valid(owner_body) and mech == owner_body):
			continue
		if int(mech.get("team")) == team:
			continue
		var dist: float = mech_distance(mech as Node3D, global_position)
		if dist < splash_radius:
			mech.take_damage(splash_damage * (1.0 - dist / splash_radius), source_weapon)
			confirm_splash(source_weapon, mech)

## T561 (user: "Splash should show hit."): splash flashes the shooter's hit-X like a direct hit, sparks on
## the victim; no impact sound (the blast has its own). Not on_hit: Swarm's also rolls a split.
static func confirm_splash(weapon: Node, mech: Node) -> void:
	if is_instance_valid(weapon) and weapon.is_inside_tree() and weapon.has_method("_emit_hit_if_visible"):
		weapon._emit_hit_if_visible(mech, Vector3.ZERO, false)

# T327 (user 2026-11-05 "Yes" to measuring splash to the nearest point of the mech): distance
# from p to the mech's collision capsule (0 inside it) -- it was to the mech's origin at its
# feet, so a chest-height burst on a tall mech lost ~1/3. Falls back to the origin.
static func mech_distance(mech: Node3D, p: Vector3) -> float:
	var cs := mech.get_node_or_null("CollisionShape3D") as CollisionShape3D
	var cap := cs.shape as CapsuleShape3D if cs != null else null
	if cap == null:
		return mech.global_position.distance_to(p)
	var xf := cs.global_transform
	var k := xf.basis.get_scale().x
	var half := maxf(cap.height * 0.5 - cap.radius, 0.0)
	var a := xf * Vector3(0, -half, 0)
	var b := xf * Vector3(0, half, 0)
	return maxf(Geometry3D.get_closest_point_to_segment(p, a, b).distance_to(p) - cap.radius * k, 0.0)

# T258: an orange fireball swells and fades in 0.3 s inside a slower gray smoke puff,
# sized to the splash radius. Purely visual; freed after 0.9 s. T272 (user: "20% too
# big"): fireball radius 0.4 x splash radius (was 0.5), smoke 0.56 (was 0.7).
const BOOM_SCALE := 0.8
static var _boom_mesh: SphereMesh = null

func _explode_at(pos: Vector3) -> void:
	if _boom_mesh == null:
		_boom_mesh = SphereMesh.new()
		_boom_mesh.radius = 0.5
		_boom_mesh.height = 1.0
		_boom_mesh.radial_segments = 16
		_boom_mesh.rings = 8
	# T331 (HUMAN_FOUND 2026-11-05: new "missile_explosion" sound): each peer plays it at its own
	# fireball (real shot or client ghost), so no RPC.
	SoundManager.play_sfx("missile_explosion", pos)
	var boom := Node3D.new()
	boom.name = "Explosion"
	get_tree().current_scene.add_child(boom)
	boom.global_position = pos
	var r := maxf(splash_radius, 1.5)
	for i in 2:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.6, 0.18, 1.0) if i == 0 else Color(0.32, 0.3, 0.28, 0.6)
		var mi := MeshInstance3D.new()
		mi.mesh = _boom_mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.scale = Vector3.ONE * 0.3
		boom.add_child(mi)
		var t := 0.3 if i == 0 else 0.8
		var tw := mi.create_tween().set_parallel()
		tw.tween_property(mi, "scale", Vector3.ONE * r * BOOM_SCALE * (1.0 if i == 0 else 1.4), t).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(mat, "albedo_color:a", 0.0, t)
	boom.create_tween().tween_callback(boom.queue_free).set_delay(0.9)
