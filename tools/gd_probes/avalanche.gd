extends Node
# T680 probe (Kanchenjunga AVALANCHE, was T456's STOMP; user 2026-12-10: "Copy Pegasus jump, reuse the stomp for
# an instant effect on landing (no heal) ... jump in any direction or straight up"): the press crouches it for
# Mech.AVAL_WINDUP_S, then it leaps; where it comes down the stomp lands -- every living enemy within STOMP_R takes
# STOMP_DMG falling to half at the edge, is frozen solid (T774) -- no extra half-speed slow (T775) -- and for STOMP_SLOW_S hits x STOMP_WEAKEN_K; the
# HUD says FROZEN. On a deck:
#  S (standing still) avalanches: nothing lands before it leaves the ground; it goes straight up and comes down on
#    the spot, no heal; enemy N at 4 m takes ~the falloff damage and walks at half speed, back to full after the
#    slow; enemy M at 11 m takes less; enemy F at 14 m nothing; ally A at 4 m nothing; S nothing;
#  J walks forward and avalanches: it lands > 10 m on, on enemy K standing there;
#  B is a Hard bot Kanchenjunga: an enemy at 6 m -> it avalanches on its own; one at 18 m it walks at -> it closes
#    with the leap and catches it.

const Avalanche := preload("res://resources/abilities/Avalanche.tres")
const InputSource := preload("res://scripts/InputSource.gd")
const DECK_Y := 400.0

class Fwd extends "res://scripts/InputSource.gd":
	func get_move_direction() -> Vector2:
		return Vector2(0, -1)

