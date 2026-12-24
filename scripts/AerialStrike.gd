class_name AerialStrike
extends "res://scripts/WeaponBase.gd"
# One fire command launches a quick burst of homing rockets that scatter onto target.

const HOMING_SCENE := preload("res://scenes/weapons/HomingProjectile.tscn")

@export var projectile_speed: float = 22.0
@export var arc_time: float = 1.8
@export var arc_up_blend: float = 0.92
@export var turn_rate: float = 2.8
@export var splash_radius: float = 8.0
@export var splash_damage: float = 1.6
@export var burst_count: int = 20
@export var burst_interval: float = 0.06
@export var jitter_radius: float = 5.0

var _last_rocket: Node3D = null

func fire() -> void:
	if owner_mech == null or owner_mech.get("locked_target") == null:
		return
	super.fire()

func _do_fire() -> void:
	_fire_burst()

func _fire_burst() -> void:
	var lock_target := owner_mech.get("locked_target") as Node3D
	for i in burst_count:
		if not is_instance_valid(self) or not is_inside_tree():
			return
		if not is_instance_valid(lock_target):
			break
		if not Game.mp_live and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
			return  # V52 (T396): the match stopped streaming mid-burst; clients are leaving the Arena
		_spawn_rocket(lock_target)
		await get_tree().create_timer(burst_interval).timeout

func _spawn_rocket(lock_target: Node3D) -> void:
	var jitter := Vector3(
		Game.rng.randf_range(-jitter_radius, jitter_radius),
		0.0,
		Game.rng.randf_range(-jitter_radius, jitter_radius))

	var proj := HOMING_SCENE.instantiate() as Node3D
	proj.damage = damage
	proj.speed = projectile_speed
	# T339: the climb (arc_time) and the turn back down cost flight time: range / speed alone
	# expired missiles short of targets they had locked inside their range
	proj.lifetime = range / projectile_speed + 2.0 * arc_time
	proj.team = owner_mech.get("team") if owner_mech.get("team") != null else 0
	proj._exclude_rids = owner_mech.get_exclude_rids()
	proj.target = lock_target
	proj.target_offset = jitter
	proj.owner_body = owner_mech
	proj.source_weapon = self
	proj.near_miss = near_miss  # T605
	proj.arc_time = arc_time
	proj.arc_up_blend = arc_up_blend
	proj.turn_rate = turn_rate
	proj.splash_radius = splash_radius
	proj.splash_damage = splash_damage
	proj.on_hit = func(body, pos): _emit_hit_if_visible(body, pos, true)

	get_tree().current_scene.add_child(proj)
	_last_rocket = proj  # T521: Swarm arms its split on it
	var from := shot_origin()
	proj.global_transform = Transform3D(Basis(), from).looking_at(from - global_transform.basis.z)
	# Audit #20: rockets were invisible to clients (same family as #15); ghost
	# broadcast mirrors RocketLauncher's NodePath pattern (audit #8).
	var target_path: NodePath = lock_target.get_path() if is_instance_valid(lock_target) else NodePath("")
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_spawn_ghost.rpc(from, proj.global_transform.basis,
			proj.speed, proj.lifetime, proj.team, arc_time, arc_up_blend, turn_rate,
			jitter, target_path)

## T521: Swarm's split rockets send their ghosts through here (the RPC lives in this file).
func _send_ghost(pos: Vector3, basis: Basis, speed: float, lifetime: float, team: int,
		p_arc_time: float, p_arc_up: float, p_turn: float, p_jitter: Vector3, target_path: NodePath) -> void:
	_rpc_spawn_ghost.rpc(pos, basis, speed, lifetime, team, p_arc_time, p_arc_up, p_turn, p_jitter, target_path)

@rpc("authority", "reliable")
func _rpc_spawn_ghost(pos: Vector3, basis: Basis, speed: float, lifetime: float, team: int,
		p_arc_time: float, p_arc_up: float, p_turn: float, p_jitter: Vector3,
		target_path: NodePath) -> void:
	if not is_inside_tree() or multiplayer.is_server():  # V50 / B130: a straggler for a node already out of the tree
		return
	var ghost := HOMING_SCENE.instantiate() as HomingProjectile
	ghost.is_ghost = true
	ghost._exclude_rids = owner_mech.get_exclude_rids() if owner_mech != null else []  # T333: steers like the real one
	ghost.speed = speed
	ghost.lifetime = lifetime
	ghost.team = team
	ghost.near_miss = near_miss  # ends on what the real one hits
	ghost.arc_time = p_arc_time
	ghost.arc_up_blend = p_arc_up
	ghost.turn_rate = p_turn
	ghost.target_offset = p_jitter
	if not target_path.is_empty():
		ghost.target = get_node_or_null(target_path) as Node3D
	get_tree().current_scene.add_child(ghost)
	ghost.global_transform = Transform3D(basis, pos)

func damage_range() -> Vector2:  # T538: one missile's splash .. the whole salvo landing
	return Vector2(splash_damage, maxf(damage, splash_damage) * burst_count)  # T562: a direct hit takes no splash

func damage_text() -> String:
	return "salvo of %d, each %s direct or %s splash within %s m: up to %s" % [burst_count, num(damage),
		num(splash_damage), num(splash_radius), num(maxf(damage, splash_damage) * burst_count)]
