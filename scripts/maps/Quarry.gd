extends MapScene
# T665 (user 2026-12-09, spare-usage plan item 5 -- maps, the pick left to me: "a ~150 m open-pit
# quarry: terraces, gantries, haul trucks. The first small map: every map today is 220-340 m, built
# for 5v5, so 1v1s and the gauntlet spend a lot of time walking."): Quarry. 156 m square: an open pit
# of three benches (3 m each; the banks under 40 deg, walkable everywhere like Caldera's terraces) steps
# down from the rim to a flat pit floor 9 m below. Two conveyor gantries on single legs climb along
# x = 0 from a hopper at each end of the pit floor to a head tower on the north / south rim; haul
# trucks on the benches, excavators on the pit floor, talus at the foot of every bank, safety berms
# along the bench crests, blasted-rock piles, gravel stockpiles (terrain mounds) and containers on the
# rim for cover. Dusty ochre benches, gray rock banks.
# Mirror-symmetric across x = 0: team 0 west, team 1 east; 5 beacons (V18: the center one on the pit
# floor, four on the second bench at the pit's corners), 3 spawns each on the rim. Colliders: boxes
# and the terrain (V59). Everything from fixed data and seed 665: alike on every peer.

const HALF := 78.0
const PIT := Vector2(16.0, 24.0)    # half extents (x, z) of the pit floor's rounded rectangle
const PIT_R := 8.0                  # its corner radius
const FLOOR_Y := -9.0               # the pit floor; the rim is at 0
const RISE := 3.0                   # each bank's rise
const BANKS := [0.0, 16.0, 32.0]    # each bank's middle, meters out from the pit floor's edge
const BANK := 6.0                   # meters a bank's rise spreads over (<= ~37 deg on the 2 m terrain grid)
const BEACONS := [Vector2(0, 0), Vector2(-30.6, -38.6), Vector2(30.6, -38.6), Vector2(-30.6, 38.6), Vector2(30.6, 38.6)]
const SPAWNS := [[Vector2(-66, -20), Vector2(-68, 0), Vector2(-66, 20)],
	[Vector2(66, -20), Vector2(68, 0), Vector2(66, 20)]]
const MOUNDS := [[Vector2(63, 63), 9.0, 4.0], [Vector2(63, -63), 9.0, 4.0],  # gravel stockpiles: [center (x >= 0,
	[Vector2(32, 68), 7.5, 3.2], [Vector2(32, -68), 7.5, 3.2],                # mirrored), radius, height] ~33 deg
	[Vector2(56, 42), 7.0, 3.0], [Vector2(56, -42), 7.0, 3.0]]
const HOPPER_Z := 18.0              # |z| of the hopper at each conveyor's foot (pit floor)
const TOWER_Z := 64.0               # |z| of its head tower (rim)
const DUST := Color("#b08f5a")      # rim and bench tops
const ROAD := Color("#c8ad7d")      # the haul road down the middle of each bench: packed, lighter
const STONE := Color("#6d675f")     # bank faces: gray rock
const FLOOR := Color("#7b6850")     # the pit floor
const SHADES := [0.70, 0.79, 0.88, 0.97]  # the floor grain: lighter than FLOOR_SHADES (dust, not dark stone)

var _taken: Array = []  # Vector3(x, z, r): footprints placed so far (x >= 0 and the x = 0 axis)

func _init() -> void:
	terrain_floor = "rock"  # T709
	solid_floor = "rock"
	center = Vector2.ZERO
	minimap_half = HALF + 4.0

func spawn_points(team: int) -> Array:
	var out: Array = []
	for p in SPAWNS[team]:
		out.append(Vector3(p.x, ground_y(p.x, p.y), p.y))
	return out

func minimap_outline() -> PackedVector2Array:
	return PackedVector2Array([Vector2(-HALF, -HALF), Vector2(HALF, -HALF), Vector2(HALF, HALF), Vector2(-HALF, HALF)])

## Signed distance from the pit floor's rounded rectangle (negative inside it).
static func pit_d(x: float, z: float) -> float:
	var q := Vector2(absf(x), absf(z)) - PIT + Vector2(PIT_R, PIT_R)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - PIT_R

func _rough(x: float, z: float) -> float:
	return 0.3 * sin(x * 0.13 + 0.4) * cos(z * 0.11) + 0.15 * sin(x * 0.29 - z * 0.23)

