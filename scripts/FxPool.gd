extends Node3D
# T525 (user 2026-11-19: the browser "did lag with lots of MGs going"; Firefox, all bots on heavy MGs:
# draws 320 -> 650 in a fight, 70 -> 20-30 fps): every short-lived effect piece -- muzzle flash, hit
# spark, tracer, explosion core / chunk / debris -- was its own node with its own material and tween,
# so one draw call each (~0.025 ms apiece in Firefox) plus a node to build and free. Now each piece is
# one instance of one of two MultiMeshes (spheres, boxes): 2 draw calls however many are flying.
# Each piece moves / scales / fades linearly from a start to an end state over its life (the old
# tweens set an ease without a transition, which Godot's linear transition ignores -- linear it is),
# except a tracer's fade, quadratic ease-in as before. The old materials' emission showed nothing (unshaded,
# Compatibility renderer, no glow: renders matched) -- the energies are kept for T523 effects. Cosmetic, local on every peer;
# none on a dedicated server. Full -> the oldest piece is reused.

const CAP := [1024, 512, 256]  # spheres, boxes (T568: + tracer trails), soft (see-through) spheres
enum { SPHERE, BOX, SOFT }
const LAYERS := 3

var _mmi: Array[MultiMeshInstance3D] = []
var _buf: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
# per live piece, per layer: [t, dur, delay, p0, p1, basis (orientation, unit), s0, s1, col, e0, e1, a0, a1,
# quad_alpha, id, drop] -- drop: meters it falls by the end (a spark's arc), quadratic in time
var _live: Array = [[], [], []]

func _ready() -> void:
	name = "FxPool"
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var soft := SphereMesh.new()  # T523: smoke -- its own mesh, see-through material
	soft.radius = 1.0
	soft.height = 2.0
	soft.radial_segments = 8
	soft.rings = 4
	for k in LAYERS:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		if k != SPHERE:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA  # tracers / smoke fade out
		var mesh: Mesh = sphere if k == SPHERE else (box if k == BOX else soft)
		mesh.surface_set_material(0, mat)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = CAP[k]
		mm.visible_instance_count = 0
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.extra_cull_margin = 16384.0  # pieces are anywhere: never cull the whole set
		add_child(mmi)
		_mmi.append(mmi)
		_buf[k].resize(CAP[k] * 16)  # once: each frame fills the live front of it

## A sphere piece: radius r0 -> r1 (m), p0 -> p1, energy e0 -> e1, over dur s after delay s.
func sphere(p0: Vector3, p1: Vector3, r0: float, r1: float, col: Color, e0: float, e1: float, dur: float, delay := 0.0, drop := 0.0) -> void:
	_add(SPHERE, [0.0, dur, delay, p0, p1, Basis.IDENTITY, Vector3.ONE * r0, Vector3.ONE * r1, col, e0, e1, 1.0, 1.0, false, _next_id(), drop])

## T523: a see-through puff (smoke): radius r0 -> r1, alpha a0 -> a1, p0 -> p1.
func puff(p0: Vector3, p1: Vector3, r0: float, r1: float, col: Color, a0: float, a1: float, dur: float, delay := 0.0) -> void:
	_add(SOFT, [0.0, dur, delay, p0, p1, Basis.IDENTITY, Vector3.ONE * r0, Vector3.ONE * r1, col, 0.0, 0.0, a0, a1, false, _next_id(), 0.0])

