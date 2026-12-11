class_name MissileLauncher
extends "res://scripts/ProjectileGun.gd"
# Fast-firing projectile with splash damage on impact.

@export var splash_radius: float = 4.0
@export var splash_damage: float = 15.0
var missile_look := true  # T692: its shots (and their ghosts, ProjectileGun) are drawn as missiles

func _do_fire() -> void:
	if owner_mech == null:
		return
	var cam := owner_mech.get("camera") as Camera3D
	if cam == null:
		return
	var cam_fwd := -cam.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var aim_query := PhysicsRayQueryParameters3D.create(
		cam.global_position, cam.global_position + cam_fwd * range)
	aim_query.exclude = owner_mech.get_exclude_rids()
	var aim_result := space.intersect_ray(aim_query)
	var aim_point: Vector3 = aim_result.position if aim_result \
		else cam.global_position + cam_fwd * range
	if (aim_point - global_position).dot(cam_fwd) <= 0.0:
		aim_point = global_position + cam_fwd * range

	var proj := PROJECTILE_SCENE.instantiate() as Projectile
	proj.damage = damage
	proj.speed = projectile_speed
	proj.lifetime = range / projectile_speed
	proj.team = owner_mech.get("team") if owner_mech.get("team") != null else 0
	proj._exclude_rids = owner_mech.get_exclude_rids()
	proj.splash_radius = splash_radius
	proj.splash_damage = splash_damage
	proj.owner_body = owner_mech
	proj.source_weapon = self
	proj.near_miss = near_miss  # T605
	proj.tracer = owner_mech.has_method("tracers_active") and owner_mech.tracers_active()  # T551
	proj.explode = true  # T258
	proj.missile_look = true  # T692
	proj.on_hit = func(body, pos): _emit_hit_if_visible(body, pos, true)
	get_tree().current_scene.add_child(proj)
	proj.global_transform = Transform3D(Basis(), global_position).looking_at(aim_point)
	# T258: clients saw no missiles at all (this override skipped ProjectileGun's ghost send).
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		rpc_fx(&"_rpc_spawn_ghost", [global_position, proj.global_transform.basis,
			proj.speed, proj.lifetime, proj.team, proj.tracer])  # T462, T551

func damage_range() -> Vector2:  # T538: splash alone (a near miss) .. direct + splash
	return Vector2(splash_damage, maxf(damage, splash_damage))  # T562: a direct hit takes no splash

func damage_text() -> String:
	return "%s direct, or %s splash within %s m" % [num(damage), num(splash_damage), num(splash_radius)]
