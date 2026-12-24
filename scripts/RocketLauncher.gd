class_name RocketLauncher
extends "res://scripts/WeaponBase.gd"
# Single-shot homing rocket. Requires target lock. Arcs up then descends onto target.

const HOMING_SCENE := preload("res://scenes/weapons/HomingProjectile.tscn")

@export var projectile_speed: float = 18.0
@export var arc_time: float = 0.8
@export var arc_up_blend: float = 0.65
@export var turn_rate: float = 2.1

func fire() -> void:
	if owner_mech == null or owner_mech.get("locked_target") == null:
		return
	super.fire()

func _do_fire() -> void:
	var lock_target := owner_mech.get("locked_target") as Node3D

	var proj := HOMING_SCENE.instantiate() as Node3D
	proj.damage = damage
	proj.speed = projectile_speed
	# T339: the climb (arc_time) and the turn back down cost flight time: range / speed alone
	# expired missiles short of targets they had locked inside their range
	proj.lifetime = range / projectile_speed + 2.0 * arc_time
	proj.team = owner_mech.get("team") if owner_mech.get("team") != null else 0
	proj._exclude_rids = owner_mech.get_exclude_rids()
	proj.target = lock_target
	proj.owner_body = owner_mech
	proj.source_weapon = self
	proj.near_miss = near_miss  # T605
	proj.arc_time = arc_time
	proj.arc_up_blend = arc_up_blend
	proj.turn_rate = turn_rate
	proj.on_hit = func(body, pos): _emit_hit_if_visible(body, pos, true)

	get_tree().current_scene.add_child(proj)
	var from := shot_origin()
	proj.global_transform = Transform3D(Basis(), from).looking_at(from - global_transform.basis.z)

	# T100: broadcast ghost to clients when server in MP.
	var target_path: NodePath = lock_target.get_path() if is_instance_valid(lock_target) else NodePath("")
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_spawn_ghost.rpc(from, proj.global_transform.basis,
			proj.speed, proj.lifetime, proj.team, arc_time, arc_up_blend, turn_rate, target_path)

@rpc("authority", "reliable")
func _rpc_spawn_ghost(pos: Vector3, basis: Basis, speed: float, lifetime: float, team: int,
		p_arc_time: float, p_arc_up: float, p_turn: float, target_path: NodePath) -> void:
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
	if not target_path.is_empty():
		ghost.target = get_node_or_null(target_path) as Node3D
	get_tree().current_scene.add_child(ghost)
	ghost.global_transform = Transform3D(basis, pos)
