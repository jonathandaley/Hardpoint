extends Node3D
## T829: a material's shader compiles the first time something wearing it is drawn, and what drops in with a match (the
## pod, its trail, the mechs' armor: they're staged, so unseen, till they land) did that mid-fight -- 200-550 ms freezes
## in the first match after an install or a driver update. One small box per look is drawn in front of the camera behind
## the loading screen instead, a new one each frame; the arena holds the screen till this is gone.

const DropPod := preload("res://scripts/DropPod.gd")
const Pickup := preload("res://scripts/Pickup.gd")
const LINGER := 3  # frames after the last one

var _mats: Array[Material] = []
var _box := BoxMesh.new()
var _left := LINGER

func setup(mechs: Array) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # single player is paused for the start pick
	_box.size = Vector3.ONE * 0.05
	var looks := {}
	for m in [DropPod.shell_material(), DropPod.trail_material()]:
		looks[look(m)] = m
	for mech in mechs:
		for mi in mech.find_children("*", "MeshInstance3D", true, false):
			for i in (mi.mesh.get_surface_count() if mi.mesh != null else 0):
				var m: Material = mi.get_active_material(i)
				if m != null and not looks.has(look(m)):
					looks[look(m)] = m
	_mats.assign(looks.values())
	var lamp := OmniLight3D.new()  # a surface a lamp reaches is drawn by another version of its shader
	lamp.omni_range = 0.4
	lamp.light_energy = 0.1
	lamp.position.x = 1.0
	add_child(lamp)
	for k in Pickup.COLORS:
		var p := Pickup.new()
		p.setup(k, 1)
		p.scale = Vector3.ONE * 0.05
		p.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(p)

## Which shader a material makes: its own, or for a standard one every setting that isn't just a number or a picture.
static func look(m: Material) -> String:
	if m is ShaderMaterial:
		return str(m.shader.get_rid()) if m.shader != null else ""
	var out := m.get_class()
	for p in m.get_property_list():
		if p["usage"] & PROPERTY_USAGE_STORAGE and p["type"] in [TYPE_BOOL, TYPE_INT] and p["name"] != "render_priority":
			out += " %d" % int(m.get(p["name"]))
		elif p["type"] == TYPE_OBJECT and String(p["name"]).ends_with("_texture"):
			out += " t" if m.get(p["name"]) != null else " -"
	return out

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return  # nothing is drawn yet; the loading screen gives up waiting by itself
	global_transform = cam.global_transform.translated_local(Vector3(0, 0, -cam.near - 3.0))
	if _mats.is_empty():
		_left -= 1
		if _left < 0:
			queue_free()
		return
	var m: Material = _mats.pop_back()
	for x in [0.0, 1.0]:  # out of the lamp's reach, in it
		var mi := MeshInstance3D.new()
		mi.mesh = _box
		mi.material_override = m
		mi.position.x = x
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
