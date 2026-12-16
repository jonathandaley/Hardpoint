class_name ArcWeapon
extends "res://scripts/WeaponBase.gd"
# Continuous homing beam aimed at locked_target. Damage ticks at fire_rate.
# Beam pivot child rotates each tick to track target in global space.

# T412 (HUMAN_FOUND: "Arc weapon should increase damage as range decreases. Current damage is good
# for reasonably long range."): `damage` from FAR_FRAC of the range out; up to CLOSE_MULT x at CLOSE_M
# and closer, linear between. max_damage lets the server's per-hit check (Mech.request_damage) pass it.
const CLOSE_MULT := 2.5   # calibration knob
const CLOSE_M := 10.0
const FAR_FRAC := 0.6
var max_damage: float:
	get: return damage * CLOSE_MULT

func damage_at(dist: float) -> float:
	var far := range * FAR_FRAC
	return damage * lerpf(CLOSE_MULT, 1.0, clampf((dist - CLOSE_M) / maxf(far - CLOSE_M, 0.01), 0.0, 1.0))

var _beam_pivot: Node3D = null
var _beam_mesh: MeshInstance3D = null
var _loop_player: AudioStreamPlayer3D = null

func _ready() -> void:
	super._ready()
	_beam_pivot = Node3D.new()
	add_child(_beam_pivot)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.0, 1.0, 0.88)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(0.0, 1.0, 0.88)
	mat.emission_energy_multiplier = 5.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.mesh = ImmediateMesh.new()  # T259: the bolt, rebuilt every frame it shows
	# B112: the color lives on the mesh surface -- Mech's shield flash sets and then nulls
	# material_override on every torso mesh, which left a material_override bolt gray.
	_bolt_mat = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_pivot.add_child(mi)
	_beam_mesh = mi
	_beam_mesh.visible = false

# T247 (HUMAN_FOUND_ISSUES 2026-11-05: "beam visible even when not firing"): the beam shows
# only while _do_fire keeps refreshing it. The explicit hides missed releases -- the RMB
# ("fire selected weapon") release never reaches on_fire_release, nor does a slot toggle or
# death mid-beam -- and on a client a late unreliable _rpc_beam_fx could land after the
# reliable hide. Fire rate 10/s refreshes every 0.1 s; BEAM_HOLD_S rides out a lost packet.
const BEAM_HOLD_S := 0.35
var _beam_age := 0.0

func _physics_process_impl(delta: float) -> void:
	super._physics_process_impl(delta)
	if _beam_mesh != null and _beam_mesh.visible:
		_beam_age += delta
		if _beam_age > BEAM_HOLD_S:
			_hide_beam()

# T259 (HUMAN_FOUND_ISSUES 2026-11-05 "lightning arc (continuous)"): the beam is a jagged
# bolt, pinned at the muzzle and the target and kinked most mid-way, re-drawn every frame
# while it shows; two crossed ribbons so it reads from any side without billboarding.
const BOLT_SEGS := 10
const BOLT_JITTER := 0.3  # m, widest sideways kink
const BOLT_WIDTH := 0.07
static var _bolt_rng := RandomNumberGenerator.new()  # cosmetic; keeps the global RNG untouched
var _beam_len := 1.0
var _bolt_mat: StandardMaterial3D = null
var _bolt_points := PackedVector3Array()

func _process(_delta: float) -> void:
	if _beam_mesh != null and _beam_mesh.visible:
		_redraw_bolt()

func _redraw_bolt() -> void:
	# T296: the bolt lives under the gun, whose scale (weapon_scale x body_scale: 0.75 Seeker ..
	# 1.25 Everest) stretched it -- 5 m short of a target 20 m off, or 5 m through it
	var local_len := _beam_len / maxf(0.01, _beam_pivot.global_transform.basis.get_scale().z)
	_bolt_points.resize(BOLT_SEGS + 1)
	for i in BOLT_SEGS + 1:
		var f := float(i) / BOLT_SEGS
		var j := BOLT_JITTER * sin(PI * f)
		_bolt_points[i] = Vector3(_bolt_rng.randf_range(-j, j), _bolt_rng.randf_range(-j, j), -local_len * f)
	var im := _beam_mesh.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _bolt_mat)
	for side: Vector3 in [Vector3(BOLT_WIDTH * 0.5, 0, 0), Vector3(0, BOLT_WIDTH * 0.5, 0)]:
		for i in BOLT_SEGS:
			var a := _bolt_points[i]
			var b := _bolt_points[i + 1]
			for v: Vector3 in [a - side, a + side, b + side, a - side, b + side, b - side]:
				im.surface_add_vertex(v)
	im.surface_end()

