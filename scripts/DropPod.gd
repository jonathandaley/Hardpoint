extends Node3D
## T754 (user 2026-12-14: "Upon spawning, an animation of the mech getting closed into a pod, dropping out a retina
## door in the floor, then camera switches to riding the mech down through the atmosphere and impacting into the
## ground, pod splitting open, with sound pitch and camera shake proportional to mech health. The shake can be a lot
## for the person, but any around should only get very minor version." + asked: full sequence at match start, a short
## drop on respawns, never skippable; others see a pod with a fire trail streak down, land with a tiny shake nearby,
## split open; no impact damage).
## The visual of one mech's drop, on every peer but a dedicated server; the gameplay (staged till the server's
## _rpc_land) is Arena's. `secs` is the whole drop: full = DROP_HANGAR_S in the frigate (its pilot only) then the fall;
## the pod lands IMPACT_BEFORE_S before the end and bursts open at once (T755, user: "Time from impact to control
## should be very short ... make sure the pod breaks quickly").
## `local`: its pilot's own drop -- the hangar overlay, then a camera riding the pod with heat streaks, a big shake.
## Heavier mechs (max health) land deeper and harder: pitch and shake scale with it.

const LaunchBay := preload("res://scripts/LaunchBay.gd")
const IMPACT_BEFORE_S := 0.25  # impact -> control
const BURST_S := 0.15  # the panels slam open
const FULL_H := 420.0
const SHORT_H := 160.0
const NEAR_SHAKE_M := 40.0
const NEAR_SHAKE := 0.0025   # rad: bystanders, very minor
const RIDER_SHAKE_MIN := 0.025
const RIDER_SHAKE_MAX := 0.07  # rad: its pilot, a lot
# T785 (user 2026-12-16: "Camera shake from drop pod should fall off faster."): the pilot's shake dies in 0.4 s (was 0.8),
# a bystander's fades with distance (squared) to nothing at NEAR_SHAKE_M (was full strength anywhere inside it)
const RIDER_SHAKE_S := 0.4

var mech: Node3D
var secs := 3.0
var full := false
var local := false
var _t := 0.0
var _land := Vector3.ZERO
var _fall_t0 := 0.0
var _impact_t := 2.0
var _height := SHORT_H
var _body: Node3D
var _trail: MeshInstance3D
var _pod: Dictionary = {}
var _shell_m: StandardMaterial3D
var _cam: Camera3D
var _overlay: CanvasLayer
var _heat: ColorRect
var _landed := false
var _whooshed := false
var _shake := 0.0
var _weight := 0.5  # 0 light .. 1 heavy (max health 175 .. 1000)

func _init(m: Node3D, drop_s: float, is_full: bool, is_local: bool) -> void:
	mech = m
	secs = drop_s
	full = is_full
	local = is_local
	name = "DropPod_%s" % m.name

func _ready() -> void:
	_land = mech.global_position
	_weight = clampf((float(mech.get("max_health")) - 175.0) / 825.0, 0.0, 1.0)
	# a full drop falls after its pilot's hangar part; that pilot with CINEMATICS off has no hangar, so the fall fills the time
	var no_bay := local and not bool(Game.settings.get("cinematics", true))
	_fall_t0 = LaunchBay.LAUNCH_S if full and not no_bay else 0.0
	_impact_t = maxf(secs - IMPACT_BEFORE_S, _fall_t0 + 0.5)
	_height = FULL_H if full else SHORT_H
	_build_pod()
	if local:
		_cam = Camera3D.new()
		_cam.far = 900.0
		_cam.fov = 70.0
		add_child(_cam)
		_overlay = CanvasLayer.new()
		_overlay.layer = 40
		add_child(_overlay)
		_heat = ColorRect.new()
		_heat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_heat.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_heat.material = ShaderMaterial.new()
		(_heat.material as ShaderMaterial).shader = preload("res://shaders/reentry.gdshader")
		_overlay.add_child(_heat)
		if full and bool(Game.settings.get("cinematics", true)):
			# T765 (user: "whichever you pick gets enclosed and dropped"): the squad's launch bay, its pod going
			var bay := _launch_bay()
			bay.name = "DropBay"
			var stars := ColorRect.new()
			stars.name = "DropBayStars"
			stars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			stars.material = ShaderMaterial.new()
			(stars.material as ShaderMaterial).shader = preload("res://shaders/starfield.gdshader")
			stars.add_child(bay)
			_overlay.add_child(stars)
	_step(0.0)
	if local and _cam != null:
		_cam.make_current()
		_hud_shown(false)

