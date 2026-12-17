extends "res://scripts/InputSource.gd"
## T791: a staged mech's input for the attract reel -- its bot AI, except where the shot takes over: a world-space
## move (`move`: Vector3.INF = the AI's, ZERO = stand) and abilities only on cue (the director fires them).

var ai: Node
var mech: Node3D
var move := Vector3.INF
var ai_abilities := true

func get_move_direction() -> Vector2:
	if move == Vector3.INF:
		return ai.get_move_direction()
	var dir := Vector3(move.x, 0.0, move.z)
	if dir.length_squared() < 0.0001:
		return Vector2.ZERO
	var b: Basis = mech.call("get_aim_basis")
	return Vector2(dir.dot(b.x), dir.dot(b.z)).normalized()

func get_look_delta() -> Vector2:
	return ai.get_look_delta()

func is_firing_primary() -> bool:
	return ai.is_firing_primary()

func is_firing_secondary() -> bool:
	return ai.is_firing_secondary()

func fire_mask() -> Array:
	return ai.fire_mask()

func is_ability_pressed() -> bool:
	return ai_abilities and ai.is_ability_pressed()

func is_reload_pressed() -> bool:
	return ai.is_reload_pressed()
