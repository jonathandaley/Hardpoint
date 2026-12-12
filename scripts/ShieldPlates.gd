extends MultiMeshInstance3D
# T714 (handoff s8; user: decoration only, client-local, no sync): a breaking Everest shield buckles into
# a few large jagged plates instead of just vanishing (T242). The shield's box is split into a COLS x ROWS
# grid of plates thrown outward and up with a tumble; they bounce twice, lie flat and stay for the match.
# Like Casings: ONE MultiMesh (one draw call however many lie around), scripted motion, a ring of `cap`
# plates (GRAPHICS > LONG-LASTING CASINGS: 48 / 12), only airborne plates update, frozen once settled.

const GRAVITY := 14.0
const BOUNCES := 2
const BOUNCE_KEEP := 0.35
const COLS := 2
const ROWS := 3
const STEEL := Color(0.45, 0.47, 0.5)

var cap := 48

var _next := 0
var _used := 0
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _axis := PackedVector3Array()
var _rot: Array[Quaternion] = []
var _size := PackedVector3Array()
var _ground := PackedFloat32Array()
var _rate := PackedFloat32Array()
var _bounce := PackedInt32Array()
var _air: Array[int] = []
var _rng := RandomNumberGenerator.new()  # cosmetic

func _ready() -> void:
	name = "ShieldPlates"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _jagged_plate()
	mm.instance_count = cap
	mm.visible_instance_count = 0
	multimesh = mm
	for a in [_pos, _vel, _axis, _size]:
		a.resize(cap)
	_rot.resize(cap)
	_ground.resize(cap)
	_rate.resize(cap)
	_bounce.resize(cap)

## A unit plate (x, z in -0.5..0.5, 1 thick along y) with a jagged, irregular outline: a broken piece,
## not a tile. Every plate is this one shape, stretched and turned per instance.
static func _jagged_plate() -> ArrayMesh:
	var rim := PackedVector2Array()
	var radii := [0.52, 0.3, 0.55, 0.42, 0.5, 0.27, 0.53, 0.4]  # fixed: the same broken edge every run
	var jag := [0.0, 0.15, -0.1, 0.2, 0.05, -0.15, 0.1, -0.05]  # rad, uneven corners
	for k in radii.size():
		var a: float = TAU * k / radii.size() + 0.2 + jag[k]
		rim.append(Vector2(cos(a), sin(a)) * radii[k] * 1.15)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # flat faces, hard edges: broken metal, not pebbles
	for k in rim.size():
		var a := rim[k]
		var b := rim[(k + 1) % rim.size()]
		var a3 := Vector3(a.x, 0.5, a.y)
		var b3 := Vector3(b.x, 0.5, b.y)
		var a0 := Vector3(a.x, -0.5, a.y)
		var b0 := Vector3(b.x, -0.5, b.y)
		for tri in [[Vector3(0, 0.5, 0), a3, b3], [Vector3(0, -0.5, 0), b0, a0], [a3, b0, b3], [a3, a0, b0]]:  # clockwise = front
			for v in tri:
				st.add_vertex(v)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.5
	mat.roughness = 0.55
	st.set_material(mat)
	return st.commit()

## Break `shield` (a PhysicalShield with a box CollisionShape3D) into plates; `from` = its mech's center.
func shatter(shield: Node3D, from: Vector3) -> void:
	var cs := shield.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs == null or not (cs.shape is BoxShape3D):
		return
	var xf := cs.global_transform
	var size: Vector3 = (cs.shape as BoxShape3D).size
	var axes := [xf.basis.x.normalized(), xf.basis.y.normalized(), xf.basis.z.normalized()]
	var thin := 0
	for k in 3:
		if size[k] < size[thin]:
			thin = k
	var u: int = (thin + 1) % 3
	var w: int = (thin + 2) % 3
	if size[u] < size[w]:  # rows run along the longer side
		var t := u
		u = w
		w = t
	var y_axis: Vector3 = axes[thin]
	var out := (xf.origin - from)
	out.y = 0.0
	out = out.normalized() if out.length_squared() > 0.0001 else y_axis
	_take_material(shield)
	for r in ROWS:
		for c in COLS:
			var cu := (float(r) + 0.5) / ROWS - 0.5
			var cw := (float(c) + 0.5) / COLS - 0.5
			var p: Vector3 = xf.origin + axes[u] * cu * size[u] + axes[w] * cw * size[w]
			var x_axis: Vector3 = axes[w]
			var basis := Basis(x_axis, y_axis, x_axis.cross(y_axis)).orthonormalized()
			var v := out * _rng.randf_range(1.5, 3.0) + Vector3.UP * _rng.randf_range(1.5, 3.0) \
				+ (p - xf.origin).normalized() * _rng.randf_range(0.5, 1.5)
			var sz := Vector3(size[w] / COLS * _rng.randf_range(0.85, 1.05), clampf(size[thin], 0.1, 0.16),
				size[u] / ROWS * _rng.randf_range(0.85, 1.05))
			_add(p, v, Quaternion(basis), sz, Color.WHITE.darkened(_rng.randf_range(0.05, 0.3)))
	VFX.hit_sparks(xf.origin)
	VFX.hit_sparks(xf.origin + Vector3.UP * size[u] * 0.3)

