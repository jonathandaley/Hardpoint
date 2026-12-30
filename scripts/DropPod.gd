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
const FULL_H := 420.0
const SHORT_H := 160.0
const NEAR_SHAKE_M := 40.0
const NEAR_SHAKE := 0.0025   # rad: bystanders, very minor
const RIDER_SHAKE_MIN := 0.025
const RIDER_SHAKE_MAX := 0.07  # rad: its pilot, a lot
# T785 (user 2026-12-16: "Camera shake from drop pod should fall off faster."): the pilot's shake dies in 0.4 s (was 0.8),
# a bystander's fades with distance (squared) to nothing at NEAR_SHAKE_M (was full strength anywhere inside it)
const RIDER_SHAKE_S := 0.4
# T787 (user 2026-12-16: "Seeing all the pods would be cool ... You currently can only see one other"; "make the camera
# transition from pod to mech smoother -- it currently jumps. Also the camera transition from looking at the side of the
# ship to following the pod."): the ride camera hangs behind and above the pod, facing the mech's way at a shallow
# angle -- the team's line of pods beside it, the other team's across the map; near the ground it eases down behind
# the mech, and once in play glides into the mech's own camera (HANDOVER_S). The launch bay view fades into the ride.
const RIDE_BACK := 30.0
const RIDE_UP := 12.0
const RIDE_AHEAD := 40.0
const RIDE_DOWN := 28.0  # T810 (user: "a little more downwards ... I don't need to be able to see the other team's pods"): 30 deg down, was 16 (8 m)
const HANDOVER_S := 0.6
const BAY_FADE_S := 0.35
# HUMAN_FOUND 2026-12: "Drop pods should fade instead of vanishing." -- and at impact the cap is blown off (it lies with
# the petals till they fade) and the fire trail burns out: both were gone in one frame
const REST_S := 2.6  # the open pod lies there this long after control
const FADE_S := 0.6
const TRAIL_END_S := 0.25
const CAP_UP := 11.0   # m/s
const CAP_SIDE := 8.0
# T819 (user 2026-12-30: "make the walls fly apart like the cap does, maybe less vigorously"): each wall hops off its hinge,
# outward, and rolls over once; the one toward the pilot's camera hardly slides
const WALL_UP := 5.0
const WALL_SIDE := 4.0
const WALL_SPIN := 0.65  # rad/s
# T831 (user 2026-12-30: "the drop pod pieces fall naturally, but then freeze. Make them fall like how bullet casings do."):
# Casings' motion: two bounces that keep BOUNCE_KEEP of the fall's speed, sideways speed x0.6 and half the spin at each,
# a short slide, then flat on the ground there
const PIECE_G := 20.0
const BOUNCE_KEEP := 0.45
const SLIDE_S := 0.35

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
var _trail_m: StandardMaterial3D
var _cap_side := Vector3.RIGHT
var _cam: Camera3D
var _overlay: CanvasLayer
var _heat: ColorRect
var _landed := false
var _lost := false  # its mech died on the way down
var _clear_t := 0.0  # it starts to fade then
var _whooshed := false
var _shake := 0.0
var _weight := 0.5  # 0 light .. 1 heavy (max health 175 .. 1000)
var _toward := Vector3.ZERO  # flat, the way the mech faces
var _handover: Camera3D = null
var _ho_t := 0.0
var _ho_from := Transform3D()
var _ho_fov := 70.0

func _init(m: Node3D, drop_s: float, is_full: bool, is_local: bool) -> void:
	mech = m
	secs = drop_s
	full = is_full
	local = is_local
	name = "DropPod_%s" % m.name

func _ready() -> void:
	_land = mech.global_position
	mech.connect("died", _on_mech_died)
	_weight = clampf((float(mech.get("max_health")) - 175.0) / 825.0, 0.0, 1.0)
	# a full drop falls after its pilot's hangar part; that pilot with CINEMATICS off has no hangar, so the fall fills the time
	var no_bay := local and not bool(Game.settings.get("cinematics", true))
	_fall_t0 = LaunchBay.LAUNCH_S if full and not no_bay else 0.0
	_impact_t = maxf(secs - IMPACT_BEFORE_S, _fall_t0 + 0.5)
	_height = FULL_H if full else SHORT_H
	_clear_t = secs + REST_S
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

