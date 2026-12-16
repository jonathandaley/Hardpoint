extends SubViewportContainer
## T753 (user 2026-12-14: "Animate the start of match with a frigate flying through space, the hangar door opening,
## and the mech selector being the visual (basically just changing the background in the mech picker)." + asked:
## respawns show the hangar, no fly-in): a small 3D scene in its own world, drawn at the 640x360 base (chunky, nearest)
## on a transparent background so the starfield shows through.
##   "fly"    -- the frigate cruising past a planet, the camera sweeping from its bow to its flank (the loading screen)
##   (T765: the hangar bay and its drop moved to LaunchBay -- the whole squad in a hangar-like launch bay)
## Built from primitives in code -- no outside assets. GRAPHICS > CINEMATICS off: never built (callers check).

const RES := Vector2i(640, 360)
var view := "fly"
var _vp: SubViewport
var _cam: Camera3D
var _ship: Node3D
var _t := 0.0
func _init(v := "fly") -> void:
	view = v
	name = "FrigateView"
	process_mode = Node.PROCESS_MODE_ALWAYS  # SP pauses the match under its start pick

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.size = RES
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.34, 0.42)
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 40, 0)
	sun.light_energy = 1.1
	sun.light_color = Color(1.0, 0.95, 0.85)
	_vp.add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 55.0
	_cam.far = 900.0
	_vp.add_child(_cam)
	_build_fly()
	_step(0.0)

static func _mat(c: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m

func _box(parent: Node3D, size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = at
	parent.add_child(mi)
	return mi

func _planet(at: Vector3, r: float) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 32
	sm.rings = 16
	mi.mesh = sm
	mi.material_override = _mat(Color(0.25, 0.45, 0.55), 0.15)
	mi.position = at
	_vp.add_child(mi)

## The frigate: a long slate hull, a tapered bow, a bridge tower aft, three engines glowing blue, a lit hangar bay
## on its port flank, amber running lamps. Length ~22 m, bow toward -z.
func _frigate() -> Node3D:
	var s := Node3D.new()
	s.name = "Frigate"
	var hull := _mat(Color(0.34, 0.37, 0.42))
	var dark := _mat(Color(0.18, 0.2, 0.24))
	_box(s, Vector3(4.0, 2.4, 16.0), Vector3(0, 0, 0), hull)
	_box(s, Vector3(3.0, 1.8, 4.0), Vector3(0, -0.2, -9.5), hull)          # bow
	_box(s, Vector3(1.8, 1.2, 2.6), Vector3(0, -0.4, -12.2), dark)          # bow tip
	_box(s, Vector3(5.2, 0.5, 10.0), Vector3(0, -0.9, 1.0), dark)           # keel / wings
	_box(s, Vector3(2.0, 1.6, 3.2), Vector3(0, 1.9, 4.6), hull)             # bridge tower
	_box(s, Vector3(2.2, 0.35, 0.6), Vector3(0, 2.2, 3.0), _mat(Color(0.6, 0.85, 1.0), 2.5))  # bridge windows
	_box(s, Vector3(0.12, 0.9, 4.2), Vector3(-2.02, 0.0, -1.0), _mat(Color(1.0, 0.75, 0.3), 2.0))  # hangar bay light
	_box(s, Vector3(0.1, 1.6, 4.0), Vector3(-2.04, 0.0, -1.0), dark)       # bay door
	for x in [-1.3, 0.0, 1.3]:
		var eng := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.55
		cm.bottom_radius = 0.7
		cm.height = 1.6
		eng.mesh = cm
		eng.material_override = dark
		eng.rotation_degrees = Vector3(90, 0, 0)
		eng.position = Vector3(x, -0.1, 8.6)
		s.add_child(eng)
		_box(s, Vector3(0.9, 0.9, 0.1), Vector3(x, -0.1, 9.45), _mat(Color(0.45, 0.7, 1.0), 4.0))
	for z in [-6.0, 0.0, 6.0]:
		_box(s, Vector3(0.25, 0.25, 0.25), Vector3(-2.1, 1.25, z), _mat(Color(1.0, 0.6, 0.15), 3.0))
		_box(s, Vector3(0.25, 0.25, 0.25), Vector3(2.1, 1.25, z), _mat(Color(1.0, 0.6, 0.15), 3.0))
	return s

func _build_fly() -> void:
	_ship = _frigate()
	_vp.add_child(_ship)
	_planet(Vector3(60, -140, -260), 150.0)

func _process(delta: float) -> void:
	_t += delta
	_step(_t)

func _step(t: float) -> void:
	# fly: the ship cruises along -z; the camera starts off its bow and swings out to its flank over ~6 s, then
	# holds there, drifting with it
	_ship.position = Vector3(0, 0, -t * 6.0)
	var k := clampf(t / 6.0, 0.0, 1.0)
	var a := lerpf(-0.35, -1.75, k * k * (3.0 - 2.0 * k))  # radians round the ship, bow -> port flank
	var r := lerpf(26.0, 20.0, k)
	_cam.position = _ship.position + Vector3(sin(a) * r, 3.0 + 4.0 * (1.0 - k), -cos(a) * r)
	_cam.look_at(_ship.position + Vector3(0, 0, -2.0))
