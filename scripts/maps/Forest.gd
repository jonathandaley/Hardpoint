extends MapScene
# T223: forest (user: "Endor"): a giant-redwood forest in that spirit, no Star Wars props.
# ~280 m: gently rolling mossy floor, giant trunks (3-8 m across, 60-90 m tall) under a high
# dark canopy, fallen logs and mossy boulders for cover, ferns, dim green light and fog.
# Point-symmetric (x, z) -> (-x, -z) for fairness: team 0 west, team 1 east; 5 beacons
# (V18), 3 spawns each. Trunks keep >= LANE m apart (and clear of logs, rocks, pads) so a
# mech never wedges between them (T221 checks it).

const HALF := 140.0
const LANE := 9.0          # min gap between obstacles (mechs ~2 m wide, Everest 3)
const BEACONS := [Vector2(0, 0), Vector2(-80, 60), Vector2(80, -60), Vector2(-80, -60), Vector2(80, 60)]
const SPAWNS := [[Vector2(-118, -40), Vector2(-122, 0), Vector2(-118, 40)],
	[Vector2(118, 40), Vector2(122, 0), Vector2(118, -40)]]
const MOSS := Color("#3c5a2c")
const SOIL := Color("#4a3a26")
const BARK := Color("#6a3622")

var _blocked: Array = []  # [Vector2, radius] of everything placed so far

func _init() -> void:
	terrain_floor = "dirt"  # T709
	solid_floor = "rock"
	center = Vector2.ZERO
	minimap_half = HALF + 6.0

func spawn_points(team: int) -> Array:
	var out: Array = []
	for p in SPAWNS[team]:
		out.append(Vector3(p.x, ground_y(p.x, p.y), p.y))
	return out

func minimap_outline() -> PackedVector2Array:
	return PackedVector2Array([Vector2(-HALF, -HALF), Vector2(HALF, -HALF), Vector2(HALF, HALF), Vector2(-HALF, HALF)])

func _rise(x: float, z: float) -> float:
	return 2.5 * sin(x * 0.04 + 0.5) * cos(z * 0.035) + 1.5 * sin(x * 0.09 + z * 0.07)

func ground_y(x: float, z: float) -> float:
	var h := _rise(x, z)
	var p := Vector2(x, z)
	for b in BEACONS:
		h = lerpf(h, _rise(b.x, b.y), smoothstep(14.0, 7.0, p.distance_to(b)))
	for team in SPAWNS:
		for s in team:
			h = lerpf(h, _rise(s.x, s.y), smoothstep(26.0, 18.0, p.distance_to(s)))
	return h

func _mat(c: Color, rough := 0.95) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

func _free(p: Vector2, r: float) -> bool:
	if absf(p.x) > HALF - 8.0 - r or absf(p.y) > HALF - 8.0 - r:
		return false
	for b in BEACONS:
		if p.distance_to(b) < 16.0 + r:
			return false
	for team in SPAWNS:
		for s in team:
			if p.distance_to(s) < 28.0 + r:
				return false
	for o in _blocked:
		if p.distance_to(o[0]) < float(o[1]) + r + LANE:
			return false
	return true

## T782: the arena's sky / fog / sun for this map (MapScene.dress: run once the map is in the arena; build() may run
## off the tree on a worker thread)
func dress() -> void:
	var env := own_environment()
	if env != null:
		env.fog_enabled = true
		env.fog_light_color = Color("#3b4a35")
		env.fog_density = 0.008
		env.ambient_light_color = Color("#7f9a72")
		env.ambient_light_energy = 0.55

