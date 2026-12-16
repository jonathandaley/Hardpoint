extends SubViewportContainer
## T753 (user 2026-12-14: "Animate the start of match with a frigate flying through space, the hangar door opening,
## and the mech selector being the visual (basically just changing the background in the mech picker)." + asked:
## respawns show the hangar, no fly-in): a small 3D scene in its own world, drawn at the 640x360 base (chunky, nearest)
## on a transparent background so the starfield shows through.
##   "fly"    -- the frigate cruising past a planet, the camera sweeping from its bow to its flank (the loading screen)
##   "hangar" -- inside its hangar bay looking out of the bay door; `open_door` slides it up (match start), else it is
##               already open (respawns). An iris hatch in the floor (T754 drops pods through it).
##   "drop"   -- T754: the same bay, door open; the pilot's mech stands on the iris hatch, a pod closes round it, the
##               hatch opens and the pod drops through it (DROP_HANGAR_S); `mech_def` / `weapons` pick the mech
## Built from primitives in code -- no outside assets. GRAPHICS > CINEMATICS off: never built (callers check).

const RES := Vector2i(640, 360)
const DOOR_DELAY_S := 0.4
const DOOR_OPEN_S := 1.6
const DOOR_H := 4.2
const HANGAR_LOOK := Vector3(0, 0.9, -9.0)  # low: the bay door sits high in the frame, over the picker's cards

var view := "fly"
var open_door := false
var _vp: SubViewport
var _cam: Camera3D
var _ship: Node3D
var _door: Node3D
var _beacon: OmniLight3D
var _t := 0.0
var mech_def: Resource = null
var weapons: Array = []
var _pod: Node3D        # drop: the pod (two half shells) and the mech inside it, dropped as one
var _shells: Array = []
var _petals: Array = []
var _iris_light: OmniLight3D
const DROP_HANGAR_S := 2.3  # T754: close 0..0.9, hatch 0.9..1.4, drop 1.4..2.3
const IRIS_AT := Vector3(0, 0, 2.0)
const DROP_LOOK := Vector3(0, 0.6, 2.0)

func _init(v := "fly", animate_door := false) -> void:
	view = v
	open_door = animate_door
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
	if view == "hangar" or view == "drop":
		if view == "drop":
			open_door = false  # already open
		_build_hangar()
		if view == "drop":
			_build_drop()
	else:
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

func _build_hangar() -> void:
	var room := Node3D.new()
	room.name = "Hangar"
	_vp.add_child(room)
	var wall := _mat(Color(0.26, 0.28, 0.33))
	var floor_m := _mat(Color(0.2, 0.21, 0.24))
	_box(room, Vector3(14, 0.3, 18), Vector3(0, -0.15, 0), floor_m)        # floor
	_box(room, Vector3(14, 0.3, 18), Vector3(0, 6.15, 0), wall)            # ceiling
	_box(room, Vector3(0.3, 6.3, 18), Vector3(-7.15, 3.0, 0), wall)        # side walls
	_box(room, Vector3(0.3, 6.3, 18), Vector3(7.15, 3.0, 0), wall)
	_box(room, Vector3(14, 6.3, 0.3), Vector3(0, 3.0, 9.15), wall)         # back wall (behind the camera)
	# the bay mouth at -z: a frame round an opening 10 x DOOR_H, the door panel slides up into the roof
	_box(room, Vector3(2.0, 6.3, 0.4), Vector3(-6.0, 3.0, -9.0), wall)
	_box(room, Vector3(2.0, 6.3, 0.4), Vector3(6.0, 3.0, -9.0), wall)
	_box(room, Vector3(14, 6.3 - DOOR_H, 0.4), Vector3(0, DOOR_H + (6.3 - DOOR_H) * 0.5, -9.0), wall)
	_door = Node3D.new()
	_door.name = "BayDoor"
	room.add_child(_door)
	_box(_door, Vector3(10, DOOR_H, 0.3), Vector3(0, DOOR_H * 0.5, -8.9), _mat(Color(0.3, 0.31, 0.35)))
	for i in 5:  # hazard chevrons along its foot
		_box(_door, Vector3(1.0, 0.25, 0.05), Vector3(-4.0 + i * 2.0, 0.3, -8.72), _mat(Color(1.0, 0.8, 0.15), 0.6))
	_door.position.y = DOOR_H if not open_door else 0.0
	# floor dressing: yellow lane lines, the iris hatch (T754), ceiling light strips
	for x in [-3.5, 3.5]:
		_box(room, Vector3(0.18, 0.02, 16), Vector3(x, 0.02, 0), _mat(Color(0.9, 0.75, 0.15), 0.3))
	var iris := MeshInstance3D.new()
	iris.name = "IrisHatch"
	var tm := TorusMesh.new()
	tm.inner_radius = 1.5
	tm.outer_radius = 1.8
	iris.mesh = tm
	iris.material_override = _mat(Color(1.0, 0.55, 0.15), 1.5)
	iris.position = Vector3(0, 0.03, 2.0)
	room.add_child(iris)
	_box(room, Vector3(3.0, 0.04, 3.0), Vector3(0, 0.0, 2.0), _mat(Color(0.14, 0.14, 0.16)))
	for z in [-5.0, 0.0, 5.0]:
		_box(room, Vector3(8, 0.08, 0.3), Vector3(0, 6.0, z), _mat(Color(0.85, 0.9, 1.0), 2.0))
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 5.0, 1.0)
	lamp.omni_range = 16.0
	lamp.light_energy = 1.2
	room.add_child(lamp)
	_beacon = OmniLight3D.new()  # amber warning light while the door moves
	_beacon.position = Vector3(0, 4.6, -7.5)
	_beacon.omni_range = 9.0
	_beacon.light_color = Color(1.0, 0.55, 0.1)
	_beacon.light_energy = 0.0
	room.add_child(_beacon)
	_planet(Vector3(-20, -95, -190), 100.0)  # below the open bay
	_cam.position = Vector3(0, 2.6, 7.5)
	_cam.look_at(HANGAR_LOOK)

