extends Node
# Frost against the movement abilities (user 2026-12-24: "swift and kanch should be unaffected. Charge should be affected
# half as much as walking speed and have a floor on minimum speed (very slow)."), and the ice crust (IceShell). One mech
# on a deck takes each ability in turn, unfrosted and with its frost held at a level:
#  DASH and AVALANCHE cover the same ground frozen solid as not;
#  CHARGE runs at 1 - half of what the walk loses (80% at frost 0.4, where walking is 60%; 50% frozen solid, not 0) and
#    never under CHARGE_FROST_MIN while it charges;
#  the crust is on only when frozen solid, bursts at a DASH / AVALANCHE press, stays off while the mech is still frozen,
#    comes back with a new freeze after a thaw, and melts away on its own; a CHARGE keeps it on.

const Ab := {"dash": preload("res://resources/abilities/Dash.tres"), "avalanche": preload("res://resources/abilities/Avalanche.tres"),
	"charge": preload("res://resources/abilities/Charge.tres")}
const InputSource := preload("res://scripts/InputSource.gd")
const DECK_Y := 400.0

class Walker extends "res://scripts/InputSource.gd":
	func get_move_direction() -> Vector2:
		return Vector2(0, -1)

var _bad := 0
var t: Node3D

func _fail(msg: String) -> void:
	_bad += 1
	push_error("[probe] frost_abilities FAIL: " + msg)

func _t(n: int, lv := -1.0) -> void:
	for i in n:
		if lv >= 0.0:
			t.set("frost_lv", lv)
		await get_tree().physics_frame

## [meters covered, slowest and fastest speed from 0.2 s on, crust on before the press, crust on 0.1 s after it]
func _run(key: String, lv: float, secs: float) -> Array:
	t.call("configure_abilities", [Ab[key]])
	t.set("_ability_cooldowns", {})
	t.global_position = Vector3(0, DECK_Y + 0.05, 0)
	t.set("velocity", Vector3.ZERO)
	await _t(30, 0.0)
	t.set("velocity", Vector3.ZERO)
	await _t(20, lv)
	var ice: Node = t.get("_ice")
	var before: bool = ice != null and ice.visible
	t.global_position = Vector3(0, DECK_Y + 0.05, 0)
	t.set("velocity", Vector3.ZERO)
	await _t(1, lv)
	var p0 := t.global_position
	t.call("_activate_ability", Ab[key])
	var lo := INF
	var hi := 0.0
	var after := false
	for i in int(secs * 60.0):
		await _t(1, lv)
		if i == 6:
			ice = t.get("_ice")
			after = ice != null and ice.visible
		if i > 12:
			var v: Vector3 = t.get("velocity")
			lo = minf(lo, Vector2(v.x, v.z).length())
			hi = maxf(hi, Vector2(v.x, v.z).length())
	var d := t.global_position - p0
	t.call("_lunge_stop")
	return [Vector2(d.x, d.z).length(), lo, hi, before, after]

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var x := BoxShape3D.new()
	x.size = Vector3(400, 2, 400)
	c.shape = x
	b.add_child(c)
	arena.add_child(b)
	b.global_position = Vector3(0, DECK_Y - 1.0, 0)
	t = arena.get("_team_mechs")[1][0]
	t.set("invincible", true)
	var walk := Walker.new()
	add_child(walk)
	t.call("set_input_source", walk)

	# the leap and the dash alone: 0.3 s of dash, 1.5 s of leap (before it lands and walks on)
	for k: Array in [["dash", 0.3], ["avalanche", 1.5]]:
		var free: Array = await _run(k[0], 0.0, k[1])
		var ice: Array = await _run(k[0], 1.0, k[1])
		print("[probe] %s: %.2f m free, %.2f m frozen solid" % [k[0], free[0], ice[0]])
		if free[0] < 2.0 or absf(free[0] - ice[0]) > 0.1 * free[0]:
			_fail("%s covers %.2f m, frozen solid %.2f m" % [k[0], free[0], ice[0]])
		if free[3] or not ice[3]:
			_fail("%s: ice crust on an unfrosted mech %s, on a frozen one %s" % [k[0], free[3], ice[3]])
		if ice[4]:
			_fail("%s didn't break the crust" % k[0])

	var top := {}
	for lv: float in [0.0, 0.4, 1.0]:
		var r: Array = await _run("charge", lv, 3.0)
		top[lv] = r[2]
		if r[1] < 0.3 - 0.01:
			_fail("a charge at frost %.1f crept at %.2f m/s" % [lv, r[1]])
		if lv == 1.0 and not r[4]:
			_fail("a charge broke the crust (only DASH and AVALANCHE do)")
	print("[probe] charge top speed %.2f free, %.2f at frost 0.4, %.2f frozen solid" % [top[0.0], top[0.4], top[1.0]])
	if absf(top[0.4] / top[0.0] - 0.8) > 0.03 or absf(top[1.0] / top[0.0] - 0.5) > 0.03:
		_fail("charge speeds %s: want 80%% at frost 0.4 and 50%% frozen solid" % [top])
	# the floor: on ground that leaves nothing to set off with (knee-deep swamp is 0.x, this is 0)
	t.set("_charge", true)
	t.set("_dash", false)
	t.set("_charge_v0", 0.4)
	t.set("_charge_end_t", INF)
	t.set("frost_lv", 1.0)
	if absf(float(t.call("_curve_speed", 0.0)) - 0.3) > 0.01:
		_fail("0.4 m/s of charge frozen solid runs at %.2f, not the 0.3 floor" % float(t.call("_curve_speed", 0.0)))

	# the crust: broken = off while still frozen, back with a new freeze, melts away by itself
	await _run("dash", 1.0, 0.3)
	await _t(60, 1.0)
	var shell: Node = t.get("_ice")
	if shell.visible:
		_fail("the broken crust grew back on a mech that never thawed")
	await _t(5, 0.3)
	await _t(30, 1.0)
	if not shell.visible:
		_fail("frozen solid again after a thaw: no crust")
	await _t(30, 0.55)
	if shell.visible:
		_fail("the crust is still on at frost 0.55")
	print("[probe] frost_abilities: %s" % ("PASS" if _bad == 0 else "FAIL %d" % _bad))
	get_tree().quit(1 if _bad else 0)