const PANEL_YAWS := [0.0, PI, -PI * 0.5, PI * 0.5]  # hinge local +x = outward: +x, -x, +z, -z

static func build_pod(parent: Node3D, mat: Material) -> Dictionary:
	var panels: Array = []
	for yaw: float in PANEL_YAWS:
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

static var _speckle_tex: ImageTexture

## White, with an even spread of alphas: raising the scissor threshold takes it away speck by speck.
static func _speckle() -> ImageTexture:
	if _speckle_tex == null:
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()  # cosmetic
		for i in 4096:
			img.set_pixel(i % 64, i / 64, Color(1, 1, 1, rng.randf_range(0.02, 0.98)))
		_speckle_tex = ImageTexture.create_from_image(img)
	return _speckle_tex

static func shell_material() -> StandardMaterial3D:
	var shell_m := StandardMaterial3D.new()
	shell_m.albedo_color = Color(0.4, 0.38, 0.34)
	shell_m.emission_enabled = true
	shell_m.emission = Color(1.0, 0.4, 0.1)
	shell_m.emission_energy_multiplier = 0.0  # heat glow, set per frame
	# the fade is pixels dropping out: still an opaque draw (no blending, no sorting), and set up from the start, so no
	# new shader has to compile mid-fight (ALPHA_HASH does nothing in the Compatibility renderer)
	shell_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	shell_m.alpha_scissor_threshold = 0.0
	shell_m.albedo_texture = _speckle()
	shell_m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	shell_m.uv1_scale = Vector3(1.125, 1.25, 1.0)  # ~0.1 m a speck on a panel
	return shell_m

static func trail_material() -> StandardMaterial3D:
	var trail_m := StandardMaterial3D.new()
	trail_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_m.albedo_color = Color(1.0, 0.55, 0.15, 0.45)
	trail_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return trail_m

func _build_pod() -> void:
	_body = Node3D.new()
	add_child(_body)
	_shell_m = shell_material()
	_pod = build_pod(_body, _shell_m)
	_trail = MeshInstance3D.new()
	var tm := CylinderMesh.new()
	tm.top_radius = 0.1
	tm.bottom_radius = 0.9
	tm.height = 1.0
	tm.radial_segments = 8
	_trail.mesh = tm
	_trail_m = trail_material()
	_trail.material_override = _trail_m
	_body.add_child(_trail)

func _process(delta: float) -> void:
	_t += delta
	_step(_t)

func _step(t: float) -> void:
	# the hangar part (its pilot, full drops): the overlay shows the bay; the pod waits out of sight
	if _overlay != null and _overlay.has_node("DropBayStars"):  # T787: the bay view fades into the ride
		var bay := _overlay.get_node("DropBayStars") as CanvasItem
		bay.modulate.a = 1.0 - smoothstep(_fall_t0 - BAY_FADE_S * 0.6, _fall_t0 + BAY_FADE_S * 0.4, t)  # as it clears the hatch
		bay.visible = bay.modulate.a > 0.0
	_body.visible = t >= _fall_t0 - BAY_FADE_S * 0.6  # T787: in view as the bay fades (still at the top till _fall_t0)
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
	var burn := 1.0 - clampf((t - _impact_t) / TRAIL_END_S, 0.0, 1.0)
	_trail.visible = burn > 0.0 and t >= _fall_t0
	_trail.scale = Vector3(1, maxf(clampf(speed * 0.25, 1.0, 40.0) * burn * burn, 0.01), 1)
	_trail_m.albedo_color.a = 0.45 * burn
	_trail.position = Vector3(0, POD_H + 1.1 + _trail.scale.y * 0.5, 0)
	if not _landed and t >= _impact_t and not _lost:
		_landed = true
		_impact()
	if _landed:  # the shells swing open and the mech is seen inside (still out of play till _rpc_land)
		(_pod["cap"] as Node3D).visible = true
		for piece in _pieces:
			_pose(piece, t - _impact_t)
	if _landed or _lost:
		var gone := clampf((t - _clear_t) / FADE_S, 0.0, 1.0)
		_shell_m.alpha_scissor_threshold = gone
		if _lost:
			_trail_m.albedo_color.a *= 1.0 - gone
		if gone >= 1.0:
			queue_free()
	if _cam != null and is_instance_valid(_cam) and _handover != null:  # T787: gliding into the mech's camera
		_ho_t += get_process_delta_time()
		var e := smoothstep(0.0, 1.0, _ho_t / HANDOVER_S)
		if is_instance_valid(_handover):
			_cam.global_transform = _ho_from.interpolate_with(_handover.global_transform, e)
			_cam.fov = lerpf(_ho_fov, _handover.fov, e)
			# landing in first person: the body goes as this camera reaches the eye, not after it flew through its back
			if _cam.global_position.distance_to(_handover.global_position) < Mech.BODY_HIDE_M and is_instance_valid(mech):
				_cam.set_cull_mask_value(Mech.OWN_BODY_LAYER, _handover.get_cull_mask_value(Mech.OWN_BODY_LAYER))
				mech.set("glide_at_eye", true)
		if _ho_t >= HANDOVER_S or not is_instance_valid(_handover):
			_finish_handover()
	elif _cam != null and is_instance_valid(_cam):
		var p := _body.global_position
		if _toward == Vector3.ZERO:
			_toward = _ride_toward()
		var k := smoothstep(_impact_t - 0.6, _impact_t + 0.15, t)  # the ride's framing -> behind the landed mech
		_cam.global_position = p - _toward * lerpf(RIDE_BACK, 10.0, k) + Vector3.UP * lerpf(RIDE_UP, 6.0, k)
		_cam.look_at((p + _toward * RIDE_AHEAD + Vector3.DOWN * RIDE_DOWN).lerp(p + Vector3.UP * 1.5, k))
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