## How far open the bay door is, 0..1 (the probe reads it).
func door_open() -> float:
	return _door.position.y / DOOR_H if _door != null else 1.0

func _process(delta: float) -> void:
	_t += delta
	_step(_t)

## T754: the pod on the iris -- two half shells hinged at the base, open, round the pilot's mech; the hatch as four
## petals over the hole.
func _build_drop() -> void:
	var room: Node3D = _vp.get_node("Hangar")
	room.get_node("IrisHatch").visible = true
	_pod = Node3D.new()
	_pod.name = "DropPod"
	_pod.position = IRIS_AT
	room.add_child(_pod)
	if mech_def != null and mech_def.get("scene") != null:
		var m: Node3D = mech_def.scene.instantiate()
		var fit := minf(1.0, 3.2 / maxf(3.0 * float(mech_def.body_scale), 0.1))  # the pod is ~4 m tall
		m.scale = Vector3.ONE * float(mech_def.body_scale) * fit
		MechVisuals.apply(m, mech_def.display_name)
		m.process_mode = Node.PROCESS_MODE_DISABLED  # T641: a prop -- never joins this world's physics
		_pod.add_child(m)
		m.set_physics_process(false)
		m.remove_from_group("mechs")
		MechVisuals.arm_display(m, mech_def, weapons)
		m.rotation_degrees.y = 180.0  # faces the camera
	_shells = [preload("res://scripts/DropPod.gd").build_pod(_pod, _mat(Color(0.42, 0.4, 0.36)))]
	for i in 4:
		var petal := Node3D.new()
		petal.position = IRIS_AT
		petal.rotation.y = i * PI * 0.5
		room.add_child(petal)
		_box(petal, Vector3(1.6, 0.06, 1.6), Vector3(0.8, 0.01, 0.8), _mat(Color(0.16, 0.16, 0.19)))
		_petals.append(petal)
	_iris_light = OmniLight3D.new()
	_iris_light.position = IRIS_AT + Vector3(0, 0.5, 0)
	_iris_light.light_color = Color(1.0, 0.45, 0.1)
	_iris_light.omni_range = 6.0
	_iris_light.light_energy = 0.0
	room.add_child(_iris_light)

func _step(t: float) -> void:
	if view == "drop":
		preload("res://scripts/DropPod.gd").set_open(_shells[0], 1.0 - clampf(t / 0.9, 0.0, 1.0))
		var iris := clampf((t - 0.9) / 0.5, 0.0, 1.0)
		for p in _petals:
			(p as Node3D).get_child(0).position = Vector3(0.8 + iris * 1.2, 0.01, 0.8 + iris * 1.2)
		_iris_light.light_energy = 2.5 * iris
		var fall := maxf(0.0, t - 1.4)
		_pod.position.y = IRIS_AT.y - 9.0 * fall * fall  # g-ish, out of sight under the floor by ~2.3 s
		_cam.position = Vector3(0, 5.0, 8.4)
		_cam.look_at(DROP_LOOK + Vector3(0, 1.2 - minf(fall * 2.0, 1.5), 0))
		return
	if view == "hangar":
		if open_door and _door != null:
			var k := clampf((t - DOOR_DELAY_S) / DOOR_OPEN_S, 0.0, 1.0)
			_door.position.y = DOOR_H * (k * k * (3.0 - 2.0 * k))
			_beacon.light_energy = (1.5 + sin(t * 12.0) * 1.5) if k > 0.0 and k < 1.0 else 0.0
		_cam.position.x = sin(t * 0.25) * 0.4  # a slow sway, the bay isn't a still
		_cam.look_at(HANGAR_LOOK)
		return
	# fly: the ship cruises along -z; the camera starts off its bow and swings out to its flank over ~6 s, then
	# holds there, drifting with it
	_ship.position = Vector3(0, 0, -t * 6.0)
	var k := clampf(t / 6.0, 0.0, 1.0)
	var a := lerpf(-0.35, -1.75, k * k * (3.0 - 2.0 * k))  # radians round the ship, bow -> port flank
	var r := lerpf(26.0, 20.0, k)
	_cam.position = _ship.position + Vector3(sin(a) * r, 3.0 + 4.0 * (1.0 - k), -cos(a) * r)
	_cam.look_at(_ship.position + Vector3(0, 0, -2.0))
