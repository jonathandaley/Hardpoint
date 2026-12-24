class_name Shotgun
extends "res://scripts/WeaponBase.gd"
# Fires pellet_count projectiles per shot with random spread.
# Damage falls off linearly from damage_close (point-blank) to damage_far (max range).

const PROJECTILE_SCENE := preload("res://scenes/weapons/ProjectileGrey.tscn")
# T330: one pellet in SMOKE_EVERY trails smoke -- 25 trails per heavy blast were most of the
# nodes behind the three-shotgun lag; a fifth still reads as a smoky blast.
const SMOKE_EVERY := 5

@export var pellet_count: int = 8
@export var spread_angle: float = 5.0   # half-cone degrees per pellet
@export var damage_close: float = 18.0  # per pellet at range = 0
@export var damage_far: float = 3.0     # per pellet at range = max
@export var projectile_speed: float = 50.0

func _do_fire() -> void:
	if owner_mech == null:
		return
	var cam := owner_mech.get("camera") as Camera3D
	if cam == null:
		return
	var cam_fwd := -cam.global_transform.basis.z
	var ex: Array = owner_mech.get_exclude_rids()
	var t_val: int = owner_mech.get("team") if owner_mech.get("team") != null else 0
	var dc := damage_close
	var df := damage_far
	var r := range

	# One center raycast to find aim distance, so pellets converge on the crosshair target.
	var space := get_world_3d().direct_space_state
	var center_query := PhysicsRayQueryParameters3D.create(
		cam.global_position, cam.global_position + cam_fwd * r)
	center_query.exclude = ex
	var center_result := space.intersect_ray(center_query)
	var aim_dist: float = cam.global_position.distance_to(center_result.position) \
		if center_result else r

	var from := shot_origin()
	var ghost_aims: Array = []  # audit #15: pellet aim points for the client ghost broadcast
	for _i in pellet_count:
		var pellet_fwd := cam_fwd
		if spread_angle > 0.0:
			var perp := Vector3(Game.rng.randf_range(-1.0, 1.0), Game.rng.randf_range(-1.0, 1.0), Game.rng.randf_range(-1.0, 1.0))
			perp = perp - cam_fwd * perp.dot(cam_fwd)
			if perp.length_squared() > 0.0001:
				var radius := tan(deg_to_rad(spread_angle)) * sqrt(Game.rng.randf())
				pellet_fwd = (cam_fwd + perp.normalized() * radius).normalized()

		var aim_point := cam.global_position + pellet_fwd * aim_dist
		var proj := PROJECTILE_SCENE.instantiate() as Projectile
		proj.speed = projectile_speed
		proj.lifetime = range / projectile_speed
		proj.damage = dc
		proj.team = t_val
		proj._exclude_rids = ex
		proj.source_weapon = self
		proj.near_miss = near_miss  # T605
		proj.damage_override = func(dist: float) -> float:
			return lerpf(dc, df, clampf(dist / r, 0.0, 1.0))
		proj.on_hit = func(body, pos): _emit_hit_if_visible(body, pos, true)
		proj.smoke_trail = proj.smoke_trail and _i % SMOKE_EVERY == 0  # T330
		get_tree().current_scene.add_child(proj)
		proj.global_transform = Transform3D(Basis(), from).looking_at(aim_point)
		ghost_aims.append(aim_point)
	VFX.casing(self, true)  # T263: one shell per blast, not per pellet
	# Audit #15: pellets were server-only; remote peers saw nothing. One RPC per
	# shot carrying every pellet's aim point; clients spawn visual-only ghosts.
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		rpc_fx(&"_rpc_pellet_ghosts", [ghost_aims])  # T462

@rpc("authority", "unreliable")
func _rpc_pellet_ghosts(aim_points: Array) -> void:
	if not is_inside_tree() or multiplayer.is_server() or owner_mech == null:  # V50 / B130: a straggler for a node already out of the tree
		return
	VFX.casing(self, true)  # T263
	var from := shot_origin()
	for i in aim_points.size():
		var ap = aim_points[i]
		var ghost := PROJECTILE_SCENE.instantiate() as Projectile
		ghost.is_ghost = true
		ghost.smoke_trail = ghost.smoke_trail and i % SMOKE_EVERY == 0  # T330
		ghost.speed = projectile_speed
		ghost.lifetime = range / projectile_speed
		ghost._exclude_rids = owner_mech.get_exclude_rids()
		get_tree().current_scene.add_child(ghost)
		ghost.global_transform = Transform3D(Basis(), from).looking_at(ap)

func damage_range() -> Vector2:  # T538: every pellet hits, far (max range) to point blank
	return Vector2(damage_far, damage_close) * pellet_count

func damage_text() -> String:
	return "%s - %s  (%d pellets, %s - %s each, close -> far)" % [num(damage_close * pellet_count),
		num(damage_far * pellet_count), pellet_count, num(damage_close), num(damage_far)]
