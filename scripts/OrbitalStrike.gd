class_name OrbitalStrike
extends "res://scripts/WeaponBase.gd"
# T522 (user 2026-11-19: "Orbital Strike: replace aerial. Just a transponder. Makes an antenna bloop graphic,
# locks on. Big circle target graphic centered on locked target's position at time of fire, doesn't move.
# 10 seconds later, big boom from above."): needs a lock (as the aerial strike did). Firing marks the
# ground under the locked target -- fixed, shown to everyone as a big ring -- and DELAY_S later the
# strike lands: area damage from full at the center to edge_damage at the rim (server), a beam from
# the sky and an explosion everywhere. Anyone who walks out of the ring in time is safe: the
# counterplay. Bots step out of an enemy ring they stand in (AIInputSource._strike_escape).
# Numbers are mine (calibration knobs): radius 10 m, 350 -> 120, 10 s, reload 18 s.

const DELAY_S := 10.0
const RING_COLOR := Color(1.0, 0.25, 0.15, 0.75)
const BLOOP_COLOR := Color(0.55, 0.9, 1.0)
const WAVES := 3          # T540: radio-wave rings per mark
const WAVE_DOTS := 14     # dots a ring
const WAVE_R := 2.2       # m a ring rolls out
const WAVE_S := 0.5       # s a ring lasts
const WAVE_GAP_S := 0.14  # s between rings
const MAP_LIMIT_M := 10000.0  # T544: a pick further out than this is junk

@export var strike_radius: float = 10.0
@export var edge_damage: float = 120.0  # `damage` is the center hit

## Strikes on their way, every peer: [ground point, radius, seconds left, team, ring node].
static var pending: Array = []

## T541: a PLAYER's orbital fires only at a point picked on the minimap (OrbitalTargeting -> request_strike);
## a bot's strikes its AI target (T547: no lock).
var _aim_at := Vector3.INF  # server: the point a player picked, for the shot being fired
var lobs := true  # T547: AIInputSource fires it without a clear line (it comes from above)

## T547 (user 2026-11-21: "Orbital should no longer lock on"): a bot strikes its AI's target, in range.
func _bot_target() -> Node3D:
	var src: Object = owner_mech.get("_input_source")
	var t = src.get("_target") if src != null else null
	if not is_instance_valid(t) or not (t is Node3D) or t.get("is_dead"):
		return null
	return t if (t as Node3D).global_position.distance_to(global_position) <= range else null

func _player_owned() -> bool:
	return owner_mech != null and int(owner_mech.get("owner_peer_id")) > 0

func ready_to_strike() -> bool:
	return ammo > 0 and not _reloading

func fire() -> void:
	if owner_mech == null:
		return
	if _player_owned():
		if _aim_at == Vector3.INF:
			return  # the trigger opens targeting (OrbitalTargeting); the click fires
	elif _bot_target() == null:
		return
	super.fire()
	_aim_at = Vector3.INF

## The owning player: strike there (the host directly, a client through the server).
func request_strike(p: Vector3) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		_strike_at(p)
	else:
		_rpc_request_strike.rpc_id(1, p)

@rpc("any_peer", "reliable")
func _rpc_request_strike(p: Vector3) -> void:
	if not is_inside_tree() or not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if owner_mech == null or sender != int(owner_mech.get("owner_peer_id")):
		Game.net_refuse(sender, "_rpc_request_strike: not its weapon")
		return
	if not p.is_finite() or absf(p.x) > MAP_LIMIT_M or absf(p.z) > MAP_LIMIT_M:
		return  # V41; T544: no range now, but nothing absurd
	_strike_at(p)

## Server: one strike at `p`, if the weapon is loaded. T544 (user 2026-11-21: "remove the maximum range for
## orbital"): anywhere on the map; `range` is only how far a BOT locks to strike.
func _strike_at(p: Vector3) -> void:
	if owner_mech == null or owner_mech.get("is_dead"):
		return
	_aim_at = Vector3(p.x, (owner_mech as Node3D).global_position.y, p.z)
	fire()
	_aim_at = Vector3.INF

func _do_fire() -> void:
	var at: Vector3
	if _aim_at != Vector3.INF:
		at = _ground_from_above(_aim_at)  # T541: a player's pick, anywhere in range (seen or not)
	else:
		var t := _bot_target()
		if t == null:
			return
		at = _ground_under(t.global_position)
	var team := int(owner_mech.get("team"))
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		_rpc_mark.rpc(at, team)
	_mark(at, team)

@rpc("authority", "reliable")
func _rpc_mark(at: Vector3, team: int) -> void:
	if not is_inside_tree() or multiplayer.is_server():  # a straggler for a weapon already gone does nothing
		return
	_mark(at, team)

## Every peer: the antenna bloop at the weapon, the ring on the ground, the countdown.
func _mark(at: Vector3, team: int) -> void:
	var fx: Node = VFX._fx()
	if fx != null and is_inside_tree():
		# T540 (user 2026-11-20: "the bloop should be a \"radio wave\" not a sphere"): three rings of chunky dots
		# rolling out from the antenna tip, one after another -- the pooled spheres, so still one draw
		var p := global_position + Vector3.UP * 0.6
		for wave_i in WAVES:
			for k in WAVE_DOTS:
				var a := TAU * float(k) / float(WAVE_DOTS)
				var out := Vector3(cos(a), 0.0, sin(a)) * WAVE_R
				fx.sphere(p, p + out, 0.08, 0.04, BLOOP_COLOR, 0.0, 0.0, WAVE_S, WAVE_GAP_S * wave_i)
	var ring := _make_ring(at)
	var entry := [at, strike_radius, DELAY_S, team, ring]
	pending.append(entry)
	_count_down(entry)

