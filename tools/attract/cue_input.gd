extends "res://scripts/InputSource.gd"
## T791: a staged mech's input for the attract reel -- its bot AI, except where the shot takes over: a world-space
## move (`move`: Vector3.INF = the AI's, ZERO = stand) and abilities only on cue (the director fires them).
## T793 (user 2026-12-17: "the kills don't make sense. All visible kills need to have a reason"): `aim` = a foe the
## guns turn on and, once on it, fire at (a kill cue: its own fire kills it); `hold_fire` keeps the trigger up
## (Patience charges while it isn't firing) until `fire_now`.

const TURN := 3.0  # rad/s: a staged aim swings this fast at most

var ai: Node
var mech: Node3D
var move := Vector3.INF
var ai_abilities := true
var aim: Node3D = null
var hold_fire := false
var look_only := false  # T800: guns turned on `aim` without firing (the star's next foe, between kills)
var fire_now := false
var _on := false  # the guns are on `aim`

func _aiming() -> bool:
	return is_instance_valid(aim) and not aim.get("is_dead")

func get_move_direction() -> Vector2:
	if move == Vector3.INF:
		return ai.get_move_direction()
	var dir := Vector3(move.x, 0.0, move.z)
	if dir.length_squared() < 0.0001:
		return Vector2.ZERO
	var b: Basis = mech.call("get_aim_basis")
	return Vector2(dir.dot(b.x), dir.dot(b.z)).normalized()

func get_look_delta() -> Vector2:
	var d: Vector2 = ai.get_look_delta()
	if not _aiming():
		return d
	# as a bot turns its aim (AIInputSource), straight on, no jitter; a scoped look is that much finer (Mech)
	var sens: float = float(Game.settings.get("mouse_sensitivity", 0.003)) / maxf(float(mech.get("scope_zoom")), 1.0)
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	var p: Vector3 = aim.call("center_mass")
	for w in mech.call("get_weapons"):  # a rocket or shell flies: lead a mover (as a bot does, AIInputSource._aim_point)
		if is_instance_valid(w) and "projectile_speed" in w and not bool(w.get("requires_lock")):
			var v = aim.get("velocity")
			if v is Vector3:
				p += (v as Vector3) * (mech.global_position.distance_to(p) / maxf(float(w.get("projectile_speed")), 1.0))
			break
	var to := p - mech.global_position
	var flat := Vector3(to.x, 0.0, to.z)
	var ah := 0.0
	if flat.length() > 0.01:
		ah = (-(mech.call("get_aim_basis") as Basis).z).signed_angle_to(flat.normalized(), Vector3.UP)
	var out := Vector2(-clampf(ah * 0.5, -TURN * dt, TURN * dt) / sens, 0.0)
	var arm := mech.get_node_or_null("Torso/CameraArm") as Node3D
	var cam := mech.get_node_or_null("Torso/CameraArm/Camera3D") as Node3D
	var av := 0.0
	if arm != null and cam != null:
		var c := p - cam.global_position
		av = atan2(c.y, maxf(Vector2(c.x, c.z).length(), 0.01)) - arm.rotation.x
		out.y = -clampf(av * 0.5, -TURN * dt, TURN * dt) / sens
	_on = absf(ah) < 0.03 and absf(av) < 0.03
	return out

func is_firing_primary() -> bool:
	if fire_now:
		return true
	if hold_fire:
		return false
	if _aiming():
		return _on and not look_only
	return ai.is_firing_primary()

func is_firing_secondary() -> bool:
	return false if hold_fire or _aiming() else ai.is_firing_secondary()

func fire_mask() -> Array:
	return [] if fire_now or _aiming() else ai.fire_mask()  # every gun on a staged target

func is_ability_pressed() -> bool:
	return ai_abilities and ai.is_ability_pressed()

func is_reload_pressed() -> bool:  # T800: not on a staged target (its bot reloaded mid-kill: the arc went quiet)
	return not _aiming() and ai.is_reload_pressed()