func ground_y(x: float, z: float) -> float:
	var d := pit_d(x, z)
	var h := FLOOR_Y
	for b in BANKS:
		h += RISE * smoothstep(float(b) - BANK * 0.5, float(b) + BANK * 0.5, d)
	var p := Vector2(absf(x), z)  # mirrored across x = 0
	h += _rough(p.x, z) * smoothstep(float(BANKS[-1]) + 6.0, float(BANKS[-1]) + 12.0, d)
	for m in MOUNDS:
		h += float(m[2]) * smoothstep(float(m[1]), 0.0, p.distance_to(m[0]))
	for s in SPAWNS[1]:
		h = lerpf(h, 0.0, smoothstep(16.0, 10.0, p.distance_to(s)))
	return h

## True when a footprint of radius r around p sits on flat ground: off every bank and stockpile.
func _flat(p: Vector2, r: float) -> bool:
	var d := pit_d(p.x, p.y)
	for b in BANKS:
		if absf(d - float(b)) < BANK * 0.5 + r:
			return false
	for m in MOUNDS:
		if Vector2(absf(p.x), p.y).distance_to(m[0]) < float(m[1]) + r:
			return false
	return true

## Room for a footprint of radius r at p (x >= 0): `gap` m clear of everything placed (a mech walks
## through, or it touches: no wedge-sized slots), its own mirror twin, the beacons, the edge and
## (unless near_spawn) the spawn lines.
func _free(p: Vector2, r: float, gap := 3.5, near_spawn := false) -> bool:
	if p.x < r + gap or absf(p.y) > HALF - 4.0 - r or p.x > HALF - 4.0 - r:
		return false
	for b in BEACONS:
		if p.distance_to(b) < r + 9.0:
			return false
	if not near_spawn and p.x > 58.0 - r and absf(p.y) < 42.0:  # the spawn lines (north-south at x 66-68, +-36 m)
		return false
	for t in _taken:
		if p.distance_to(Vector2(t.x, t.y)) < t.z + r + gap:
			return false
	return true

## A point on the pit's contour d m out from the floor's edge, s m along it from x = 0 at the north
## end (east, then south: the x >= 0 half), and the way it runs there.
static func _contour(d: float, s: float) -> Array:
	var a := PIT.x - PIT_R
	var b := PIT.y - PIT_R
	var r := PIT_R + d
	var arc := PI * 0.5 * r
	if s < a:
		return [Vector2(s, -b - r), Vector2(1, 0)]
	s -= a
	if s < arc:
		var t := -PI * 0.5 + s / r
		return [Vector2(a, -b) + Vector2.from_angle(t) * r, Vector2.from_angle(t + PI * 0.5)]
	s -= arc
	if s < 2.0 * b:
		return [Vector2(a + r, -b + s), Vector2(0, 1)]
	s -= 2.0 * b
	if s < arc:
		var t := s / r
		return [Vector2(a, b) + Vector2.from_angle(t) * r, Vector2.from_angle(t + PI * 0.5)]
	s -= arc
	return [Vector2(a - s, b + r), Vector2(-1, 0)]

static func _contour_len(d: float) -> float:
	return 2.0 * (PIT.x - PIT_R) + 2.0 * (PIT.y - PIT_R) + PI * (PIT_R + d)

func _mat(c: Color, rough := 0.95) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m

## A box you see; `solid` also bumps into it (V59: boxes).
func _box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO, solid := true) -> void:
	var holder: Node3D = StaticBody3D.new() if solid else Node3D.new()
	holder.position = pos
	holder.rotation = rot
	if solid:
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		col.shape = bs
		holder.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	holder.add_child(mi)
	add_child(holder)

## T782: the arena's sky / fog / sun for this map (MapScene.dress: run once the map is in the arena; build() may run
## off the tree on a worker thread)
func dress() -> void:
	_sky()