var _pieces: Array = []  # {node, legs, yaw, spin, half: its half height lying down, reach: middle to edge, wall, roll}

## Where the burst pod's pieces go, planned at the impact: per piece its flight, two bounces and a slide ("legs": start
## time, length s, from, to, the ground's normal at both ends), each landing on the ground really there.
func _throw_pieces() -> void:
	_pieces.clear()
	for i in PANEL_YAWS.size():
		var out := Basis(Vector3.UP, PANEL_YAWS[i]) * Vector3.RIGHT
		var k := 1.0 - 0.85 * clampf(out.dot(_cap_side.cross(Vector3.UP)), 0.0, 1.0)  # toward the camera
		_pieces.append({"node": (_pod["panels"][i] as Node3D).get_child(0), "wall": true, "roll": PI if k > 0.85 else 0.0,
			"yaw": PANEL_YAWS[i], "spin": WALL_SPIN * k * (1.0 if i % 2 == 0 else -1.0), "half": 0.09, "reach": POD_H * 0.5,
			"legs": _legs(_land + out * (POD_W * 0.5 - 0.09) + Vector3.UP * POD_H * 0.5, out * WALL_SIDE * k, WALL_UP * k, 0.09)})
	_pieces.append({"node": _pod["cap"], "wall": false, "roll": 0.0, "yaw": PI * 0.25, "spin": 1.2, "half": 0.55, "reach": POD_W * 0.72,
		"legs": _legs(_land + Vector3.UP * (POD_H + 0.55), _cap_side * CAP_SIDE, CAP_UP, 0.55)})

func _legs(from: Vector3, side: Vector3, up: float, half: float) -> Array:
	var legs: Array = []
	var t := 0.0
	var n := Vector3.UP
	for i in 4:
		var secs_ := SLIDE_S
		var to := from + side * SLIDE_S * 0.5  # the slide: to a stop
		if i < 3:
			var drop := from.y - _land.y - half if i == 0 else 0.0
			secs_ = (up + sqrt(up * up + 2.0 * PIECE_G * maxf(drop, 0.0))) / PIECE_G
			to = from + side * secs_
		var g := _ground(to)
		to = g[0] + g[1] * half
		legs.append({"t": t, "s": secs_, "from": from, "to": to, "n0": n, "n1": g[1], "air": i < 3})
		t += secs_
		up = maxf(PIECE_G * secs_ - up, 0.0) * BOUNCE_KEEP
		side *= 0.6
		from = to
		n = g[1]
	return legs

## The floor at p and its normal, never a mech (Casings, T415); none there: level with the pod.
func _ground(p: Vector3) -> Array:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, _land.y + 3.0, p.z), Vector3(p.x, _land.y - 12.0, p.z))
	var ex: Array = []
	for m in get_tree().get_nodes_in_group("mechs"):
		if m.has_method("get_exclude_rids"):
			ex.append_array(m.get_exclude_rids())
	q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.normal.y < 0.5:
		return [Vector3(p.x, _land.y if hit.is_empty() else hit.position.y, p.z), Vector3.UP]
	return [hit.position, hit.normal]

