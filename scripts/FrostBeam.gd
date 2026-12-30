class_name FrostBeam
extends "res://scripts/WeaponBase.gd"
# T664 (user 2026-12-09 picked "Frost beam (light + heavy)" from: "Low damage, slows the target while it's
# held on (reuses stomp's slow). Nothing counters very fast lights today except hitscan guns."): a held beam.
# Each fire tick (server) it takes the enemy nearest the aim inside `cone_deg` and `range` with a clear line --
# measured from the gun toward what the camera ray hits (memory: the camera is ~6 m back) -- so a jinking
# light stays in it. What the line from the gun meets first takes `damage` (WeaponBase._hit: a shield soaks
# it); an enemy mech it reaches walks at Mech.FROST_SLOW_K for `slow_s` after (Mech.frost: stomp's slow
# beside it). Nobody in the cone: the beam runs along the aim and hits what it meets (laser-style). REFILLING
# tank. T682 (user 2026-12-10: "Rime should look more like a foggy spray than a laser, and have a breathy sound
# instead of copying the laser."): RIME -- a spray of pale square mist puffs from the muzzle to what it meets,
# growing and fading as they go (one CPUParticles3D per gun: one draw call while it fires; the laser's path for
# clients: _rpc_beam_fx through rpc_fx, T462), and its own breathy hiss loop (audio/sfx/weapons/rime_loop.ogg,
# tools/audio/rime_hiss.py). T756 (user 2026-12-15: "Rime looks too much like a white inferno. Make it more like
# billowing fog than the current spray, and make the particles smaller."): FOG -- smaller, fainter, churning (spun)
# puffs that slow to a stop at the end (damping: they cover the distance in SPRAY_REACH_S, then hang and lift for the
# rest of their life) instead of streaking the whole way; some stop short, so it fills the column like a bank.

@export var cone_deg: float = 5.0  # half-angle
@export var slow_s: float = 0.5    # T682: the frost holds this long after the spray leaves, then thaws (Mech.FROST_THAW_S)
@export var build_s: float = 1.5   # T682: held this long on a mech, its frost is full

const BEAM_HOLD_S := 0.2  # the spray runs this long after the last tick (rides out a lost packet)
const SPRAY_REACH_S := 0.5  # s the fastest puff takes to slow to a stop at the end
const SPRAY_LIFE := 0.95    # s a puff lives (it hangs at the end for the rest)
const SPRAY_PUFF := 0.07    # m, a puff at the muzzle (x SPRAY_GROW at the end: ~0.3 m; was 0.3 all the way)
const SPRAY_GROW := 4.5
const SPRAY_SLOWEST := 0.6  # the slowest puff's speed / the fastest's: stops at 0.36 of the way
# T824 (user 2026-12-30: "really good at like 5m, but doesn't look like it sprays properly beyond about twice that"): the
# same puffs over 40 m of a 5-degree cone came out as specks 7 m apart. Past FULL_M the column keeps its width there
# and the puffs grow with the distance: as thick a bank, same particles, same one draw.
const SPRAY_SPREAD := 5.0
const SPRAY_FULL_M := 8.0
const SPRAY_FAR_GROW := 3.0  # x a puff at most
const SPRAY_COLOR := Color(0.82, 0.91, 0.98, 0.62)  # T757: thicker (was 0.26)

var _beam_pivot: Node3D   # T682: aimed at the end; the spray follows it
var _spray: CPUParticles3D
var _spray_end := Vector3.ZERO  # where this tick's spray reaches (probe beam_reach)
var _spraying := false
var _beam_age := 9.0
var _loop_player: AudioStreamPlayer3D = null

