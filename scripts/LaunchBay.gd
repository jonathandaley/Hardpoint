extends SubViewportContainer
## T765 (user 2026-12-15: "Instead of the mech picker overlaying a single bay, make the bay have all five, then
## whichever you pick gets enclosed and dropped. Both of those animations are a bit too long. The picker should look
## like the hangar, just not a repair bay and instead in the side of the frigate."): the squad standing in the
## frigate's launch bay -- the hangar's lineup (HangarBay, launch mode: no repair dressing, a window onto space along
## the back wall whose shutter slides up the first time, a floor hatch under each bay) seen full-screen by the
## hangar's orthographic camera, its five bays at fixed fifths of the width (COLUMN: the picker's cards line up on
## them). `launch(i)`: bay i's pod closes round its mech, the hatch opens and the pod drops (LAUNCH_S).
## Transparent background: the HUD's starfield shows through the window. Built only with GRAPHICS > CINEMATICS on.

const HangarBay := preload("res://scripts/HangarBay.gd")
const DropPod := preload("res://scripts/DropPod.gd")
const MechVisuals := preload("res://scripts/MechVisuals.gd")
const SPACING := 3.0          # HangarBay.SPACING
const VIEW_W := 18.0          # m across the screen: five 3 m bays and 1.5 m either side
const COLUMN := SPACING / VIEW_W  # a bay's share of the screen width
const MARGIN := (VIEW_W - 5.0 * SPACING) * 0.5 / VIEW_W
const MAX_H := 3.55           # Hangar.LINEUP_MAX_H: a taller mech is shrunk to fit under its gantry
const SHUTTER_DELAY_S := 0.3
const SHUTTER_S := 1.2
const CLOSE_S := 0.45
const HATCH_S := 0.25         # T817 (user: "a smidge of lag between the pod shutting and the drop"): open as the pod shuts
const LAUNCH_S := 1.05        # close 0..CLOSE_S, the hatch meanwhile, drop CLOSE_S..1.05 (DropPod waits this long to fall)

var squad: Array = []         # [{mech, weapons}] -- "" mech: an empty bay
var used: Array = []          # slots already spent: empty bays
var open_shutter := false     # slide the window's shutter up (the match's first picker)
var _vp: SubViewport
var _cam: Camera3D
var _cam_home := Vector3.ZERO
var _bay: Node3D
var _mechs: Array = []        # per bay: the display mech or null
var _shutter: Node3D
var _t := 0.0
var _launch_i := -1
var _launch_t := 0.0
var _pod: Dictionary = {}
var _pod_root: Node3D
var _parts: PackedVector2Array = []  # the launching mech's meshes in the pod: how far out each reaches, its lowest point
var _mech_scale := Vector3.ONE
var _hatch: Array = []        # per bay: its four hatch leaves
var _hatch_light: OmniLight3D

func _init(squad_: Array, used_: Array, shutter := false) -> void:
	squad = squad_
	used = used_
	open_shutter = shutter
	name = "LaunchBay"
	process_mode = Node.PROCESS_MODE_ALWAYS  # SP pauses the match under its start pick

## T783 (user 2026-12-16: "Resolution in the new hangar mech picker dropped."): the canvas is 640x360 stretched to the
## window (canvas_items), so a full-rect container rendered its 3D at 640x360. It spans the parent in window pixels
## instead, scaled back down: the bay renders at the window's resolution, like the hangar.
func _fit() -> void:
	if not is_inside_tree():  # the window resized while the arena was leaving
		return
	var k := maxf(get_viewport().get_final_transform().get_scale().x, 1.0)  # window px per canvas unit
	position = Vector2.ZERO  # (it always fills the screen: the picker's backdrop, the pod's overlay)
	scale = Vector2.ONE / k
	size = get_viewport().get_visible_rect().size * k

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	_fit()
	get_viewport().size_changed.connect(_fit)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_DISABLED
	add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.5, 0.6)
	env.ambient_light_energy = 0.35
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	light.light_energy = 0.8
	_vp.add_child(light)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	cam.size = VIEW_W
	_vp.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 4.5, 12.0), Vector3(0.0, 2.2, 0.0))
	_cam = cam
	_cam_home = cam.position
	_bay = HangarBay.new()
	_bay.set("launch", true)
	_bay.name = "HangarBay"
	_vp.add_child(_bay)
	_build_window()
	_build_hatches()
	for i in 5:
		_mechs.append(_place_mech(i))
	# T784 (user 2026-12-16: "Make sure draw calls, etc for all the new stuff is optimized."): the bay's frame stands
	# still once the gantries are set (the shutter, hatch leaves and mechs are left alone: they move or carry scripts)
	MapScene.merge_under(_bay)