func fire() -> void:
	if owner_mech == null or owner_mech.get("locked_target") == null:
		_hide_beam()
		return
	# T273 (HUMAN_FOUND 2026-11-05: "Arc weapon should be unable to fire until it's within
	# range"): out of range nothing is spent -- no cooldown, ammo, beam or sound.
	var t := owner_mech.get("locked_target") as Node3D
	if not is_instance_valid(t) or global_position.distance_to(t.global_position) > range:
		_hide_beam()
		return
	if max_ammo >= 0 and ammo <= 0:
		_hide_beam()
	super.fire()

func on_fire_release() -> void:
	_hide_beam()

func _hide_beam() -> void:
	# Audit #15: replicate the off-transition (guarded: _hide_beam is called
	# every no-lock tick; only broadcast when the beam was actually showing).
	if _beam_mesh.visible and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_hide_beam.rpc()
	_beam_mesh.visible = false
	if _loop_player != null and _loop_player.playing:
		_loop_player.stop()

@rpc("authority", "reliable")
func _rpc_hide_beam() -> void:
	if not is_inside_tree() or multiplayer.is_server():  # V50 / B130: a straggler for a node already out of the tree
		return
	_hide_beam()

func _do_fire() -> void:
	if owner_mech == null:
		return
	var target := owner_mech.get("locked_target") as Node3D
	if not is_instance_valid(target):
		return
	if global_position.distance_to(target.global_position) > range:
		_hide_beam()
		return

	var target_pos: Vector3 = target.call("center_mass") if target.has_method("center_mass") else target.global_position + Vector3(0, 1.0, 0)  # T319

	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, target_pos)
	# T299 (user 2026-11-06: "make sure arc hits the mech that it's locked onto, not the first in its
	# path"): other mechs (and their shields) don't block the bolt; walls and the target's own shield do.
	var ex: Array = owner_mech.get_exclude_rids()
	for m in get_tree().get_nodes_in_group("mechs"):
		if m != target and m != owner_mech and m.has_method("get_exclude_rids"):
			ex.append_array(m.get_exclude_rids())
	query.exclude = ex
	var result := space.intersect_ray(query)
	if result:
		_hit(result, damage_at(global_position.distance_to(result.position)))  # T412

	if result:  # T299: the bolt ends on the target's hull (or the wall / shield in the way), not inside it
		target_pos = result.position
	_beam_fx(target_pos)
	# Audit #15: beam + loop audio were server-only; remote peers saw nothing.
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		rpc_fx(&"_rpc_beam_fx", [target_pos])  # T462

func _beam_fx(target_pos: Vector3) -> void:
	var dist := maxf(0.01, global_position.distance_to(target_pos))
	_beam_pivot.look_at(target_pos, Vector3.UP)
	_beam_len = dist
	_beam_age = 0.0  # T247
	var was_visible := _beam_mesh.visible
	_beam_mesh.visible = true
	if not was_visible:
		_start_arc_loop()

@rpc("authority", "unreliable_ordered")
func _rpc_beam_fx(target_pos: Vector3) -> void:
	if not is_inside_tree() or multiplayer.is_server():  # V50 / B130: a straggler for a node already out of the tree
		return
	_beam_fx(target_pos)

func _start_arc_loop() -> void:
	if not can_process():
		return  # T565: a frozen mech (match over, dead) starts no loop -- it could never stop it
	var stream := SoundManager.get_sfx_stream("arc_loop")
	if stream == null:
		return
	if _loop_player == null:
		_loop_player = AudioStreamPlayer3D.new()
		_loop_player.bus = SoundManager.bus_for("arc_loop")  # T762
		_loop_player.volume_db = SoundManager.trim("arc_loop")  # T777
		_loop_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		_loop_player.unit_size = 10.0
		_loop_player.max_distance = 80.0
		add_child(_loop_player)
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_loop_player.stream = stream
	_loop_player.play()

func damage_range() -> Vector2:  # T538
	return Vector2(damage, max_damage)

func damage_text() -> String:
	return "%s - %s a tick  (%s within %d m, %s from %d m)" % [num(damage), num(max_damage), num(max_damage),
		roundi(CLOSE_M), num(damage), roundi(range * FAR_FRAC)]