## A tracer: a box from -> to, width w0 -> w1 across, energy e0 -> 0 and alpha a0 -> 0 (quadratic ease-in).
func beam(from: Vector3, to: Vector3, w0: float, w1: float, col: Color, e0: float, dur: float, a0 := 1.0) -> void:
	var d := to - from
	var up := Vector3.UP if absf(d.normalized().dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var b := Basis.looking_at(d, up)
	var mid := (from + to) * 0.5
	var l := d.length()
	_add(BOX, [0.0, dur, 0.0, mid, mid, b, Vector3(w0, w0, l), Vector3(w1, w1, l), col, e0, 0.0, a0, 0.0, true, _next_id(), 0.0])

# Bullets in flight (Projectile with a plain sphere mesh): [node, radius, color] -- drawn where the node
# is each frame as part of the sphere set; a freed one drops out.
var _follow: Array = []

func follow(n: Node3D, radius: float, col: Color) -> void:
	_follow.append([n, radius, col])

# T551 Tracer Rounds: shots with a streak -- a sphere stretched STREAK_M back along the node's flight (-Z
# forward), drawn where the node is each frame as part of the sphere set (no extra draw); a freed one drops out.
const STREAK_M := 4.0
const STREAK_R := 0.13
const STREAK_COLOR := Color(1.0, 0.85, 0.35)
# T568 (user: "Tracer rounds are just brighter shots instead of a trail"): each streak also lays a trail
# -- a beam from where it last laid one, every TRAIL_SEG_M, fading over TRAIL_S (the box set: no extra draw).
# ponytail: ~speed / TRAIL_SEG_M x TRAIL_S boxes per shot in flight (an MG ~200); a longer segment if the cap bites
const TRAIL_S := 0.8
const TRAIL_SEG_M := 5.0
const TRAIL_W := 0.09
const TRAIL_COLOR := Color(1.0, 0.75, 0.3)
var _streak: Array = []  # [node, where its trail ends, where it was first seen (both INF until its first frame)]
var _streaks_made := 0

## T625 (HUMAN_FOUND 2026-12-03: "Tracers show behind the weapon as they shoot off ... annoying with the machine gun"):
## a streak reaches STREAK_M back along its flight, but never past where its shot was first seen (at the muzzle).
## [center, back direction, half length]
func _streak_span(st: Array) -> Array:
	var xf: Transform3D = (st[0] as Node3D).global_transform
	var back: Vector3 = xf.basis.z.normalized()  # flight is -Z
	var l: float = 0.0 if st[2] == Vector3.INF else minf(STREAK_M, xf.origin.distance_to(st[2]))
	return [xf.origin + back * (l * 0.5), back, l * 0.5]

## Probe tracer_rounds: [shot, its back end] for each streak, as drawn.
func streak_spans() -> Array:
	var out: Array = []
	for st in _streak:
		if is_instance_valid(st[0]):
			var sp := _streak_span(st)
			out.append([st[0], (sp[0] as Vector3) + (sp[1] as Vector3) * float(sp[2])])
	return out

func streak(n: Node3D) -> void:
	_streak.append([n, Vector3.INF, Vector3.INF])
	_streaks_made += 1

## Streaks made so far (probe tracer_rounds). Was the live count, which a streak expiring in the same
## frame as a new one left flat (a tracer_rounds flake, T557 suite).
func streaks() -> int:
	return _streaks_made

# T692 (user 2026-12-10: "Missiles should actually look like missiles (rockets, too). Toggled with fancy."):
# missiles and rockets in flight, with FANCY EFFECTS on, as chunky boxy missiles -- gray body, red nose, four fins,
# a hot exhaust at the tail -- one MultiMesh for all of them (one draw call), each drawn where its node is, nose
# along the node's -Z (its flight). Fancy off: the old sphere / capsule.
const MISSILE_CAP := 256
var _missile_mmi: MultiMeshInstance3D = null
var _missiles: Array = []  # [node, length m]

func missile(n: Node3D, length: float) -> void:
	if _missile_mmi == null:
		_missile_mmi = MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _missile_mesh()
		mm.instance_count = MISSILE_CAP
		mm.visible_instance_count = 0
		_missile_mmi.multimesh = mm
		_missile_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_missile_mmi.extra_cull_margin = 16384.0
		add_child(_missile_mmi)
	_missiles.append([n, length])

## Probe missile_look: the missiles drawn now, [node, length].
func missiles() -> Array:
	return _missiles.filter(func(m): return is_instance_valid(m[0]))

## One unit long along -Z (nose at -0.5): boxes, flat vertex colors.
static func _missile_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := Color(0.78, 0.79, 0.76)
	var fin := Color(0.35, 0.37, 0.38)
	for b in [[Vector3(-0.07, -0.07, -0.36), Vector3(0.07, 0.07, 0.40), body],
			[Vector3(-0.045, -0.045, -0.5), Vector3(0.045, 0.045, -0.36), Color(0.86, 0.18, 0.12)],  # nose
			[Vector3(-0.17, -0.012, 0.24), Vector3(0.17, 0.012, 0.42), fin],  # fins, crossed
			[Vector3(-0.012, -0.17, 0.24), Vector3(0.012, 0.17, 0.42), fin],
			[Vector3(-0.05, -0.05, 0.40), Vector3(0.05, 0.05, 0.5), Color(1.0, 0.72, 0.22)]]:  # exhaust
		_box(st, b[0], b[1], b[2])
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	return st.commit()

static func _box(st: SurfaceTool, a: Vector3, b: Vector3, col: Color) -> void:
	var c := [Vector3(a.x, a.y, a.z), Vector3(b.x, a.y, a.z), Vector3(b.x, b.y, a.z), Vector3(a.x, b.y, a.z),
		Vector3(a.x, a.y, b.z), Vector3(b.x, a.y, b.z), Vector3(b.x, b.y, b.z), Vector3(a.x, b.y, b.z)]
	st.set_color(col)
	for f in [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [3, 7, 6, 2], [0, 4, 7, 3], [1, 2, 6, 5]]:  # culling off: winding doesn't matter
		for i in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(c[f[i]])

func _draw_missiles() -> void:
	if _missile_mmi == null:
		return
	var mm := _missile_mmi.multimesh
	var n := 0
	var i := 0
	while i < _missiles.size():
		var m: Array = _missiles[i]
		if not is_instance_valid(m[0]) or not (m[0] as Node3D).is_inside_tree():
			_missiles[i] = _missiles[_missiles.size() - 1]
			_missiles.pop_back()
			continue
		i += 1
		if n < MISSILE_CAP:
			var xf: Transform3D = (m[0] as Node3D).global_transform
			mm.set_instance_transform(n, Transform3D(xf.basis.orthonormalized().scaled_local(Vector3.ONE * float(m[1])), xf.origin))
			n += 1
	mm.visible_instance_count = n

var _ids := 0

func _next_id() -> int:
	_ids += 1
	return _ids

## For probes (read-only): the live tracers as {id, from, to, width, alpha}; the live spheres (not the
## bullets) as {id, pos, radius} -- each piece's state now.
func beams() -> Array:
	var out: Array = []
	for pc in _live[BOX]:
		var u: float = clampf(float(pc[0]) / float(pc[1]), 0.0, 1.0)
		var s: Vector3 = (pc[6] as Vector3).lerp(pc[7], u)
		var half: Vector3 = (pc[5] as Basis).z * s.z * 0.5
		out.append({"id": pc[14], "from": (pc[3] as Vector3) + half, "to": (pc[3] as Vector3) - half, "width": s.x,
			"alpha": lerpf(pc[11], pc[12], u * u), "color": pc[8]})  # T630: color tells smoke from tracer trails
	return out

func puffs() -> int:
	return _live[SOFT].size()

func spheres() -> Array:
	var out: Array = []
	for pc in _live[SPHERE]:
		var u: float = clampf((float(pc[0]) - float(pc[2])) / float(pc[1]), 0.0, 1.0)
		out.append({"id": pc[14], "pos": (pc[3] as Vector3).lerp(pc[4], u), "radius": (pc[6] as Vector3).lerp(pc[7], u).x})
	return out

func _add(k: int, piece: Array) -> void:
	var live: Array = _live[k]
	if live.size() >= CAP[k]:
		live.pop_front()  # ponytail: O(n) shift at the cap; a ring index if the cap is ever hit often
	live.append(piece)

func _process(delta: float) -> void:
	if not Game.prof_on:  # T165 profiling shim
		_process_impl(delta)
		return
	var t0 := Time.get_ticks_usec()
	_process_impl(delta)
	Game.prof_add("fx", Time.get_ticks_usec() - t0)

func _process_impl(delta: float) -> void:
	_draw_missiles()  # T692
	for k in LAYERS:
		var live: Array = _live[k]
		var mm := _mmi[k].multimesh
		var i := 0
		while i < live.size():
			var pc: Array = live[i]
			pc[0] += delta
			if float(pc[0]) >= float(pc[2]) + float(pc[1]):
				live[i] = live[live.size() - 1]  # swap-remove: order doesn't matter
				live.pop_back()
				continue
			i += 1
		if k == SPHERE:
			var f := 0
			while f < _follow.size():
				if is_instance_valid(_follow[f][0]) and (_follow[f][0] as Node3D).is_inside_tree():
					f += 1
				else:
					_follow[f] = _follow[_follow.size() - 1]
					_follow.pop_back()
			f = 0
			while f < _streak.size():
				var st: Array = _streak[f]
				if is_instance_valid(st[0]) and (st[0] as Node3D).is_inside_tree():
					var at: Vector3 = (st[0] as Node3D).global_position
					if st[1] == Vector3.INF:
						st[1] = at
						st[2] = at
					elif at.distance_squared_to(st[1]) >= TRAIL_SEG_M * TRAIL_SEG_M:
						beam(st[1], at, TRAIL_W, TRAIL_W, TRAIL_COLOR, 0.0, TRAIL_S)  # T568
						st[1] = at
					f += 1
				else:
					_streak[f] = _streak[_streak.size() - 1]
					_streak.pop_back()
		var n := live.size()
		var buf: PackedFloat32Array = _buf[k]
		for j in n:
			var pc: Array = live[j]
			var u: float = clampf((float(pc[0]) - float(pc[2])) / float(pc[1]), 0.0, 1.0)
			var on: bool = float(pc[0]) >= float(pc[2])
			var p: Vector3 = (pc[3] as Vector3).lerp(pc[4], u)
			if float(pc[15]) != 0.0:
				p.y -= float(pc[15]) * u * u  # T523: a spark's arc
			var s: Vector3 = (pc[6] as Vector3).lerp(pc[7], u) if on else Vector3.ZERO
			var bs: Basis = (pc[5] as Basis).scaled_local(s) if k == BOX else Basis.from_scale(s)
			var a: float = lerpf(pc[11], pc[12], u * u if pc[13] else u)
			var c: Color = pc[8]
			var o := j * 16
			buf[o] = bs.x.x; buf[o + 1] = bs.y.x; buf[o + 2] = bs.z.x; buf[o + 3] = p.x
			buf[o + 4] = bs.x.y; buf[o + 5] = bs.y.y; buf[o + 6] = bs.z.y; buf[o + 7] = p.y
			buf[o + 8] = bs.x.z; buf[o + 9] = bs.y.z; buf[o + 10] = bs.z.z; buf[o + 11] = p.z
			buf[o + 12] = c.r
			buf[o + 13] = c.g
			buf[o + 14] = c.b
			buf[o + 15] = a
		if k == SPHERE:
			for fw in _follow:
				if n >= CAP[k]:
					break
				var p: Vector3 = (fw[0] as Node3D).global_position
				var r: float = fw[1]
				var c: Color = fw[2]
				var o := n * 16
				buf[o] = r; buf[o + 1] = 0.0; buf[o + 2] = 0.0; buf[o + 3] = p.x
				buf[o + 4] = 0.0; buf[o + 5] = r; buf[o + 6] = 0.0; buf[o + 7] = p.y
				buf[o + 8] = 0.0; buf[o + 9] = 0.0; buf[o + 10] = r; buf[o + 11] = p.z
				buf[o + 12] = c.r; buf[o + 13] = c.g; buf[o + 14] = c.b; buf[o + 15] = 1.0
				n += 1
			for st in _streak:
				if n >= CAP[k]:
					break
				var sp := _streak_span(st)
				var back: Vector3 = sp[1]
				var bs := Basis.looking_at(-back, Vector3.UP if absf(back.y) < 0.99 else Vector3.RIGHT) \
					.scaled_local(Vector3(STREAK_R, STREAK_R, sp[2]))
				var p: Vector3 = sp[0]
				var o := n * 16
				buf[o] = bs.x.x; buf[o + 1] = bs.y.x; buf[o + 2] = bs.z.x; buf[o + 3] = p.x
				buf[o + 4] = bs.x.y; buf[o + 5] = bs.y.y; buf[o + 6] = bs.z.y; buf[o + 7] = p.y
				buf[o + 8] = bs.x.z; buf[o + 9] = bs.y.z; buf[o + 10] = bs.z.z; buf[o + 11] = p.z
				buf[o + 12] = STREAK_COLOR.r; buf[o + 13] = STREAK_COLOR.g; buf[o + 14] = STREAK_COLOR.b; buf[o + 15] = 1.0
				n += 1
		if n > 0:
			mm.buffer = buf
		_buf[k] = buf
		mm.visible_instance_count = n