func build() -> void:
	make_terrain(HALF, 2.0, func(x: float, z: float, y: float) -> Color:
		var d := pit_d(x, z)
		var c: Color = FLOOR if d < 0.0 else DUST
		if d > 0.0 and d < float(BANKS[-1]) + BANK:
			for b in BANKS:  # the haul road down the middle of each bench
				if absf(d - (float(b) + 8.0)) < 2.6:
					c = ROAD
		var face := 0.0
		for b in BANKS:  # bank faces: gray rock, darkest mid-bank
			face = maxf(face, smoothstep(BANK * 0.75, BANK * 0.15, absf(d - float(b))))
		c = c.lerp(STONE, face)
		c = c.darkened(clampf(-y * 0.015, 0.0, 0.14))  # deeper is a little darker: the steps read from afar
		return c, 665, false, SHADES)
	make_boundary(HALF)
	var rng := RandomNumberGenerator.new()
	rng.seed = 665
	var steel := _mat(Color("#6c7277"), 0.7)
	var rust := _mat(Color("#8c4f2f"))
	var yellow := _mat(Color("#d9a21f"), 0.8)
	var dark := _mat(Color("#2b2826"))
	var teal := _mat(Color("#3e6a6c"))
	var rock := _mat(Color("#9c8156"))
	var rock_gray := _mat(Color("#77716a"))
	for dir in [-1.0, 1.0]:
		_gantry(dir, steel, rust, dark)
	# haul trucks on the benches, parked along them (x >= 0, mirrored)
	_truck(Vector2(24.0, 5.0), 0.0, yellow, dark)  # bench 1, east side
	for at in [[8.0, -0.33], [24.0, 0.42]]:  # [bench middle d, angle round the corner from east]
		var p := Vector2(PIT.x - PIT_R, PIT.y - PIT_R) * Vector2(1.0, signf(at[1])) + Vector2.from_angle(at[1] * PI) * (PIT_R + float(at[0]))
		var t := Vector2.from_angle(at[1] * PI + PI * 0.5)
		_truck(p, atan2(t.x, t.y), yellow, dark)
	# containers on the rim: a stack in front of each team's spawn line, singles further out
	_container(Vector2(57.0, 0.0), 0.0, 2, rust, teal)
	for c in [[Vector2(55.0, -31.0), 0.35, 1], [Vector2(55.0, 31.0), -0.35, 1], [Vector2(14.0, 66.0), 1.45, 2], [Vector2(16.0, -62.0), 1.65, 1]]:
		_container(c[0], c[1], c[2], rust, teal)
	# an excavator on each side of the pit floor, digging at the bank; a muck pile across from it
	_excavator(Vector2(7.5, -9.0), PI * 0.5, yellow, dark)
	_pile(Vector2(8.0, 10.0), 2.8, rock, rng)
	# talus: rock fallen to the foot of every bank face, every 9-15 m round the pit
	for b in BANKS:
		var d := float(b) - BANK * 0.5 + 0.8
		var s := rng.randf_range(3.0, 8.0)
		while s < _contour_len(d):
			var p: Vector2 = _contour(d, s)[0]
			var r := rng.randf_range(2.2, 3.0)
			if _free(p, r, 3.0):
				_pile(p, r, rock if rng.randf() < 0.5 else rock_gray, rng)
			s += rng.randf_range(9.0, 15.0)
	# safety berms along each bench's crest: rows of rock with walk-through gaps
	for b in BANKS:
		_berm(float(b) + BANK * 0.5 + 0.9, rock_gray, rng)
	# blasted-rock piles wherever there is room on flat ground (the rim, mostly)
	for k in 120:
		var p := Vector2(rng.randf_range(3.0, HALF - 6.0), rng.randf_range(-HALF + 6.0, HALF - 6.0))
		var r := rng.randf_range(2.0, 3.0)
		if not _flat(p, r * 0.5) or not _free(p, r, 3.5):
			continue
		_pile(p, r, rock if rng.randf() < 0.6 else rock_gray, rng)
	_dust()