func build() -> void:
	make_terrain(HALF, 2.0, func(x: float, z: float, y: float) -> Color:
		return MOSS.lerp(SOIL, clampf(0.5 + 0.5 * sin(x * 0.21) * cos(z * 0.17), 0.0, 1.0) * 0.6).lightened(clampf(y * 0.02, -0.1, 0.1)), 223, true)  # T440: soft floor kept
	make_boundary(HALF)
	var rng := RandomNumberGenerator.new()
	rng.seed = 223
	var bark := _bark_mat()  # T321: streaky pixel bark on the standing trunks
	var log_bark := _mat(BARK)  # fallen logs lie sideways: vertical streaks would run across them
	var moss_rock := _mat(Color("#55644a"))
	var leaf := _mat(Color("#1f3a1c"))
	_leaf_under = _mat(Color("#142616"))  # T442: the canopy's underside
	# giant trunks, placed in symmetric pairs
	for k in 260:
		var p := Vector2(rng.randf_range(-HALF, HALF), rng.randf_range(-HALF, HALF))
		var r := rng.randf_range(1.5, 4.0)
		if not (_free(p, r) and _free(-p, r)):
			continue
		var h := rng.randf_range(60.0, 90.0)
		for q in [p, -p]:
			_blocked.append([q, r])
			_trunk(q, r, h, bark, leaf)
	# fallen logs (cover), symmetric pairs
	for k in 60:
		var p := Vector2(rng.randf_range(-HALF, HALF), rng.randf_range(-HALF, HALF))
		var length := rng.randf_range(12.0, 22.0)
		var r := rng.randf_range(1.0, 1.6)
		if not (_free(p, length * 0.5) and _free(-p, length * 0.5)):
			continue
		var yaw := rng.randf() * PI
		for q in [p, -p]:
			_blocked.append([q, length * 0.5])
			_log(q, length, r, yaw + (PI if q != p else 0.0), log_bark)
	# mossy boulders
	for k in 80:
		var p := Vector2(rng.randf_range(-HALF, HALF), rng.randf_range(-HALF, HALF))
		var s := rng.randf_range(2.0, 4.5)
		if not (_free(p, s) and _free(-p, s)):
			continue
		var yaw := rng.randf() * PI
		for q in [p, -p]:
			_blocked.append([q, s])
			_rock(q, s, yaw, moss_rock)
	# ferns: dressing only (no collision)
	var fern := _mat(Color("#4a6b34"))  # T442: mossier (was #3f7a32, a bright confetti green)
	for k in 500:
		var q := Vector2(rng.randf_range(-HALF + 6, HALF - 6), rng.randf_range(-HALF + 6, HALF - 6))
		var mi := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(rng.randf_range(1.0, 2.2), rng.randf_range(0.5, 1.2), rng.randf_range(1.0, 2.2))
		var yaw := rng.randf() * PI
		# T314: a clearing around each beacon -- a fern on the (now 6 m) capture ring hid it.
		# Skipped after its draws, so every other fern / the layout stays where it was.
		if BEACONS.any(func(b): return q.distance_to(b) < Beacon.CIRCLE_RADIUS + 1.2):
			mi.free()
			continue
		mi.free()
		_fern(q, pm.size, yaw, fern)

# T442 (2026-11-17 survey: ferns were single bright wedges, "confetti"): a fern is 4 fronds -- thin
# upright triangles leaning out from the center -- sized from the old wedge's draws, so the layout
# and every later draw stay where they were. Visual only, merged into one draw (T424).
func _fern(q: Vector2, s: Vector3, yaw: float, mat: Material) -> void:
	for k in 4:
		var mi := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(s.x * 0.5, s.y * 1.6, 0.08)
		mi.mesh = pm
		mi.material_override = mat
		var a := yaw + k * PI * 0.5 + (0.3 if k % 2 else 0.0)
		var rot := Vector3(0.6, a, 0.0)  # lean outward (the top tips toward +z, = out)
		var out := Vector2(sin(a), cos(a)) * s.y * 0.45  # base set out so the fronds part from the center
		var g := ground_min(q.x + out.x, q.y + out.y, pm.size.x * 0.5)
		mi.position = Vector3(q.x + out.x, g - 0.05 - box_low(pm.size, rot), q.y + out.y)
		mi.rotation = rot
		add_child(mi)

var _leaf_under: Material