func bay_x(i: int) -> float:
	return (float(i) - 2.0) * SPACING

## The back wall's long window onto space (HangarBay launch mode leaves the gap), a planet beyond, its shutter.
func _build_window() -> void:
	var planet := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 30.0
	sm.height = 60.0
	planet.mesh = sm
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.28, 0.5, 0.58)
	pm.emission_enabled = true
	pm.emission = Color(0.1, 0.2, 0.28)
	planet.material_override = pm
	planet.position = Vector3(14.0, -24.0, -60.0)
	_vp.add_child(planet)
	_shutter = Node3D.new()
	_shutter.name = "Shutter"
	_vp.add_child(_shutter)
	var sh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(28.0, HangarBay.WINDOW_H, 0.2)
	sh.mesh = bm
	var shm := StandardMaterial3D.new()
	shm.albedo_color = Color("#1b1e26")
	sh.material_override = shm
	sh.position = Vector3(0.0, HangarBay.WINDOW_Y, -5.0)
	_shutter.add_child(sh)
	_shutter.position.y = 0.0 if open_shutter else HangarBay.WINDOW_H  # up: open

func shutter_open() -> float:
	return clampf(_shutter.position.y / HangarBay.WINDOW_H, 0.0, 1.0)

func _build_hatches() -> void:
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.14, 0.15, 0.18)
	var hole_m := StandardMaterial3D.new()
	hole_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hole_m.albedo_color = Color(0.02, 0.02, 0.03)
	for i in 5:
		var hole := MeshInstance3D.new()  # under the leaves: the shaft the pod drops into
		var hp := PlaneMesh.new()
		hp.size = Vector2(2.4, 2.4)
		hole.mesh = hp
		hole.material_override = hole_m
		hole.position = Vector3(bay_x(i), 0.016, 0.0)
		_vp.add_child(hole)
		var leaves: Array = []
		for k in 4:
			var leaf := Node3D.new()
			leaf.position = Vector3(bay_x(i), 0.0, 0.0)
			leaf.rotation.y = k * PI * 0.5
			_vp.add_child(leaf)
			var mi := MeshInstance3D.new()
			var b := BoxMesh.new()
			b.size = Vector3(1.2, 0.04, 1.2)
			mi.mesh = b
			mi.material_override = dark
			mi.position = Vector3(0.6, 0.03, 0.6)
			leaf.add_child(mi)
			leaves.append(mi)
		_hatch.append(leaves)
	_hatch_light = OmniLight3D.new()
	_hatch_light.light_color = Color(1.0, 0.45, 0.1)
	_hatch_light.omni_range = 4.0
	_hatch_light.light_energy = 0.0
	_vp.add_child(_hatch_light)

func _place_mech(i: int) -> Node3D:
	var sq: Dictionary = squad[i] if i < squad.size() else {}
	var path := String(sq.get("mech", ""))
	if path == "" or (i < used.size() and used[i]):
		_bay.call("set_bay_mech", i, "")
		return null
	var md: Resource = load(path)
	if md == null or md.get("scene") == null:
		_bay.call("set_bay_mech", i, "")
		return null
	var m: Node3D = md.scene.instantiate()
	m.scale = Vector3.ONE * float(md.body_scale)
	MechVisuals.apply(m, md.display_name)
	m.position = Vector3(bay_x(i), 0.0, 0.0)
	m.rotation_degrees.y = 215.0  # Hangar.LINEUP_YAW
	m.process_mode = Node.PROCESS_MODE_DISABLED  # T641: a prop -- never joins this world's physics
	_vp.add_child(m)
	m.set_physics_process(false)
	m.remove_from_group("mechs")
	MechVisuals.arm_display(m, md, sq.get("weapons", []))
	var b: AABB = _bay.call("mech_bounds", m, _bay)
	if b.end.y > MAX_H:
		m.scale *= MAX_H / b.end.y
		b = _bay.call("mech_bounds", m, _bay)
	_bay.call("set_bay_mech", i, String(md.display_name), b)
	return m