## T765: the launch bay with its pilot's squad (the HUD's picker args), the slot it picked (or the first with this
## mech) launching; without a squad, this mech alone in the middle bay.
func _launch_bay() -> Control:
	var sp = mech.get_meta("spawn", [])  # [mech_def path, weapon paths] (T206)
	var path := String(sp[0]) if sp is Array and not sp.is_empty() else ""
	var hud = get_parent().get("hud") if get_parent() != null else null
	var args = hud.get("_squad_args") if hud != null else null
	var squad: Array = []
	var used: Array = []
	var slot := -1
	if args is Array and args.size() >= 2:
		squad = args[0]
		used = (args[1] as Array).duplicate()
		var picked := int(hud.get("_picked_slot"))
		if picked >= 0 and picked < squad.size() and String(squad[picked].get("mech", "")) == path:
			slot = picked
		else:
			for i in squad.size():
				if String(squad[i].get("mech", "")) == path:
					slot = i
					break
		if slot >= 0 and slot < used.size():
			used[slot] = false
	if slot < 0:
		squad = [{}, {}, {"mech": path, "weapons": Array(sp[1]) if sp is Array and sp.size() > 1 else []}, {}, {}]
		used = []
		slot = 2
	var bay := LaunchBay.new(squad, used, false)
	bay.ready.connect(func(): bay.call("launch", slot), CONNECT_ONE_SHOT)
	return bay

## The pod: four panels hinged at the base round a 2.4 m square, a squat cap on top; `set_open` swings the panels
## out like petals (0 closed .. 1 open) and drops the cap. Shared with the launch bay (LaunchBay).
const POD_W := 2.4
const POD_H := 4.0
const OPEN_RAD := 1.35  # petals stay tilted up a little: never buried on a slope

static func build_pod(parent: Node3D, mat: Material) -> Dictionary:
	var panels: Array = []
	for yaw in [0.0, PI, -PI * 0.5, PI * 0.5]:  # hinge local +x = outward: +x, -x, +z, -z
		var hinge := Node3D.new()
		hinge.rotation.y = yaw
		hinge.position = Basis(Vector3.UP, yaw) * Vector3(POD_W * 0.5, 0.0, 0.0)
		parent.add_child(hinge)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.18, POD_H, POD_W)
		mi.mesh = bm
		mi.material_override = mat
		mi.position = Vector3(-0.09, POD_H * 0.5, 0.0)
		hinge.add_child(mi)
		panels.append(hinge)
	var cap := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.25
	cm.bottom_radius = POD_W * 0.72
	cm.height = 1.1
	cm.radial_segments = 4
	cap.mesh = cm
	cap.material_override = mat
	cap.rotation.y = PI * 0.25
	cap.position = Vector3(0, POD_H + 0.55, 0)
	parent.add_child(cap)
	return {"panels": panels, "cap": cap}

static func set_open(pod: Dictionary, k: float) -> void:
	var e := k * k * (3.0 - 2.0 * k)
	for h in pod["panels"]:
		(h as Node3D).rotation.z = -OPEN_RAD * e
	(pod["cap"] as Node3D).visible = k <= 0.01

func _build_pod() -> void:
	_body = Node3D.new()
	add_child(_body)
	var shell_m := StandardMaterial3D.new()
	shell_m.albedo_color = Color(0.4, 0.38, 0.34)
	shell_m.emission_enabled = true
	shell_m.emission = Color(1.0, 0.4, 0.1)
	shell_m.emission_energy_multiplier = 0.0  # heat glow, set per frame
	_shell_m = shell_m
	_pod = build_pod(_body, shell_m)
	_trail = MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.1
	tm.bottom_radius = 0.9
	tm.height = 1.0
	tm.radial_segments = 8
	_trail.mesh = tm
	var trail_m := StandardMaterial3D.new()
	trail_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_m.albedo_color = Color(1.0, 0.55, 0.15, 0.45)
	trail_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail.material_override = trail_m
	_body.add_child(_trail)

func _process(delta: float) -> void:
	_t += delta
	_step(_t)