func _trunk(p: Vector2, r: float, h: float, bark: Material, leaf: Material) -> void:
	var y0 := ground_y(p.x, p.y) - 0.5
	var body := StaticBody3D.new()
	body.position = Vector3(p.x, y0, p.y)
	var col := CollisionShape3D.new()
	# capsules, not cylinders: mechs brushing a CylinderShape3D got stuck on it (T221 found
	# 16 such spots; Godot's cylinder contacts are the unstable ones)
	var cs := CapsuleShape3D.new()
	cs.radius = r
	cs.height = h
	col.shape = cs
	col.position.y = h * 0.5
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r * 0.7
	cm.bottom_radius = r
	# T438 (user 2026-11-17: "trunks extend past the highest leaves"): the drawn trunk stops at
	# the crown's center (it ran to h, 3-11 m above the crown); the collider still reaches h
	cm.height = h * 0.85
	mi.mesh = cm
	mi.material_override = bark
	mi.position.y = h * 0.85 * 0.5
	body.add_child(mi)
	var flare := MeshInstance3D.new()  # root flare (visual; the trunk collider covers its core)
	var fm := CylinderMesh.new()
	# T442: the flare's top ring stuck out past the tapering trunk (a visible seam ring): it now
	# ends just inside the trunk's radius at 3 m, with no cap
	fm.top_radius = r * (1.0 - 0.3 * 3.0 / (h * 0.85)) * 0.98
	fm.cap_top = false
	fm.bottom_radius = r * 1.35
	fm.height = 3.0
	flare.mesh = fm
	flare.material_override = bark
	flare.position.y = 1.5
	body.add_child(flare)
	# canopy far overhead (no collision). T442 (2026-11-17 survey: from below the crowns read as
	# flat green lily pads): a main blob, 3 smaller ones round it at staggered heights, and a
	# darker flattened underside; chunky low-poly spheres (fewer vertices than the old smooth one).
	var turn := fmod(h * 7.3 + r * 3.1, TAU)  # per-tree, no rng draw (the layout stays put)
	_blob(body, r * 3.4, r * 2.6, Vector3(0, h * 0.85, 0), leaf)
	for k in 3:
		var a := turn + k * TAU / 3.0
		_blob(body, r * 2.3, r * 1.8, Vector3(sin(a) * r * 2.4, h * 0.85 + (k - 1) * r * 0.6, cos(a) * r * 2.4), leaf)
	_blob(body, r * 3.6, r * 1.1, Vector3(0, h * 0.85 - r * 1.1, 0), _leaf_under)
	add_child(body)

func _blob(body: Node3D, radius: float, height: float, at: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = height
	sm.radial_segments = 10
	sm.rings = 5
	mi.mesh = sm
	mi.material_override = mat
	mi.position = at
	body.add_child(mi)

func _log(p: Vector2, length: float, r: float, yaw: float, bark: Material) -> void:
	var body := StaticBody3D.new()
	body.position = Vector3(p.x, ground_y(p.x, p.y) + r * 0.6, p.y)
	body.rotation = Vector3(0, yaw, PI * 0.5)
	var col := CollisionShape3D.new()
	var cs := CapsuleShape3D.new()  # see _trunk: no cylinders
	cs.radius = r
	cs.height = length
	col.shape = cs
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = length
	mi.mesh = cm
	mi.material_override = bark
	body.add_child(mi)
	add_child(body)

func _rock(p: Vector2, s: float, yaw: float, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.position = Vector3(p.x, ground_y(p.x, p.y) + s * 0.3, p.y)
	body.rotation = Vector3(0.2, yaw, 0.15)
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(s, s * 0.8, s * 1.2)
	col.shape = bs
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs.size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)

# T321 (HUMAN_FOUND 2026-11-05: Redwood bark "coarsened and made higher contrast ... aligning the
# dark and light parts vertically for a few pixels at a time, not necessarily straight
# up-and-down"): a 16 x 48 texel tile -- each column in vertical runs of 3-9 texels at clearly
# different shades, a run now and then stepping one column sideways -- at 0.15 m per texel,
# world-triplanar so every trunk gets the same coarse grain. Its own RNG: the layout stream is
# untouched. (Having a texture keeps MapScene.add_surface_detail's soft noise off it.)
const BARK_W := 16
const BARK_H := 48
const BARK_TEXEL := 0.15  # T355: user "Reduce to 15cm pixels" (was 0.25)
const BARK_SHADES := [0.5, 0.75, 1.0, 1.25]

static func bark_image() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2321
	var img := Image.create(BARK_W, BARK_H, false, Image.FORMAT_RGB8)
	for x in BARK_W:
		var y := 0
		var phase := rng.randi_range(0, BARK_H - 1)  # each column wraps at its own height: no seam line
		while y < BARK_H:
			var run := rng.randi_range(3, 9)
			var k: float = BARK_SHADES[rng.randi() % BARK_SHADES.size()]
			var step := rng.randi_range(-1, 1) if rng.randf() < 0.25 else 0
			var c := Color(BARK.r * k, BARK.g * k, BARK.b * k).clamp()
			for yy in range(y, mini(y + run, BARK_H)):
				img.set_pixel(posmod(x + (step if yy >= y + run / 2 else 0), BARK_W), (yy + phase) % BARK_H, c)
			y += run
	return img

func _bark_mat() -> StandardMaterial3D:
	var m := _mat(Color.WHITE)
	m.albedo_texture = ImageTexture.create_from_image(FineTexels.refine(bark_image()))
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(1.0 / (BARK_W * BARK_TEXEL), 1.0 / (BARK_H * BARK_TEXEL), 1.0 / (BARK_W * BARK_TEXEL))
	return m