## The plates wear the kit shield's own (pixel-tile) material, tinted per plate; triplanar in world space
## so the tiles keep the mech's pixel size whatever a plate's stretch. Plain steel without one.
func _take_material(shield: Node) -> void:
	if material_override != null:
		return
	for c in shield.get_children():
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh != null and mi.get_active_material(0) is StandardMaterial3D:
			var m := (mi.get_active_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
			m.vertex_color_use_as_albedo = true
			if m.uv1_triplanar:
				m.uv1_world_triplanar = true
			material_override = m
			return
	var plain := StandardMaterial3D.new()
	plain.vertex_color_use_as_albedo = true
	plain.albedo_color = STEEL
	plain.metallic = 0.5
	plain.roughness = 0.55
	material_override = plain

## T715: one loose chunk (the Eiger wall's rubble) -- the same flight, bounce and settle as a plate.
func throw_chunk(p: Vector3, v: Vector3, sz: Vector3, color: Color) -> void:
	var r := Quaternion(Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0.0, TAU))
	_add(p, v, r, sz, color)

func _add(p: Vector3, v: Vector3, rot: Quaternion, sz: Vector3, color: Color) -> void:
	var i := _next
	_next = (_next + 1) % cap
	_used = mini(_used + 1, cap)
	multimesh.visible_instance_count = _used
	_pos[i] = p
	_vel[i] = v
	_rot[i] = rot
	_size[i] = sz
	_axis[i] = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized()
	_rate[i] = _rng.randf_range(3.0, 8.0)
	_bounce[i] = 0
	var land := p + Vector3(v.x, 0.0, v.z) * 0.6
	_ground[i] = _floor_below(Vector3(land.x, p.y + 0.5, land.z), p.y - 40.0)
	multimesh.set_instance_color(i, color)
	if not _air.has(i):
		_air.append(i)
	_write(i)

## The floor under `from`, never a mech (T415's floating-casing lesson).
func _floor_below(from: Vector3, lowest: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, Vector3(from.x, lowest, from.z))
	var ex: Array[RID] = []
	for m in get_tree().get_nodes_in_group("mechs"):
		if m.has_method("get_exclude_rids"):
			ex.append_array(m.get_exclude_rids())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return float(hit.position.y) if hit else lowest

func _process(delta: float) -> void:
	if _air.is_empty():
		return
	var still: Array[int] = []
	for i in _air:
		var half := _size[i].y * 0.5
		var v := _vel[i]
		if _bounce[i] <= BOUNCES:  # in the air
			v.y -= GRAVITY * delta
			var p := _pos[i] + v * delta
			_rot[i] = (_rot[i] * Quaternion(_axis[i], _rate[i] * delta)).normalized()
			if p.y <= _ground[i] + half and v.y < 0.0:
				p.y = _ground[i] + half
				_bounce[i] += 1
				v = Vector3(v.x * 0.5, -v.y * BOUNCE_KEEP, v.z * 0.5)
				_rate[i] *= 0.4
			_vel[i] = v
			_pos[i] = p
			still.append(i)
		else:  # down for good: slide to a stop and settle flat (thin side up), keeping its heading
			_vel[i] = v * maxf(0.0, 1.0 - 8.0 * delta)
			_pos[i] += _vel[i] * delta
			_pos[i].y = _ground[i] + half
			var fwd := _rot[i] * Vector3.FORWARD
			var yaw := atan2(-fwd.x, -fwd.z) if Vector2(fwd.x, fwd.z).length_squared() > 0.0001 else 0.0
			var flat := Quaternion(Vector3.UP, yaw)
			_rot[i] = _rot[i].slerp(flat, minf(1.0, 10.0 * delta))
			if _rot[i].angle_to(flat) > 0.01 or _vel[i].length_squared() > 0.0004:
				still.append(i)
			else:  # at rest: onto the floor right under it (the landing spot was a guess at launch)
				_rot[i] = flat
				_ground[i] = _floor_below(_pos[i] + Vector3.UP * 0.5, _pos[i].y - 40.0)
				_pos[i].y = _ground[i] + half
		_write(i)
	_air = still

func _write(i: int) -> void:
	multimesh.set_instance_transform(i, Transform3D(Basis(_rot[i]) * Basis.from_scale(_size[i]), _pos[i]))

func airborne() -> int:
	return _air.size()

func used() -> int:
	return _used