func _fail(msg: String) -> void:
	push_error("[probe] avalanche FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: stop sounds before quitting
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

func _place(m: Node3D, at: Vector3) -> void:
	m.global_position = at
	m.set("velocity", Vector3.ZERO)

func _plain(m: Node) -> void:  # no shields soaking the hit, plenty of health
	var es: Node = m.get("_energy_shield")
	if es != null:
		es.set("_active", false)
	var ps: Node = m.get("_shield")
	if is_instance_valid(ps) and ps.visible:
		ps.call("_break")
	m.set("invincible", false)
	m.set("max_health", 1.0e5)
	m.set("health", 1.0e5)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 4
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
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(600, DECK_Y - 1.0, 0)
	var t1: Array = arena.get("_team_mechs")[1]
	var t0: Array = arena.get("_team_mechs")[0]
	var s: Node3D = t1[0]
	var a: Node3D = t1[1]
	var b: Node3D = t1[3]
	var n: Node3D = t0[1]
	var mm: Node3D = t0[2]
	var f: Node3D = t0[3]
	for m in [s, a, t1[2], n, mm, f, t0[0]]:
		_inert(m)
	for m in [s, a, n, mm, f]:
		_plain(m)
	for m in [s, b, t1[2]]:
		m.call("configure_abilities", [Avalanche])
	_place(t0[0], Vector3(0, DECK_Y + 0.5, 150))
	_place(t1[2], Vector3(300, DECK_Y + 0.5, 150))
	_place(s, Vector3(0, DECK_Y + 0.5, 0))
	_place(n, Vector3(4, DECK_Y + 0.5, 0))
	_place(mm, Vector3(0, DECK_Y + 0.5, 11))
	_place(f, Vector3(-14, DECK_Y + 0.5, 0))
	_place(a, Vector3(0, DECK_Y + 0.5, -4))
	_place(b, Vector3(1500, DECK_Y + 0.5, 0))
	await get_tree().physics_frame
	var hp := {}
	for m in [s, a, n, mm, f]:
		hp[m] = float(m.get("health"))
	var ws_n: float = n.get("walk_speed")
	var dn: float = n.global_position.distance_to(s.global_position)
	var dm: float = mm.global_position.distance_to(s.global_position)
	var bad: Array = []
	s.set("health", 5.0e4)  # no heal: it must stay here
	hp[s] = 5.0e4
	var s_at: Vector3 = s.global_position
	s.call("_activate_ability", Avalanche)
	var wf := float(Engine.physics_ticks_per_second)
	var top := s_at.y
	var hit_early := false
	var landed := false
	for k in int(4.0 * wf):
		await get_tree().physics_frame
		top = maxf(top, s.global_position.y)
		if float(n.get("health")) < hp[n] and top < s_at.y + 1.0:
			hit_early = true
		if top > s_at.y + 2.0 and float(s.get("_aval_air")) < 0.0:
			landed = true
			break
	if hit_early:
		bad.append("the shockwave hit before the leap")
	if top < s_at.y + 3.0:
		bad.append("S never left the ground (top %.1f m up)" % (top - s_at.y))
	if not landed:
		bad.append("S never landed")
	var drift := Vector2(s.global_position.x - s_at.x, s.global_position.z - s_at.z).length()
	if drift > 1.0:
		bad.append("standing still, S came down %.1f m off (want straight up)" % drift)
	if float(s.get("health")) > hp[s]:
		bad.append("S healed %.0f (no heal)" % (float(s.get("health")) - hp[s]))
	var want_n := Mech.STOMP_DMG * (1.0 - Mech.STOMP_FALLOFF * dn / Mech.STOMP_R)
	var want_m := Mech.STOMP_DMG * (1.0 - Mech.STOMP_FALLOFF * dm / Mech.STOMP_R)
	var got_n: float = hp[n] - float(n.get("health"))
	var got_m: float = hp[mm] - float(mm.get("health"))
	if absf(got_n - want_n) > 2.0:
		bad.append("N at %.1f m took %.1f (want %.1f)" % [dn, got_n, want_n])
	if absf(got_m - want_m) > 2.0:
		bad.append("M at %.1f m took %.1f (want %.1f)" % [dm, got_m, want_m])
	for m in [f, a, s]:
		if float(m.get("health")) < hp[m]:
			bad.append("%s took %.1f (out of reach / own team)" % [("F" if m == f else ("A" if m == a else "S")), hp[m] - float(m.get("health"))])
	var slowed: float = n.get("walk_speed")
	if float(n.get("_shake_timer")) < Mech.STOMP_SHAKE_S * 0.5:  # T478: the stomped camera shakes
		bad.append("N's camera didn't shake (timer %.2f)" % float(n.get("_shake_timer")))
	Game.settings["camera_shake"] = false
	mm.set("_shake_timer", 0.0)
	mm.call("apply_camera_shake", 0.1, 1.0)
	if float(mm.get("_shake_timer")) > 0.0:
		bad.append("CAMERA SHAKE off and the camera still shook")
	# the stomped mech wears the frost beam's look: _tick_frost runs (frost flecks) while slow_s does
	if float(n.get("slow_s")) <= 0.0:
		bad.append("N isn't slowed (slow_s 0)")
	Game.settings["camera_shake"] = true
	# T774 (user: "Kanch should also fully freeze on impact."): frozen solid, not just stomp's slow
	if float(n.get("frost_lv")) < 0.99 or slowed > 0.01:
		bad.append("N walks at %.2f after the stomp, frost %.2f (want frozen solid: 0, 1)" % [slowed, float(n.get("frost_lv"))])
	if absf(float(f.get("walk_speed")) - float(f.get("base_walk_speed"))) > 0.01 and float(f.get("terrain_speed")) == 1.0:
		bad.append("F (out of reach) slowed")
	# T478: stomped, N's hits deal x STOMP_WEAKEN_K; after the slow, full again
	var wn: Node = (n.call("get_weapons") as Array)[0]
	var dmg: float = float(wn.get("damage"))
	var s0: float = s.get("health")
	s.call("request_damage", dmg, wn)
	var cut: float = s0 - float(s.get("health"))
	if absf(cut - dmg * Mech.STOMP_WEAKEN_K) > 0.01:
		bad.append("stomped N's %.1f hit dealt %.2f (want x%.2f = %.2f)" % [dmg, cut, Mech.STOMP_WEAKEN_K, dmg * Mech.STOMP_WEAKEN_K])
	var me: Node = t0[0]
	me.set("slow_s", 5.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var lbl := arena.get("hud").find_child("Stomped", true, false) as Label  # under the minimap (T371's list)
	if lbl == null or not lbl.is_visible_in_tree() or not lbl.text.begins_with("FROZEN"):
		bad.append("a stomped player's HUD doesn't say FROZEN")
	for k in int((Mech.FROST_THAW_S + 0.2) * wf):
		await get_tree().physics_frame
	# T775 (user 2026-12-16: "Stomp's additional slow should not apply to avalanche."): thawed, N walks at full
	# speed while the stomp's weakening still runs
	if float(n.get("slow_s")) <= 0.0 or absf(float(n.get("walk_speed")) - ws_n) > 0.01:
		bad.append("thawed but still weakened, N walks %.2f (want the full %.2f; slow_s %.1f)" % [n.get("walk_speed"), ws_n, n.get("slow_s")])
	for k in int((Mech.STOMP_SLOW_S - Mech.FROST_THAW_S) * wf):
		await get_tree().physics_frame
	if absf(float(n.get("walk_speed")) - ws_n) > 0.01:
		bad.append("N still at %.2f after the slow (want %.2f)" % [n.get("walk_speed"), ws_n])
	var s1: float = s.get("health")
	s.call("request_damage", dmg, wn)
	if absf((s1 - float(s.get("health"))) - dmg) > 0.01:
		bad.append("N's hit after the slow dealt %.2f (want the full %.1f)" % [s1 - float(s.get("health")), dmg])
	if lbl != null and lbl.is_visible_in_tree():
		bad.append("the HUD still says FROZEN after the slow")
	# J walks forward and leaps: lands well on, on K
	var j: Node3D = t1[2]
	_plain(j)
	var fw := Fwd.new()
	add_child(fw)
	_place(j, Vector3(300, DECK_Y + 0.5, 150))
	var k_: Node3D = t0[0]
	_plain(k_)
	await get_tree().physics_frame
	j.call("set_input_source", fw)
	for k in int(0.5 * wf):  # get walking
		await get_tree().physics_frame
	var fwd: Vector3 = -(j.get("torso") as Node3D).global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var j_at: Vector3 = j.global_position
	_place(k_, j_at + fwd * (Mech.AVAL_FWD * 1.5 + 1.0))
	k_.set("velocity", Vector3.ZERO)
	var k_hp: float = k_.get("health")
	j.call("_activate_ability", Avalanche)
	var j_up := false
	for k in int(4.0 * wf):
		await get_tree().physics_frame
		j_up = j_up or j.global_position.y > j_at.y + 2.0
		j.set_meta("aval_top", maxf(float(j.get_meta("aval_top", 0.0)), j.global_position.y - j_at.y))
		if j_up and float(j.get("_aval_air")) < 0.0:
			break
	var carry: float = (j.global_position - j_at).dot(fwd)
	if carry < 10.0:
		bad.append("walking, J's leap carried %.1f m (want > 10)" % carry)
	# user 2026-12-10: no speed boost after landing -- it comes down to a stop and walks off from there
	var land_at: Vector3 = j.global_position
	for k in int(0.5 * wf):
		await get_tree().physics_frame
	var after := Vector2(j.global_position.x - land_at.x, j.global_position.z - land_at.z).length()
	if after > float(j.get("walk_speed")) * 0.5 + 0.1:
		bad.append("J slid %.2f m in the 0.5 s after landing (walking covers %.2f)" % [after, float(j.get("walk_speed")) * 0.5])
	# user: "Make the jump length and height agree" -- Pegasus's arc shape (height / length ~0.5)
	var j_top: float = j.get_meta("aval_top", 0.0)
	if float(k_.get("health")) >= k_hp:
		bad.append("J came down by K (%.1f m) and K took nothing" % k_.global_position.distance_to(j.global_position))
	if carry > 0.0 and absf(j_top / carry - 0.5) > 0.08:
		bad.append("J's leap %.1f m high for %.1f m long (want Pegasus's shape, height ~0.5 x length)" % [j_top, carry])
	_inert(j)
	# bot: an enemy walks to 6 m
	b.get("_input_source").set("difficulty", 3)
	_place(n, b.global_position + Vector3(6, 0, 0))
	var b_at := -1.0
	var n_hp: float = n.get("health")
	for k in int(3.0 * wf):
		await get_tree().physics_frame
		if float(n.get("slow_s")) > 0.0 and float(n.get("health")) < n_hp:
			b_at = k / wf
			break
	if b_at < 0.0:
		bad.append("the bot Kanchenjunga never avalanched an enemy 6 m off")
	# bot: an enemy 18 m off, past the stomp's reach -- it closes with the leap (within 8 s)
	for k in int((Mech.STOMP_SLOW_S + 0.5) * wf):
		await get_tree().physics_frame
	b.set("_ability_cooldowns", {})
	b.set("_ability_charges", {})
	var b_xz: Vector3 = b.global_position
	_place(n, b_xz + Vector3(18, 0, 0))
	n_hp = n.get("health")
	var b_far := -1.0
	var b_jumped := false
	for k in int(8.0 * wf):
		await get_tree().physics_frame
		b_jumped = b_jumped or float(b.get("_aval_air")) >= 0.0
		if float(n.get("slow_s")) > 0.0 and float(n.get("health")) < n_hp:
			b_far = k / wf
			break
	if b_far < 0.0 or not b_jumped:
		bad.append("the bot Kanchenjunga never closed on an enemy 18 m off with the leap (hit %.1f s, leapt %s)" % [b_far, b_jumped])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] avalanche done (up %.1f m, %.0f at %.1f m, %.0f at %.1f m, slowed %.2f -> back %.2f, carried %.1f m, bot at %.2f s, from 18 m at %.2f s)" % [top - s_at.y, got_n, dn, got_m, dm, slowed, ws_n, carry, b_at, b_far])
	_quit(0)