## A conveyor from the pit floor to the rim along x = 0 (dir -1 north, +1 south): a hopper on the
## floor, a sloped deck on single legs (no slots between legs to wedge in), a head tower on the rim.
## The deck clears the ground by 6.5 m or more (mechs walk under it); 2 m wide: no navmesh on top.
func _gantry(dir: float, steel: Material, rust: Material, dark: Material) -> void:
	var z0 := HOPPER_Z
	var z1 := TOWER_Z - 2.5
	var y0 := -0.5
	var y1 := 9.5
	_box(Vector3(6.0, 6.3, 6.0), Vector3(0.0, FLOOR_Y + 3.0 - 0.15, z0 * dir), rust)  # hopper, top at -3
	_box(Vector3(2.4, 2.0, 2.4), Vector3(0.0, FLOOR_Y + 6.0 + 1.0, z0 * dir), steel)  # its head frame, top at -1
	_taken.append(Vector3(0.0, z0 * dir, 4.3))
	var g := ground_min(0.0, TOWER_Z * dir, 4.3) - 0.5
	_box(Vector3(6.0, 13.0, 6.0), Vector3(0.0, g + 6.5, TOWER_Z * dir), steel)
	_box(Vector3(7.5, 3.0, 7.5), Vector3(0.0, g + 13.0 + 1.5, TOWER_Z * dir), rust)  # head house
	_taken.append(Vector3(0.0, TOWER_Z * dir, 5.3))
	var run := z1 - z0
	var rise := y1 - y0
	var ang := atan2(rise, run)
	var length := sqrt(run * run + rise * rise)
	var mid := Vector3(0.0, (y0 + y1) * 0.5, (z0 + z1) * 0.5 * dir)
	var rot := Vector3(-dir * ang, 0.0, 0.0)
	var basis := Basis.from_euler(rot)
	_box(Vector3(2.0, 1.0, length), mid, steel, rot)
	_box(Vector3(1.3, 0.12, length), mid + basis * Vector3(0, 0.56, 0), dark, rot, false)  # the belt
	for sx in [-1.0, 1.0]:  # side rails
		_box(Vector3(0.12, 0.7, length), mid + basis * Vector3(sx * 0.94, 0.85, 0), steel, rot, false)
	var z := z0 + 7.0
	while z < z1 - 2.0:
		var top := y0 + (z - z0) / run * rise - 0.5 / cos(ang) + 0.05  # the deck's underside there
		var bottom := ground_min(0.0, z * dir, 0.6) - 0.5
		_box(Vector3(0.9, top - bottom, 0.9), Vector3(0.0, (top + bottom) * 0.5, z * dir), steel)
		_taken.append(Vector3(0.0, z * dir, 0.7))
		z += 7.0

## A big haul truck (x >= 0, mirrored): one box to bump into over the whole truck, and the parts
## you see (local +z = the cab end): wheels, chassis, dump bed, canopy, cab.
func _truck(at: Vector2, yaw: float, yellow: Material, dark: Material) -> void:
	_taken.append(Vector3(at.x, at.y, 6.3))
	for sx in [-1.0, 1.0]:
		var c := Vector2(at.x * sx, at.y)
		var yw: float = yaw * sx
		var g := ground_min(c.x, c.y, 5.6)
		var basis := Basis(Vector3.UP, yw)
		var base := Vector3(c.x, g, c.y)
		var body := StaticBody3D.new()
		body.position = base + Vector3(0, 2.5, 0)
		body.rotation = Vector3(0, yw, 0)
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(6.0, 5.6, 11.0)
		col.shape = bs
		body.add_child(col)
		add_child(body)
		for part in [[Vector3(6.0, 2.6, 7.6), Vector3(0, 3.9, -1.7), yellow],  # dump bed
				[Vector3(6.0, 0.35, 3.0), Vector3(0, 5.025, 3.6), yellow],     # canopy over the cab
				[Vector3(3.2, 1.2, 10.4), Vector3(0, 2.0, 0), dark],           # chassis
				[Vector3(5.6, 0.8, 3.0), Vector3(0, 3.0, 3.6), dark],          # front deck
				[Vector3(2.4, 1.45, 2.4), Vector3(-1.5, 4.125, 3.7), yellow],  # cab
				[Vector3(2.0, 0.8, 0.12), Vector3(-1.5, 4.45, 4.96), dark],    # windshield
				[Vector3(3.0, 1.6, 0.3), Vector3(0, 2.6, 5.35), dark]]:        # grille
			var o: Vector3 = part[1]
			_box(part[0], base + basis * Vector3(o.x * sx, o.y, o.z), part[2], Vector3(0, yw, 0), false)
		# wheels sunk ~0.4 m in the dust (probe floating_parts reads a turned cylinder's bottom face
		# as its side: a corner has to reach under the floor)
		for w in [Vector3(2.3, 1.15, 3.3), Vector3(-2.3, 1.15, 3.3), Vector3(2.3, 1.15, -3.0), Vector3(-2.3, 1.15, -3.0)]:
			var wheel := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 1.6
			cm.bottom_radius = 1.6
			cm.height = 1.3
			cm.radial_segments = 10
			cm.rings = 1
			wheel.mesh = cm
			wheel.material_override = dark
			wheel.position = base + basis * Vector3(w.x * sx, w.y, w.z)
			wheel.rotation = Vector3(0, yw, PI * 0.5)
			add_child(wheel)

