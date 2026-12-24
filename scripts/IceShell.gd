extends MeshInstance3D
# A mech frozen solid stands in a crust of ice blocks (user 2026-12-24: "Fully frozen could also have a graphic if
# that makes sense."), which melts down as it thaws; Swift's DASH and Kanchenjunga's AVALANCHE, which frost doesn't
# slow, burst out of it ("an ice breaking animation upon ability activation"). Every peer, off the snapshots' frost
# level (Mech._tick_frost); looks only. One mesh shared by all mechs, opaque, flat-shaded: one draw call a frozen mech.

const FULL := 0.97       # frost level that grows the crust
const GONE := 0.6        # thawed to here it has melted away, and after a break only a new freeze from below brings it back
const GROW_S := 0.15
const SHARDS := 26
const COLORS := [Color("#d8f2ff"), Color("#a9dcf5"), Color("#84c4e8"), Color("#c3e9fb")]

static var _mesh: ArrayMesh
static var _mat: StandardMaterial3D

var up := false      # the crust is on
var broken := false  # burst out of: none until it has thawed
var _k := 0.0

static func _build() -> void:
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.roughness = 0.25
	_mat.emission_enabled = true
	_mat.emission = Color("#2b5a75")
	_mat.emission_energy_multiplier = 0.5  # reads on the dark maps too
	var rng := RandomNumberGenerator.new()  # its own: every peer draws the same crust
	rng.seed = 771
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# for a mech 1 wide and 1 tall: a ring of slabs at the feet, spikes leaning out of it, a few plates on the body
	for i in 9:
		var a := TAU * i / 9.0 + rng.randf_range(-0.2, 0.2)
		_block(st, Vector3(cos(a) * 0.4, 0.09, sin(a) * 0.4), Vector3(0.26, rng.randf_range(0.16, 0.3), 0.22), a, 0.0, rng)
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf_range(-0.25, 0.25)
		_block(st, Vector3(cos(a) * 0.5, 0.24, sin(a) * 0.5), Vector3(0.11, rng.randf_range(0.34, 0.6), 0.11), a, rng.randf_range(0.2, 0.5), rng)
	for i in 6:
		var a := TAU * i / 6.0 + rng.randf_range(-0.3, 0.3)
		_block(st, Vector3(cos(a) * 0.42, rng.randf_range(0.42, 0.78), sin(a) * 0.42), Vector3(0.12, rng.randf_range(0.16, 0.26), 0.22), a, rng.randf_range(-0.15, 0.15), rng)
	_mesh = st.commit()
	_mesh.surface_set_material(0, _mat)

## A box turned to face outward at angle a and leaned out by `lean`.
static func _block(st: SurfaceTool, at: Vector3, size: Vector3, a: float, lean: float, rng: RandomNumberGenerator) -> void:
	var b := Basis(Vector3.UP, -a) * Basis(Vector3.BACK, -lean)
	st.set_color(COLORS[rng.randi() % COLORS.size()])
	for n: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		var u := Vector3(n.y, n.z, n.x)
		var v := n.cross(u)
		var q: Array[Vector3] = []
		for c: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1)]:
			q.append(at + b * ((n + u * c.x + v * c.y) * size * 0.5))
		st.set_normal(b * n)
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[k])

func _init() -> void:
	name = "IceShell"
	if _mesh == null:
		_build()
	mesh = _mesh
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## Each tick on every peer. `size` = the mech's width and height in its own (unscaled) space.
func tick(lv: float, shown: bool, size: Vector2, delta: float) -> void:
	if lv < GONE:
		up = false
		broken = false
	elif lv >= FULL and not broken:
		up = true
	_k = move_toward(_k, inverse_lerp(GONE, FULL, clampf(lv, GONE, FULL)) if up else 0.0, delta / GROW_S)
	visible = shown and _k > 0.01
	if visible:
		scale = Vector3(size.x * lerpf(0.75, 1.0, _k), size.y * _k, size.x * lerpf(0.75, 1.0, _k))

## The mech bursts out: true if there was a crust to break.
func shatter(fx_parent: Node) -> bool:
	if not up:
		return false
	up = false
	broken = true
	_k = 0.0
	var seen := visible
	visible = false
	if seen and VFX.fancy() and fx_parent != null:
		_shards(fx_parent)
	return true

func _shards(to: Node) -> void:
	var p := CPUParticles3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.24, 0.34, 0.12) * global_basis.get_scale().x
	box.material = _mat
	p.mesh = box
	p.amount = SHARDS
	p.lifetime = 0.9
	p.emitting = false  # until it stands where it belongs
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.45 * global_basis.get_scale().x
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 9.0
	p.gravity = Vector3(0.0, -18.0, 0.0)
	p.particle_flag_rotate_y = true
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	var shrink := Curve.new()  # solid to the end, then small: never see-through
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.6, 1.0))
	shrink.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = shrink
	var g := Gradient.new()
	g.set_color(0, COLORS[0])
	g.set_color(1, COLORS[2])
	p.color_initial_ramp = g
	to.add_child(p)
	p.global_position = global_position + Vector3.UP * 0.4 * global_basis.get_scale().y
	p.emitting = true
	p.finished.connect(p.queue_free)