func _step(t: float) -> void:
	# the hangar part (its pilot, full drops): the overlay shows the bay; the pod waits out of sight
	if _overlay != null and _overlay.has_node("DropBayStars"):
		var bay_on := t < _fall_t0
		_overlay.get_node("DropBayStars").visible = bay_on
	_body.visible = t >= _fall_t0
	if not _whooshed and t >= _fall_t0:
		_whooshed = true  # the descent rumble, deeper for a heavier mech
		SoundManager.play_sfx("eject_whoosh", _land, false, lerpf(0.9, 0.55, _weight), -4.0)
	if is_instance_valid(mech) and not _landed:  # T766 ("Pod fragments move with the mech."): fixed once down
		_land = mech.global_position  # a staged mech still settles onto the ground under it
	var u := clampf((t - _fall_t0) / maxf(_impact_t - _fall_t0, 0.01), 0.0, 1.0)
	var y := _height * (1.0 - u) * (1.0 - 0.35 * u)  # quick from the start, still fast at the ground
	_body.global_position = _land + Vector3(0, y, 0)
	var speed := absf(_height * (1.35 - 0.7 * u)) / maxf(_impact_t - _fall_t0, 0.01)  # m/s, -dy/dt
	var heat := clampf(1.0 - absf(u - 0.45) * 2.0, 0.0, 1.0) if u < 1.0 else 0.0
	_shell_m.emission_energy_multiplier = heat * 1.2
	_trail.visible = u < 1.0 and t >= _fall_t0
	_trail.scale = Vector3(1, clampf(speed * 0.25, 1.0, 40.0), 1)
	_trail.position = Vector3(0, POD_H + 1.1 + _trail.scale.y * 0.5, 0)
	if not _landed and t >= _impact_t:
		_landed = true
		_impact()
	if _landed:  # the shells swing open and the mech is seen inside (still out of play till _rpc_land)
		set_open(_pod, clampf((t - _impact_t) / BURST_S, 0.0, 1.0))
		if t > secs + 1.5:
			queue_free()
	if _cam != null and is_instance_valid(_cam):
		var p := _body.global_position
		var back := Vector3(0, 11.0, 6.0) if not _landed else Vector3(0, 7.0, 10.0)
		_cam.global_position = p + back
		_cam.look_at(p + (Vector3(0, -40.0, -6.0) if not _landed else Vector3(0, 1.5, 0)))
		var s := _shake
		if not _landed and u > 0.0:
			s = maxf(s, 0.004 + 0.01 * heat)  # the ride rattles, hardest in the hot middle
		if s > 0.0 and bool(Game.settings.get("camera_shake", true)):
			_cam.rotation += Vector3(randf_range(-s, s), randf_range(-s, s), randf_range(-s, s) * 0.5)
		_shake = maxf(0.0, _shake - get_process_delta_time() * (RIDER_SHAKE_MAX / RIDER_SHAKE_S))
	if _heat != null:
		(_heat.material as ShaderMaterial).set_shader_parameter("heat", heat if t >= _fall_t0 else 0.0)
		if _cam != null and is_instance_valid(_cam) and _cam.is_inside_tree():  # T781: the streaks flow from where it falls
			var ahead := _cam.global_position + Vector3.DOWN * 500.0
			if not _cam.is_position_behind(ahead):
				(_heat.material as ShaderMaterial).set_shader_parameter("focus",
					_cam.unproject_position(ahead) / _cam.get_viewport().get_visible_rect().size)

func _impact() -> void:
	mech.visible = true  # seen in the opening pod; still staged (no collision, not a target) till _rpc_land
	SoundManager.play_sfx("pod_land", _land, false, lerpf(1.25, 0.65, _weight), 2.0)
	if local:
		_shake = lerpf(RIDER_SHAKE_MIN, RIDER_SHAKE_MAX, _weight)
		if mech.has_method("apply_camera_shake"):
			mech.apply_camera_shake(_shake, RIDER_SHAKE_S)  # control comes back mid-shake: it carries on in the mech's own camera
		return
	var arena := get_parent()
	var me = arena.get("player_mech") if arena != null else null
	if me is Node3D and is_instance_valid(me) and not me.get("is_dead") and me != mech \
			and (me as Node3D).global_position.distance_to(_land) < NEAR_SHAKE_M and me.has_method("apply_camera_shake"):
		var near := 1.0 - (me as Node3D).global_position.distance_to(_land) / NEAR_SHAKE_M
		me.apply_camera_shake(NEAR_SHAKE * lerpf(0.6, 1.0, _weight) * near * near, 0.35)

func _hud_shown(on: bool) -> void:
	var hud = get_parent().get("hud") if get_parent() != null else null
	if hud is CanvasLayer and is_instance_valid(hud):
		(hud as CanvasLayer).visible = on

func _exit_tree() -> void:
	if local:
		_hud_shown(true)  # Arena._rpc_land shows it too; this covers a match that ends mid-drop

## How hard its pilot's camera is shaking right now (the probe reads it).
func rider_shake() -> float:
	return _shake

func landed() -> bool:
	return _landed