## A shipping container (x >= 0, mirrored), `levels` high; the second one turned a little.
func _container(at: Vector2, yaw: float, levels: int, rust: Material, teal: Material) -> void:
	if not _free(at, 3.3, 3.5, true):
		return
	_taken.append(Vector3(at.x, at.y, 3.3))
	var g := ground_min(at.x, at.y, 3.3) - 0.2
	for sx in [-1.0, 1.0]:
		for l in levels:
			var y := g + 1.3 + 2.6 * l
			_box(Vector3(2.44, 2.6, 6.06), Vector3(at.x * sx, y, at.y), rust if l == 0 else teal, Vector3(0, (yaw + 0.1 * l) * sx, 0))

## Safety berm rocks d m out from the pit floor's edge, in rows of 3-5 with 5-8 m gaps (x >= 0, mirrored).
## 1.1 m thick: thinner than the navmesh agent (2 x 0.75 m), so no walkable tops.
func _berm(d: float, mat: Material, rng: RandomNumberGenerator) -> void:
	var length := _contour_len(d)
	var s := rng.randf_range(4.0, 8.0)
	while s < length:
		var n := rng.randi_range(3, 5)
		for i in n:
			var c: Array = _contour(d, s + i * 2.7)
			var p: Vector2 = c[0]
			if p.x < 4.5 or not _free(p, 1.5, 3.0):  # x 4.5: the twins 6 m+ apart round the gantry legs
				continue
			var t: Vector2 = c[1]
			var sz := Vector3(rng.randf_range(2.6, 3.2), rng.randf_range(1.7, 2.4), 1.1)
			var rot := Vector3(rng.randf_range(-0.15, 0.15), atan2(-t.y, t.x) + rng.randf_range(-0.12, 0.12), rng.randf_range(-0.05, 0.05))
			for sx in [-1.0, 1.0]:
				var q := Vector2(p.x * sx, p.y)
				var r2 := Vector3(rot.x, rot.y * sx, rot.z * sx)
				_box(sz, Vector3(q.x, ground_min(q.x, q.y, 1.6) - 0.45 - MapScene.box_low(sz, r2), q.y), mat, r2)
		for i in n:
			var p: Vector2 = _contour(d, s + i * 2.7)[0]
			if p.x >= 2.25:
				_taken.append(Vector3(p.x, p.y, 1.5))
		s += n * 2.7 + rng.randf_range(5.0, 8.0)

## A pile of blasted rock: 4-6 tilted boxes, overlapping (no slots between them), radius ~r.
func _pile(p: Vector2, r: float, mat: Material, rng: RandomNumberGenerator) -> void:
	_taken.append(Vector3(p.x, p.y, r))
	var n := rng.randi_range(4, 6)
	for i in n:
		var o := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.0, r * 0.45)
		var k := 1.0 - o.length() / r * 0.5  # the middle rocks the tallest
		var s := Vector3(rng.randf_range(1.6, 2.6), rng.randf_range(1.9, 3.2) * k, rng.randf_range(1.6, 2.6))
		var rot := Vector3(rng.randf_range(-0.14, 0.14), rng.randf() * PI, rng.randf_range(-0.14, 0.14))
		var q := p + o
		s = _clear_top(s, rot, q, s.x * 0.7)
		for sx in [-1.0, 1.0]:
			var qq := Vector2(q.x * sx, q.y)
			var r2 := Vector3(rot.x, rot.y * sx, rot.z * sx)
			_box(s, Vector3(qq.x, ground_min(qq.x, qq.y, s.x * 0.7) - 0.45 - MapScene.box_low(s, r2), qq.y), mat, r2)

## V55: a rock set 0.45 m into the lowest ground under it, made tall enough that the lowest corner of
## its top stays 0.75 m over the highest ground there -- on a bank its uphill side would otherwise
## leave a 0.37-0.6 m ledge the navmesh climbs (agent_max_climb) and a mech can't (Mech._MAX_STEP).
func _clear_top(s: Vector3, rot: Vector3, at: Vector2, r: float) -> Vector3:
	var lo := ground_min(at.x, at.y, r)
	var hi := ground_y(at.x, at.y)
	for k in 8:
		var d := Vector2.from_angle(k * PI * 0.25) * r
		hi = maxf(hi, ground_y(at.x + d.x, at.y + d.y))
	var b := Basis.from_euler(rot)
	for i in 3:
		var top := INF
		for k in 4:
			top = minf(top, (b * Vector3(s.x * (0.5 if k & 1 else -0.5), s.y * 0.5, s.z * (0.5 if k & 2 else -0.5))).y)
		var short := (hi + 0.75) - (lo - 0.45 - MapScene.box_low(s, rot) + top)
		if short <= 0.0:
			break
		s.y += short + 0.05
	return s