## The display mech standing in bay i (null: an empty bay) -- probes read its guns.
func mech_at(i: int) -> Node3D:
	return _mechs[i] if i >= 0 and i < _mechs.size() else null

## The bay whose mech is `mech_path` (first unspent match), -1 if none.
func bay_of(mech_path: String) -> int:
	for i in squad.size():
		if String(squad[i].get("mech", "")) == mech_path and _mechs[i] != null:
			return i
	return -1

## Bay i's pod closes round its mech, its hatch opens, the pod drops (LAUNCH_S).
func launch(i: int) -> void:
	if i < 0 or i >= 5 or _mechs[i] == null:
		return
	_launch_i = i
	_launch_t = 0.0
	_pod_root = Node3D.new()
	_pod_root.name = "Pod"
	_pod_root.position = Vector3(bay_x(i), 0.0, 0.0)
	_vp.add_child(_pod_root)
	var m: Node3D = _mechs[i]
	var b: AABB = _bay.call("mech_bounds", m, _bay)
	_pod_root.scale = Vector3.ONE * clampf(b.end.y / 3.4, 0.8, 1.1)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.4, 0.36)
	_pod = DropPod.build_pod(_pod_root, mat)
	DropPod.set_open(_pod, 1.0)
	m.reparent(_pod_root)  # it drops with the pod
	_mech_scale = m.scale
	_parts.clear()
	var to_pod := _pod_root.global_transform.affine_inverse()
	for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var reach := Vector2(0.0, INF)
		for c in 8:
			var p := to_pod * mi.global_transform * mi.get_aabb().get_endpoint(c)
			reach = Vector2(maxf(reach.x, maxf(absf(p.x), absf(p.z))), minf(reach.y, p.y))
		_parts.append(reach)
	_hatch_light.position = Vector3(bay_x(i), 0.4, 0.0)

## The share of its size at which the mech is inside the pod's four walls, this far open: the wide ones' guns are up to
## 1.6 m wider than the pod a side and stuck out through it (HUMAN_FOUND 2026-12-23: "Mech parts show through the
## folding drop pod in the hangar if they're big mechs."), so the closing walls shrink them.
func _fit_in_pod() -> float:
	var tilt: float = -(_pod["panels"][0] as Node3D).rotation.z
	var room := DropPod.POD_W * 0.5 * cos(tilt) - 0.18  # 0.18: a wall's thickness
	var k := 1.0
	for p in _parts:
		var out := p.x * cos(tilt) - maxf(p.y, 0.5) * sin(tilt)  # (the feet stand on the open walls)
		if out * k > room:
			k = room / out
	return k

func launching() -> bool:
	return _launch_i >= 0

func _process(delta: float) -> void:
	_t += delta
	if open_shutter:
		var k := clampf((_t - SHUTTER_DELAY_S) / SHUTTER_S, 0.0, 1.0)
		_shutter.position.y = HangarBay.WINDOW_H * k * k * (3.0 - 2.0 * k)
	if _launch_i < 0:
		return
	_launch_t += delta
	var t := _launch_t
	DropPod.set_open(_pod, 1.0 - clampf(t / CLOSE_S, 0.0, 1.0))
	var m: Node3D = _mechs[_launch_i]
	m.scale = _mech_scale * _fit_in_pod()
	m.visible = t < CLOSE_S  # shut: nothing to see
	var iris := clampf((t - CLOSE_S + HATCH_S) / HATCH_S, 0.0, 1.0)
	for leaf in _hatch[_launch_i]:
		(leaf as MeshInstance3D).position = Vector3(0.6 + iris * 0.9, 0.03, 0.6 + iris * 0.9)
	_hatch_light.light_energy = 2.5 * iris
	var fall := maxf(0.0, t - CLOSE_S)
	_pod_root.position.y = -14.0 * fall * fall  # under the floor by ~1 s
	# T787 ("the camera transition from looking at the side of the ship to following the pod"): the view closes in on
	# the launching bay and sinks after its pod (DropPod then fades it into the ride)
	var k := smoothstep(0.3, LAUNCH_S, t)
	_cam.size = lerpf(VIEW_W, VIEW_W * 0.4, k)
	_cam.position = _cam_home.lerp(Vector3(bay_x(_launch_i), _cam_home.y, _cam_home.z), k) + Vector3.UP * maxf(_pod_root.position.y, -3.0) * 0.6  # (stops at the floor)