func _count_down(entry: Array) -> void:
	var tree := get_tree()
	var scene := tree.current_scene
	while float(entry[2]) > 0.0:
		await tree.process_frame
		if not is_instance_valid(scene) or tree.current_scene != scene:
			pending.erase(entry)
			return  # the match is gone
		entry[2] = float(entry[2]) - get_process_delta_time() if is_inside_tree() else float(entry[2]) - 1.0 / 60.0
		var ring: Node3D = entry[4]
		if is_instance_valid(ring):  # pulses faster as it comes
			var k := 1.0 - float(entry[2]) / DELAY_S
			var s := 1.0 + 0.04 * sin(Time.get_ticks_msec() * 0.001 * (4.0 + 20.0 * k))
			ring.scale = Vector3(s, 1.0, s)  # T586: wide, not up: it stays on the ground
	pending.erase(entry)
	if is_instance_valid(entry[4]):
		(entry[4] as Node).queue_free()
	_land(entry[0], int(entry[3]))

## The strike: the beam and the boom everywhere; the damage on the server.
func _land(at: Vector3, team: int) -> void:
	var fx: Node = VFX._fx()
	if fx != null:
		fx.beam(at + Vector3.UP * 120.0, at, 3.0, 0.2, Color(1.0, 0.9, 0.7), 0.0, 0.5)
		fx.sphere(at, at, 1.0, strike_radius * 0.8, Color(1.0, 0.85, 0.6), 0.0, 0.0, 0.35)
	VFX.death_explosion(at)
	SoundManager.play_sfx("explosion", at)
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	for m in get_tree().get_nodes_in_group("mechs"):
		if not is_instance_valid(m) or m.get("is_dead") or int(m.get("team")) == team:
			continue
		var d: float = (m as Node3D).global_position.distance_to(at)
		if d > strike_radius:
			continue
		m.call("take_damage", lerpf(damage, edge_damage, d / strike_radius), self)
		_emit_hit_if_visible(m, (m as Node3D).global_position)  # T593: the hit marker (+ the owner's peer), like every other weapon

func _ground_from_above(p: Vector3) -> Vector3:  # T541: a minimap pick has no height: the top surface there
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 80.0, p + Vector3.DOWN * 150.0)
	q.exclude = owner_mech.get_exclude_rids() if owner_mech != null else []
	return get_world_3d().direct_space_state.intersect_ray(q).get("position", p)

func _ground_under(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.0, p + Vector3.DOWN * 50.0)
	q.exclude = owner_mech.get_exclude_rids() if owner_mech != null else []
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.get("position", p)

## T586 (HUMAN_FOUND 2026-11-28: "Orbital strike hit indicator should get painted on the ground."): the rings
## (strike radius and half) follow the surface -- one ray down per vertex, once at the mark, RING_LIFT_M over
## whatever is there (slope, step, roof; never a mech) -- and depth-tested like paint. One merged mesh, one draw.
const RING_SEGS := 48
const RING_LIFT_M := 0.15

func _make_ring(at: Vector3) -> Node3D:
	if Game.dedicated:
		return null
	var ex: Array[RID] = []
	for m in get_tree().get_nodes_in_group("mechs"):
		if is_instance_valid(m) and m.has_method("get_exclude_rids"):
			ex.append_array(m.get_exclude_rids())
	var space := get_world_3d().direct_space_state
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in [strike_radius, strike_radius * 0.5]:
		var ring: Array = []  # [inner, outer] per segment, relative to `at`
		for k in RING_SEGS:
			var a := TAU * float(k) / float(RING_SEGS)
			var dir := Vector3(cos(a), 0.0, sin(a))
			var pair: Array = []
			for rad in [r - 0.35, r]:
				var p: Vector3 = at + dir * float(rad)
				var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 8.0, p + Vector3.DOWN * 30.0)
				q.exclude = ex
				pair.append(dir * rad + Vector3.UP * (space.intersect_ray(q).get("position", p).y - at.y + RING_LIFT_M))
			ring.append(pair)
		for k in RING_SEGS:
			var a0: Array = ring[k]
			var a1: Array = ring[(k + 1) % RING_SEGS]
			for v in [a0[0], a1[0], a0[1], a0[1], a1[0], a1[1]]:
				st.add_vertex(v)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = RING_COLOR
	var mi := MeshInstance3D.new()
	mi.name = "Rings"
	mi.mesh = st.commit()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var root := Node3D.new()
	root.add_child(mi)
	get_tree().current_scene.add_child(root)
	root.global_position = at
	return root

func damage_range() -> Vector2:  # T538
	return Vector2(edge_damage, damage)

func damage_text() -> String:
	return "%s at the center -> %s at the rim (r %s m), %d s after the mark" % [num(damage), num(edge_damage),
		num(strike_radius), roundi(DELAY_S)]