## An excavator (x >= 0, mirrored; local +z = the bucket end): tracks, turntable body, counterweight,
## cab, and the boom, stick and bucket reaching forward -- all boxes you bump into (V59).
func _excavator(at: Vector2, yaw: float, yellow: Material, dark: Material) -> void:
	_taken.append(Vector3(at.x + sin(yaw) * 2.4, at.y + cos(yaw) * 2.4, 6.0))
	var boom_p := deg_to_rad(-40.0)
	var stick_p := deg_to_rad(64.0)
	var boom_end := Vector3(0.7, 2.8, 1.5) + Vector3(0, -sin(boom_p), cos(boom_p)) * 5.0
	var stick_end := boom_end + Vector3(0, -sin(stick_p), cos(stick_p)) * 5.0
	for sx in [-1.0, 1.0]:
		var c := Vector2(at.x * sx, at.y)
		var yw: float = yaw * sx
		var g := ground_min(c.x, c.y, 3.5)
		var basis := Basis(Vector3.UP, yw)
		var base := Vector3(c.x, g, c.y)
		for part in [[Vector3(4.6, 1.4, 5.6), Vector3(0, 0.6, 0), dark, 0.0, true],       # tracks
				[Vector3(3.8, 1.5, 4.2), Vector3(0, 2.05, -0.4), yellow, 0.0, true],       # body
				[Vector3(3.8, 1.0, 1.0), Vector3(0, 2.3, -2.9), dark, 0.0, true],          # counterweight
				[Vector3(1.5, 1.7, 1.8), Vector3(-1.1, 3.65, 0.9), yellow, 0.0, true],     # cab
				[Vector3(1.3, 0.8, 0.1), Vector3(-1.1, 3.9, 1.85), dark, 0.0, false],      # window
				[Vector3(0.9, 0.9, 5.0), (Vector3(0.7, 2.8, 1.5) + boom_end) * 0.5, yellow, boom_p, true],
				[Vector3(0.7, 0.7, 5.0), (boom_end + stick_end) * 0.5, yellow, stick_p, true],
				[Vector3(1.6, 1.5, 1.4), Vector3(0.7, 0.65, stick_end.z + 0.2), dark, 0.0, true]]:  # bucket
			var o: Vector3 = part[1]
			_box(part[0], base + basis * Vector3(o.x * sx, o.y, o.z), part[2], Vector3(part[3], yw, 0), part[4])

func _sky() -> void:
	var env := own_environment()
	if env == null:
		return
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#6d8fb0")
	sm.sky_horizon_color = Color("#d8c8a4")
	sm.sky_curve = 0.18
	sm.ground_horizon_color = Color("#cbb68c")
	sm.ground_bottom_color = Color("#6b5a44")
	sm.sun_angle_max = 8.0
	sm.sun_curve = 0.06
	own_sky(env).sky_material = sm
	env.fog_enabled = true
	env.fog_light_color = Color("#cfbc98")
	env.fog_density = 0.0014
	env.fog_sky_affect = 0.4
	env.ambient_light_color = Color("#d6c3a0")
	env.ambient_light_energy = 0.7
	var sun := get_parent().get_node_or_null("Sun") as DirectionalLight3D
	if sun != null:
		sun.light_color = Color(1.0, 0.92, 0.78)
		var e := deg_to_rad(40.0)  # an afternoon sun from the south-west: the banks shade
		var to_sun := Vector3(-0.6 * cos(e), sin(e), 0.8 * cos(e))
		sun.basis = Basis.looking_at(-to_sun, Vector3.UP)

## Dust drifting over the pit (GRAPHICS > AMBIENT EFFECTS, off headless).
func _dust() -> void:
	if not Game.settings.get("map_effects", true) or DisplayServer.get_name() == "headless":
		return
	var fx := CPUParticles3D.new()
	fx.name = "Dust"
	fx.amount = 90
	fx.lifetime = 10.0
	fx.preprocess = 10.0
	fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fx.emission_box_extents = Vector3(HALF * 0.7, 3.0, HALF * 0.8)
	fx.position.y = -3.0
	fx.direction = Vector3(1, 0.15, 0.3)
	fx.spread = 20.0
	fx.gravity = Vector3.ZERO
	fx.initial_velocity_min = 0.8
	fx.initial_velocity_max = 1.6
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color("#e0cfa8")
	q.material = m
	fx.mesh = q
	add_child(fx)
