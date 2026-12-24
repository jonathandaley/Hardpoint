extends SubViewportContainer
## T753 (user 2026-12-14: "Animate the start of match with a frigate flying through space, the hangar door opening,
## and the mech selector being the visual (basically just changing the background in the mech picker)." + asked:
## respawns show the hangar, no fly-in): a small 3D scene in its own world, drawn at the 640x360 base (chunky, nearest)
## on a transparent background so the starfield shows through.
##   "fly"    -- the frigate crossing the screen right to left past a planet (the loading screen)
##   (T765: the hangar bay and its drop moved to LaunchBay -- the whole squad in a hangar-like launch bay)
## Built from primitives in code -- no outside assets. GRAPHICS > CINEMATICS off: never built (callers check).

const RES := Vector2i(640, 360)
var view := "fly"
var _vp: SubViewport
var _cam: Camera3D
var _ship: Node3D
var _t := 0.0
# T788 (user 2026-12-16: "The loading screen frigate flyby: the camera zooms in on its flank, then the hangar door opens
# into the mech picker."): zoom_in() -- the camera closes on the bay door (ZOOM_S), its two leaves slide apart (OPEN_S);
# LoadingScreen fades out over the opening, onto the picker (the bay inside).
const ZOOM_S := 0.7
const OPEN_S := 0.45
const DOOR_AT := Vector3(-2.06, 0.0, -1.0)  # the bay door's middle on the port flank, ship space
const CAM_HOME := Vector3(-40.0, -4.0, 0.0)
var _zoom_t := -1.0
var _pass := 0.0  # crossings done
var _leaves: Array[Node3D] = []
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
	sun.rotation_degrees = Vector3(-30, -110, 0)  # T782: on the flank the camera sees, a little from ahead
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
		_box(s, Vector3(0.5, 0.5, 5.0), Vector3(x, -0.1, 12.0), _mat(Color(0.25, 0.5, 1.0), 1.6))  # T782: the plume
	for z in [-6.0, 0.0, 6.0]:
		_box(s, Vector3(0.25, 0.25, 0.25), Vector3(-2.1, 1.25, z), _mat(Color(1.0, 0.6, 0.15), 3.0))
		_box(s, Vector3(0.25, 0.25, 0.25), Vector3(2.1, 1.25, z), _mat(Color(1.0, 0.6, 0.15), 3.0))
	return s

func _build_fly() -> void:
	_ship = _merged(_frigate())  # T784: ~25 boxes -> one mesh per material (6 draws)
	_vp.add_child(_ship)
	var dark := _mat(Color(0.18, 0.2, 0.24))
	for side in [-1.0, 1.0]:  # T788: the bay door, two leaves (opened by zoom_in)
		_leaves.append(_box(_ship, Vector3(0.1, 1.6, 2.0), DOOR_AT + Vector3(0.0, 0.0, side), dark))
	_planet(Vector3(320, -230, -60), 220.0)  # T782: its limb across the lower frame

## T784 (user 2026-12-16: "Make sure draw calls, etc for all the new stuff is optimized."): the ship's parts folded
## into one MeshInstance3D surface per distinct material (same color + glow = one).
func _merged(src: Node3D) -> Node3D:
	var by := {}  # material key -> [SurfaceTool, material]
	for mi in src.get_children():
		var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
		var key := "%s/%s" % [m.albedo_color, m.emission_energy_multiplier if m.emission_enabled else 0.0]
		if not by.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			by[key] = [st, m]
		(by[key][0] as SurfaceTool).append_from((mi as MeshInstance3D).mesh, 0, (mi as Node3D).transform)
	var am := ArrayMesh.new()
	for key in by:
		(by[key][0] as SurfaceTool).commit(am)
		am.surface_set_material(am.get_surface_count() - 1, by[key][1])
	var out := MeshInstance3D.new()
	out.name = src.name
	out.mesh = am
	src.free()
	return out

func _process(delta: float) -> void:
	_t += delta
	if _zoom_t >= 0.0:
		_zoom_t += delta
	_step(_t)

func zoom_in() -> void:
	_zoom_t = 0.0

## How far the door is open, 0..1.
func door_open() -> float:
	return smoothstep(ZOOM_S, ZOOM_S + OPEN_S, _zoom_t) if _zoom_t >= 0.0 else 0.0

## T782 (user 2026-12-16: "The ship should fly from right to left instead of rotating."): a still camera off the port
## flank (the lit hangar bay toward it); the ship crosses right to left, bow first, with a slow swell in its flight,
## and comes round again every CROSS_S.
const CROSS_S := 7.0
const CROSS_M := 90.0  # its travel each pass (the frame spans ~60 m at the ship)

func _step(t: float) -> void:
	if _zoom_t < 0.0:
		_pass = floorf(t / CROSS_S)
	var u := t / CROSS_S - _pass  # zooming in, it flies on: starting its next pass then threw the camera 85 m
	_ship.position = Vector3(0, 0.8 * sin(t * 0.9), lerpf(CROSS_M * 0.5, -CROSS_M * 0.5, u))
	_ship.rotation = Vector3(0.03 * sin(t * 0.9 + 0.6), 0.0, 0.04 * sin(t * 0.7))
	var k := smoothstep(0.0, ZOOM_S, _zoom_t) if _zoom_t >= 0.0 else 0.0
	var door := _ship.to_global(DOOR_AT)
	_cam.position = CAM_HOME.lerp(door + Vector3(-2.8, 0.0, 0.0), k)  # the door and its frame fill the view
	_cam.look_at(Vector3(0, 2.0, 0).lerp(door, k))
	var o := door_open()
	for i in _leaves.size():
		_leaves[i].position.z = DOOR_AT.z + (-1.0 if i == 0 else 1.0) * (1.0 + 2.0 * o)
