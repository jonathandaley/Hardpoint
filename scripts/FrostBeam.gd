class_name FrostBeam
extends "res://scripts/WeaponBase.gd"
# T664 (user 2026-12-09 picked "Frost beam (light + heavy)" from: "Low damage, slows the target while it's
# held on (reuses stomp's slow). Nothing counters very fast lights today except hitscan guns."): a held beam.
# Each fire tick (server) it takes the enemy nearest the aim inside `cone_deg` and `range` with a clear line --
# measured from the gun toward what the camera ray hits (memory: the camera is ~6 m back) -- so a jinking
# light stays in it. What the line from the gun meets first takes `damage` (WeaponBase._hit: a shield soaks
# it); an enemy mech it reaches walks at Mech.FROST_SLOW_K for `slow_s` after (Mech.frost: stomp's slow
# beside it). Nobody in the cone: the beam runs along the aim and hits what it meets (laser-style). REFILLING
# tank. One pale cyan beam per gun while it fires (the laser's path: _rpc_beam_fx through rpc_fx, T462),
# the laser's loop sound pitched up.

@export var cone_deg: float = 5.0  # half-angle
@export var slow_s: float = 0.5    # the slow stays on this long after the beam leaves

const BEAM_HOLD_S := 0.2  # the beam shows this long after the last tick (rides out a lost packet)
const BEAM_W := 0.08      # m: chunky, not a hairline
const BEAM_COLOR := Color(0.72, 0.95, 1.0)
const LOOP_PITCH := 1.5   # the laser's hum, higher and thinner

var _beam_pivot: Node3D
var _beam: MeshInstance3D
var _beam_age := 9.0
var _loop_player: AudioStreamPlayer3D = null

func _ready() -> void:
	super._ready()
	_beam_pivot = Node3D.new()
	add_child(_beam_pivot)
	_beam = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(BEAM_W, BEAM_W, 1.0)
	_beam.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = BEAM_COLOR
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam.set_surface_override_material(0, mat)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.visible = false
	_beam_pivot.add_child(_beam)

func _physics_process_impl(delta: float) -> void:
	super._physics_process_impl(delta)
	if _beam != null and _beam.visible:
		_beam_age += delta
		if _beam_age > BEAM_HOLD_S:
			_beam.visible = false
			if _loop_player != null:
				_loop_player.stop()

func _do_fire() -> void:
	if owner_mech == null:
		return
	var cam := owner_mech.get("camera") as Camera3D
	if cam == null:
		return
	var space := get_world_3d().direct_space_state
	var ex: Array = owner_mech.get_exclude_rids()
	var cam_fwd := -cam.global_transform.basis.z
	var aq := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + cam_fwd * (range + 20.0))
	aq.exclude = ex
	var ah := space.intersect_ray(aq)
	var from := global_position
	var aim: Vector3 = ah.position if not ah.is_empty() else cam.global_position + cam_fwd * (range + 20.0)
	var fwd := (aim - from).normalized()
	# the enemies in the cone, nearest the aim first; the first with a clear line takes the beam
	var cands: Array = []
	var cos_cone := cos(deg_to_rad(cone_deg))
	var own_team: int = owner_mech.get("team")
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == owner_mech or m.get("team") == own_team or m.get("is_dead") or float(m.get("health")) <= 0.0 \
				or m.get("is_stealthy"):  # a cloaked mech isn't sought out (the plain aim can still hit it)
			continue
		var to: Vector3 = (m.call("center_mass") as Vector3) - from
		var d := to.length()
		var dot := to.normalized().dot(fwd) if d > 0.01 else -1.0
		if d <= range and dot >= cos_cone:
			cands.append([dot, m])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var hit := {}
	for c in cands:
		var q := PhysicsRayQueryParameters3D.create(from, c[1].call("center_mass"))
		q.exclude = ex
		var h := space.intersect_ray(q)
		if not h.is_empty() and _owner_of(h.collider) == c[1]:  # its body or its shield: not a wall
			hit = h
			break
	if hit.is_empty():
		var q := PhysicsRayQueryParameters3D.create(from, from + fwd * range)
		q.exclude = ex
		hit = space.intersect_ray(q)
	var end: Vector3 = hit.position if not hit.is_empty() else from + fwd * range
	if not hit.is_empty():
		_hit(hit, damage)
		var body: Object = hit.collider
		# the mech's own body (a shield in the way soaks the slow with the damage)
		if body.is_in_group("mechs") and body.get("team") != own_team and body.has_method("frost"):
			body.call("frost", slow_s)
	_beam_fx(end)
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		rpc_fx(&"_rpc_beam_fx", [end])

static func _owner_of(n: Node) -> Node:
	while n != null and not n.is_in_group("mechs"):
		n = n.get_parent()
	return n

func _beam_fx(end: Vector3) -> void:
	var dist := global_position.distance_to(end)
	if dist < 0.01:
		return
	_beam_pivot.look_at(end, Vector3.UP if absf((end - global_position).y) < 0.99 * dist else Vector3.RIGHT)
	# T296: in the gun's own scale (weapon_scale x body_scale), or the beam stops short / overshoots
	var local := dist / maxf(0.01, _beam_pivot.global_transform.basis.get_scale().z)
	_beam.position = Vector3(0.0, 0.0, -local * 0.5)
	_beam.scale = Vector3(1.0, 1.0, local)
	_beam_age = 0.0
	if not _beam.visible:
		_beam.visible = true
		_start_loop()

@rpc("authority", "unreliable_ordered")
func _rpc_beam_fx(end: Vector3) -> void:
	if not is_inside_tree() or multiplayer.is_server():  # V50 / B130
		return
	_beam_fx(end)

func _start_loop() -> void:
	if not can_process():
		return  # T565: a frozen mech (match over, dead) starts no loop -- it could never stop it
	var stream := SoundManager.get_sfx_stream("laser_loop")
	if stream == null:
		return
	if _loop_player == null:
		_loop_player = AudioStreamPlayer3D.new()
		_loop_player.bus = "SFX"
		_loop_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		_loop_player.unit_size = 10.0
		_loop_player.max_distance = 80.0
		_loop_player.pitch_scale = LOOP_PITCH
		add_child(_loop_player)
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_loop_player.stream = stream
	_loop_player.play()

func damage_text() -> String:
	return "%s a tick  + slows to %d%% speed, %s s after" % [num(damage), roundi(Mech.FROST_SLOW_K * 100.0), num(slow_s)]
