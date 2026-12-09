extends Node
# T660 probe (tools/mutate_ai.py: these bot rules broke with no probe going red): a Hard bot B (a Pegasus with two
# machine guns) on a deck at y 400, everyone else inert. Its AI is asked directly, with the state set first:
#   lead       -- aims ahead of a target crossing its line (_aim_point), not at its center
#   range      -- each gun keeps its own distance (_pref_range via _tactical_move): a shotgun closes in at 20 m,
#                 a sniper backs off at 40 m
#   retreat    -- hurt (under retreat_hp), it gives ground instead of holding its range
#   regroup    -- outnumbered (3 foes within 30 m, its mates far), it gives ground and names the nearest mate
#                 to fall back on (_fallback_ally); not with a mate beside it
#   jump-heal  -- a Pegasus hurt by a full heal presses it (_use_abilities)
# and then left to run:
#   reload     -- nothing in sight (every enemy cloaked, far), a machine gun under half reloads early
#   unstuck    -- walled in a small box, it notices it's stuck (the escape starts)

const DECK_Y := 400.0
const MG := "res://scenes/weapons/MachineGunLight.tscn"

var _shells: Array = []  # weapons instanced only to be read (_pref_range), freed at the end

func _fail(msg: String) -> void:
	push_error("[probe] ai_rules FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: stop sounds before quitting
	for w in _shells:
		w.free()
	_shells.clear()
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	get_tree().paused = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _inert(m: Node) -> void:
	var src: Node = InputSource.new()
	add_child(src)
	m.call("set_input_source", src)

func _put(m: Node3D, p: Vector3) -> void:
	m.global_position = p
	m.set("velocity", Vector3.ZERO)

## B's fight move with T `d` m east, as a share of a step toward T (+ closes in, - gives ground, 0 holds).
func _radial(ai: Node, b: Node3D, t: Node3D, d: float, w: Node, hp_pct: float) -> float:
	_put(t, b.global_position + Vector3(d, 0, 0))
	ai.set("_target", t)
	ai.set("_has_clear_shot", true)
	ai.set("_muzzle_clear", true)
	ai.set("rwf_cover", false)
	var fr := float(w.range) * 0.95
	var mv: Vector2 = ai.call("_tactical_move", b, true, d, fr, w, hp_pct, 1.0 / 30.0)
	var ab: Basis = b.call("get_aim_basis")
	var dir: Vector3 = ab.x * mv.x + ab.z * mv.y
	dir.y = 0.0
	return dir.dot(Vector3.RIGHT)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.fixed_bots = "Pegasus"
	Game.settings["bot_difficulty"] = 3
	Game.loadout["team_size"] = 3
	Game.loadout["mode"] = "deathmatch"
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:  # T365 squads are random
		e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Pegasus.tres", "weapons": [MG, MG]})
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	arena.set("powerup_every_s", 1000.0)
	for i in 10:
		await get_tree().physics_frame
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(600, DECK_Y - 1.0, 0)
	var me: Node3D = arena.get("player_mech")
	var bt := 1 - int(me.get("team"))
	var mates: Array = arena.get("_team_mechs")[bt]
	var foes: Array = arena.get("_team_mechs")[1 - bt]
	var b: Node3D = mates[0]
	var ai: Node = b.get("_input_source")
	ai.set("difficulty", 3)
	var t: Node3D = foes[1]
	for m in foes + mates.slice(1):
		_inert(m)
		m.set("invincible", true)
	b.set("invincible", true)
	var spot := Vector3(0, DECK_Y + 0.5, 0)
	# everyone but B far off on the deck, spread out
	for i in mates.size() - 1:
		_put(mates[i + 1], Vector3(900, DECK_Y + 0.5, -150 + 300 * i))
	for i in foes.size():
		_put(foes[i], Vector3(300 + 60 * i, DECK_Y + 0.5, 150))
	_put(b, spot)
	for i in 30:
		_put(b, spot)
		await get_tree().physics_frame

	# lead: T 20 m east crossing north at 8 m/s; a machine gun's shot takes ~1/3 s to get there
	_put(t, spot + Vector3(20, 0, 0))
	await get_tree().physics_frame
	ai.set("_target", t)
	t.set("velocity", Vector3(0, 0, 8))
	var c: Vector3 = t.call("center_mass")
	var aim: Vector3 = ai.call("_aim_point", b, b.get_weapons()[0], 1.0)
	if (aim - c).z < 1.0:
		_fail("lead: aims %.2f m ahead of a target crossing at 8 m/s 20 m off (want 1+)" % (aim - c).z)
		return
	t.set("velocity", Vector3.ZERO)

	# range: a shotgun closes in at 20 m, a sniper backs off at 40 m
	var sg: Node = load("res://scenes/weapons/ShotgunLight.tscn").instantiate()
	var sn: Node = load("res://scenes/weapons/SniperLight.tscn").instantiate()
	_shells.append_array([sg, sn])
	_put(b, spot)
	var r_sg := _radial(ai, b, t, 20.0, sg, 1.0)
	var r_sn := _radial(ai, b, t, 40.0, sn, 1.0)
	if r_sg < 0.3 or r_sn > -0.3:
		_fail("range: shotgun at 20 m moves %.2f, sniper at 40 m %.2f toward the target (want +, -): every gun keeps one range" % [r_sg, r_sn])
		return

	# retreat: the machine gun's own range (~36 m) holds when healthy, gives ground at 10% health
	var mg: Node = b.get_weapons()[0]
	var pref: float = ai.call("_pref_range", mg)
	var r_ok := _radial(ai, b, t, pref, mg, 1.0)
	var r_hurt := _radial(ai, b, t, pref, mg, 0.1)
	if absf(r_ok) > 0.2 or r_hurt > -0.4:
		_fail("retreat: at its range (%.0f m) it moves %.2f healthy, %.2f at 10%% health (want ~0, -)" % [pref, r_ok, r_hurt])
		return

	# regroup: T at 27 m (inside its range band) and the other two foes step within 30 m -> 3 on 1, its mates
	# far -> it gives ground and falls back on the nearest mate
	var near_d := pref * 0.75
	_put(foes[0], spot + Vector3(0, 0, 20))
	_put(foes[2], spot + Vector3(0, 0, -20))
	_put(t, spot + Vector3(near_d, 0, 0))
	await get_tree().physics_frame
	_put(b, spot)
	var fb = ai.call("_fallback_ally", b)
	var r_out := _radial(ai, b, t, near_d, mg, 1.0)
	if fb != mates[1] or r_out > -0.4 or near_d >= 30.0:
		_fail("regroup: 3 foes on 1 (T %.0f m) -- falls back on %s (want %s), moves %.2f toward its target (want -)" % [near_d, fb, mates[1], r_out])
		return
	_put(mates[1], spot + Vector3(-10, 0, 0))  # a mate beside it: 3 on 2 is no rout
	await get_tree().physics_frame
	_put(b, spot)
	if ai.call("_fallback_ally", b) != null:
		_fail("regroup: fell back with a mate beside it (3 foes on 2)")
		return
	for i in foes.size():
		_put(foes[i], Vector3(300 + 60 * i, DECK_Y + 0.5, 150))
	_put(mates[1], Vector3(900, DECK_Y + 0.5, -150))

	# jump-heal: hurt by a full heal, off cooldown, nothing to fight, no trip on
	(b.get("_ability_cooldowns") as Dictionary)["jump_heal"] = 0.0
	(b.get("_ability_active_timers") as Dictionary)["jump_heal"] = 0.0
	ai.set("_claimed_beacon", null)
	var hp: float = b.get("health")
	b.set("health", float(b.get("max_health")) - Mech.JUMP_HEAL - 5.0)
	ai.call("_use_abilities", b, false, float(b.get("health")) / float(b.get("max_health")))
	var pressed: bool = ai.call("is_ability_pressed")
	b.set("health", hp)
	ai.set("_ability_press", false)
	if not pressed:
		_fail("jump-heal: a Pegasus %.0f HP down, off cooldown, didn't press it" % (Mech.JUMP_HEAL + 5.0))
		return

	# reload: every enemy cloaked and past NOTICE_RANGE -> nothing in sight; a gun under half reloads early
	for f in foes:
		f.set("is_stealthy", true)
	mg.set("ammo", int(mg.get("max_ammo")) / 3)
	var reloaded := false
	for i in 90:
		_put(b, spot)
		await get_tree().physics_frame
		if mg.call("is_reloading") or int(mg.get("ammo")) == int(mg.get("max_ammo")):
			reloaded = true
			break
	if not reloaded:
		_fail("reload: nothing in sight, a machine gun at %d of %d rounds never reloaded (1.5 s; target %s)" % [
			mg.get("ammo"), mg.get("max_ammo"), ai.get("_target")])
		return

	# unstuck: walled in a box 4 m across, still heading somewhere -> it notices (an escape starts) once it's
	# pushed into a corner (sliding along a wall isn't stuck: T489)
	for i in 4:
		var wall := StaticBody3D.new()
		var wcs := CollisionShape3D.new()
		var wb := BoxShape3D.new()
		wb.size = Vector3(5.2, 8, 0.6)
		wcs.shape = wb
		wall.add_child(wcs)
		arena.add_child(wall)
		wall.global_position = spot + Vector3(0, 3.5, 0) + Vector3(0, 0, 2.3).rotated(Vector3.UP, PI * 0.5 * i)
		wall.rotation.y = PI * 0.5 * i
	_put(b, spot)
	var noticed := false
	for i in 60 * 6:
		await get_tree().physics_frame
		if int(ai.get("_stuck_count")) > 0 or float(ai.get("_escape_timer")) > 0.0:
			noticed = true
			break
	if not noticed:
		_fail("unstuck: walled in for 6 s (moving %s, %.1f m from the start), never noticed it was stuck" % [
			ai.get("_move_dir"), (b.global_position - spot).length()])
		return
	print("[probe] ai_rules done (aim %.1f m ahead; shotgun %.2f, sniper %.2f; hold %.2f, hurt %.2f, outnumbered %.2f)" % [
		(aim - c).z, r_sg, r_sn, r_ok, r_hurt, r_out])
	_quit(0)