func _ready() -> void:
	super._ready()
	_beam_pivot = Node3D.new()
	add_child(_beam_pivot)
	_spray = CPUParticles3D.new()
	_spray.top_level = true  # world units: the gun's scale (weapon_scale x body_scale) mustn't stretch the reach
	_spray.emitting = false
	_spray.amount = 320
	_spray.lifetime = SPRAY_LIFE
	_spray.local_coords = false  # puffs stay where they were blown as the mech turns
	_spray.direction = Vector3(0, 0, -1)
	_spray.spread = SPRAY_SPREAD
	_spray.gravity = Vector3(0, 0.5, 0)  # mist lifts a little (damped too, so it rises slowly)
	_spray.angle_min = 0.0
	_spray.angle_max = 360.0
	_spray.angular_velocity_min = -120.0  # the puffs churn
	_spray.angular_velocity_max = 120.0
	var q := QuadMesh.new()
	q.size = Vector2(SPRAY_PUFF, SPRAY_PUFF)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true  # T756: without it a particle billboard drops its scale (T682's grow never showed)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	_spray.mesh = q
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 1.0 / SPRAY_GROW))
	grow.add_point(Vector2(SPRAY_REACH_S / SPRAY_LIFE, 0.85))  # T756: swells as it slows, then billows a little more
	grow.add_point(Vector2(1.0, 1.0))
	_spray.scale_amount_min = SPRAY_GROW * 0.55
	_spray.scale_amount_max = SPRAY_GROW
	_spray.scale_amount_curve = grow
	var g := Gradient.new()
	g.set_color(0, Color(SPRAY_COLOR, 0.0))
	g.set_color(1, Color(SPRAY_COLOR, 0.0))
	g.add_point(0.12, SPRAY_COLOR)  # fades in off the muzzle, out as it hangs
	g.add_point(0.6, SPRAY_COLOR)
	_spray.color_ramp = g
	add_child(_spray)

func _physics_process_impl(delta: float) -> void:
	super._physics_process_impl(delta)
	if _spraying:
		_beam_age += delta
		if _beam_age > BEAM_HOLD_S:
			_spraying = false
			_spray.emitting = false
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
	var from := shot_origin()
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
			body.call("frost", 1.0 / (fire_rate * build_s), slow_s)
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
	var up := Vector3.UP if absf((end - global_position).y) < 0.99 * dist else Vector3.RIGHT
	_beam_pivot.look_at(end, up)
	# T682: the spray from the muzzle, its puffs covering the distance in their life
	_spray.global_transform = Transform3D(Basis.looking_at(end - global_position, up), global_position)
	var v := 2.0 * dist / SPRAY_REACH_S  # decelerating to rest over dist in SPRAY_REACH_S
	_spray.initial_velocity_min = SPRAY_SLOWEST * v
	_spray.initial_velocity_max = v
	_spray.damping_min = v / SPRAY_REACH_S
	_spray.damping_max = v / SPRAY_REACH_S
	var far := maxf(dist / SPRAY_FULL_M, 1.0)
	_spray.spread = SPRAY_SPREAD / far
	_spray.initial_velocity_min = SPRAY_SLOWEST * v / minf(far, 2.5)  # some stop near the gun: no gap at the muzzle
	_spray.scale_amount_max = SPRAY_GROW * minf(far, SPRAY_FAR_GROW)
	_spray.scale_amount_min = 0.55 * _spray.scale_amount_max
	_spray_end = end
	_beam_age = 0.0
	if not _spraying:
		_spraying = true
		_spray.emitting = true
		_start_loop()

## T756: how far the fastest puff gets before it comes to rest (the beam_reach probe): v^2 / 2 damping.
func spray_reach() -> float:
	return _spray.initial_velocity_max * _spray.initial_velocity_max / maxf(2.0 * _spray.damping_max, 0.001)

@rpc("authority", "unreliable_ordered")
func _rpc_beam_fx(end: Vector3) -> void:
	if not is_inside_tree() or multiplayer.is_server():  # V50 / B130
		return
	_beam_fx(end)

func _start_loop() -> void:
	if not can_process():
		return  # T565: a frozen mech (match over, dead) starts no loop -- it could never stop it
	var stream := SoundManager.get_sfx_stream("rime_loop")
	if stream == null:
		return
	if _loop_player == null:
		_loop_player = AudioStreamPlayer3D.new()
		_loop_player.bus = SoundManager.bus_for("rime_loop")  # T762
		_loop_player.volume_db = SoundManager.trim("rime_loop")  # T777
		_loop_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		_loop_player.unit_size = 10.0
		_loop_player.max_distance = 80.0
		add_child(_loop_player)
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_loop_player.stream = stream
	_loop_player.play()

func damage_text() -> String:
	return "%s a tick  + frost builds to %d%% speed in %s s, thaws in %s s" % [num(damage), roundi(Mech.FROST_SLOW_K * 100.0), num(build_s), num(Mech.FROST_THAW_S)]  # T771: 0% -- frozen