func _pose(p: Dictionary, t: float) -> void:
	var legs: Array = p["legs"]
	var yaw: float = p["yaw"]
	var i := 0
	while i < 3 and t >= legs[i]["t"] + legs[i]["s"]:
		yaw += p["spin"] * pow(0.5, i) * legs[i]["s"]
		i += 1
	var leg: Dictionary = legs[i]
	var k := clampf((t - leg["t"]) / leg["s"], 0.0, 1.0)
	if not leg["air"]:
		k = 1.0 - (1.0 - k) * (1.0 - k)  # sliding to a stop
	yaw += p["spin"] * pow(0.5, i) * leg["s"] * k * (1.0 if leg["air"] else 0.5)
	var high: float = 0.5 * PIECE_G * leg["s"] * leg["s"] * k * (1.0 - k) if leg["air"] else 0.0
	var b := Basis(Vector3.UP, yaw)
	if p["wall"]:  # falling outward onto its face, rolling about its length on the way
		b *= Basis(Vector3.BACK, -PI * 0.5 * (k if i == 0 else 1.0)) * Basis(Vector3.UP, p["roll"] * (k if i == 0 else 1.0))
	elif i == 0:
		b = Basis(Vector3.RIGHT, TAU * k) * b  # one flip
	if i > 0:  # in a bounce one edge hangs, the other lifts: as far as there's room under it
		b = Basis((Basis(Vector3.UP, yaw) * Vector3.BACK), asin(minf(high / p["reach"], 0.5)) * (0.9 if i == 1 else -0.9)) * b
	b = Basis(Quaternion(Vector3.UP, (leg["n0"] as Vector3).lerp(leg["n1"], k).normalized())) * b
	(p["node"] as Node3D).global_transform = Transform3D(b, (leg["from"] as Vector3).lerp(leg["to"], k) + Vector3.UP * high)

## Its mech died (a self-destruct works on the way down too): the empty pod fades where it is and never lands -- landing
## showed the wreck again -- and its pilot gets the view and the HUD, with the next mech's picker, back at once.
func _on_mech_died() -> void:
	if not _landed:
		_lost = true
		_clear_t = _t
	if local:
		_handover = null
		if is_instance_valid(_cam):
			_cam.queue_free()
		_overlay.queue_free()
		_cam = null
		_heat = null
		_overlay = null
		_hud_shown(true)

func _impact() -> void:
	_cap_side = _ride_toward().cross(Vector3.UP)  # off to the side, out of its pilot's way
	_throw_pieces()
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

## T787: once in play (Arena._rpc_land), the ride camera glides into `cam` (the mech's) over HANDOVER_S, then hands
## over. Shown only if the ride camera is what's on screen; otherwise straight over.
func hand_over(cam: Camera3D) -> void:
	if _cam == null or not is_instance_valid(_cam) or not _cam.current:
		cam.make_current()
		return
	_handover = cam
	_ho_t = 0.0
	_ho_from = _cam.global_transform
	_ho_fov = _cam.fov

func _finish_handover() -> void:
	if is_instance_valid(_handover) and _handover.is_inside_tree():
		_handover.make_current()
	_handover = null
	if is_instance_valid(mech):
		mech.set("glide_at_eye", false)

## The way its mech faces, flat (HUMAN_FOUND 2026-12: "the starting view is not always aligned with how it'll end
## (middle beacon spawn point looking back toward his own side ...)"): toward the map's middle from a home spawn, the
## enemy's base from a beacon (T496) -- the ride looked at the middle from everywhere.
func _ride_toward() -> Vector3:
	var d := -mech.global_basis.z
	d.y = 0.0
	return d.normalized() if d.length() > 0.01 else Vector3.FORWARD

func _exit_tree() -> void:
	if _handover != null:
		_finish_handover()
	if local:
		_hud_shown(true)  # Arena._rpc_land shows it too; this covers a match that ends mid-drop

## How hard its pilot's camera is shaking right now (the probe reads it).
func rider_shake() -> float:
	return _shake

func landed() -> bool:
	return _landed
