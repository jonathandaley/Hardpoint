extends Node
# T664 probe (FROST BEAM; user 2026-12-09 picked "Frost beam (light + heavy)" from: "Low damage, slows the
# target while it's held on (reuses stomp's slow). Nothing counters very fast lights today except hitscan
# guns."). On a deck, F carries a RIME LT:
#  sticky: the gun's line 4 deg beside enemy N 15 m out (a laser would miss) -- the beam still finds N;
#  held: N walks across F's front while F tracks it for 2 s -- N takes ~damage x ticks, walks at
#    Mech.FROST_SLOW_K of its speed (measured, not just the getter), and frost flecks rise off it;
#  T682: the frost BUILDS (~0.28 at 0.5 s, full and capped by 2 s), holds slow_s after the last tick, then THAWS
#    over Mech.FROST_THAW_S (about half 1 s in, none after; full speed measured);
#  R 45 m ahead (past the 40 m reach), S with the aim 10 deg beside it, W behind a wall: untouched, not slowed;
#  stomp's slow and frost don't stack (the stronger wins); frost doesn't weaken N's own hits (stomp's does);
#  a Hard bot with a RIME LT frosts an enemy 20 m off; the frosted player's HUD says FROSTED.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const InputSource := preload("res://scripts/InputSource.gd")
const DECK_Y := 400.0
const STICKY_DEG := 4.0  # inside RIME LT's 5 deg cone, past N's body at 15 m

class Walker extends "res://scripts/InputSource.gd":
	func get_move_direction() -> Vector2:
		return Vector2(0, -1)

func _fail(msg: String) -> void:
	push_error("[probe] frost_beam FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: stop sounds before quitting
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	get_tree().paused = true
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _set_input(m: Node, src: Node) -> void:
	add_child(src)
	m.call("set_input_source", src)

func _plain(m: Node) -> void:  # no shields soaking the beam, plenty of health
	var es: Node = m.get("_energy_shield")
	if es != null:
		es.set("_active", false)
	var ps: Node = m.get("_shield")
	if is_instance_valid(ps) and ps.visible:
		ps.call("_break")
	m.set("invincible", false)
	m.set("max_health", 1.0e5)
	m.set("health", 1.0e5)

func _place(m: Node3D, at: Vector3) -> void:
	m.global_position = at
	m.set("velocity", Vector3.ZERO)

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

## New frost flecks near `m` in 0.5 s with its frost held at `lv`.
func _fleck_count(m: Node, fx: Node, lv: float) -> int:
	m.set("slow_s", 0.0)
	var seen := {}
	for s in fx.spheres():
		seen[s["id"]] = false
	var count := 0
	for k in 30:
		m.set("frost_lv", lv)
		m.set("_frost_hold", 1.0)
		await get_tree().physics_frame
		var c: Vector3 = m.call("center_mass")
		for s in fx.spheres():
			if not seen.has(s["id"]):
				seen[s["id"]] = true
				if (s["pos"] as Vector3).distance_to(c) < 2.5:
					count += 1
	return count

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 5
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
	box.size = Vector3(400, 2, 400)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var t1: Array = arena.get("_team_mechs")[1]
	var t0: Array = arena.get("_team_mechs")[0]
	var f: Node3D = t1[0]
	var b: Node3D = t1[1]
	var b_ai: Node = b.get("_input_source")  # B's own AI: back on for the bot test at the end
	for m in t1 + t0:
		_set_input(m, InputSource.new())
	for i in range(1, t1.size()):
		_place(t1[i], Vector3(150, DECK_Y + 0.5, -150 + 40 * i))  # F's team, out of the way
	var n: Node3D = t0[1]
	var r: Node3D = t0[2]
	var sd: Node3D = t0[3]
	var w: Node3D = t0[4]
	var me: Node3D = arena.get("player_mech") if arena.get("player_mech") != null else t0[0]
	_place(t0[0], Vector3(-150, DECK_Y + 0.5, 150))
	for m in [f, n, r, sd, w]:
		_plain(m)
	var slot := SlotDef.new()
	slot.slot_size = 0
	slot.position = Vector3(0, 1.6, 0)
	slot.weapon_scene = load("res://scenes/weapons/FrostBeamLight.tscn")
	f.call("configure_weapons", [slot])
	var gun: Node3D = f.call("get_weapons")[0]
	var cam: Camera3D = f.get("camera")
	_place(f, Vector3(0, DECK_Y + 0.5, 0))
	await get_tree().physics_frame
	var fwd: Vector3 = f.call("_lunge_facing")
	var right := fwd.cross(Vector3.UP).normalized()
	for m in [r, sd, w]:
		_place(m, Vector3(-150, DECK_Y + 0.5, -150 + 20 * [r, sd, w].find(m)))  # parked until their test
	var bad: Array = []
	var ws_n: float = n.get("walk_speed")

	# --- sticky: N 15 m out, the aim 4 deg beside it ---
	_place(n, f.global_position + fwd * 15.0)
	for i in 3:
		await get_tree().physics_frame
	var nc: Vector3 = n.call("center_mass")
	# the gun's own line passes STICKY_DEG beside N's center (the camera looks far down that line)
	var gun_dir: Vector3 = (nc - gun.global_position).normalized().rotated(Vector3.UP, deg_to_rad(STICKY_DEG))
	cam.look_at(gun.global_position + gun_dir * 66.0)
	var space := f.get_world_3d().direct_space_state
	for line in [[cam.global_position, -cam.global_transform.basis.z, "the crosshair"], [gun.global_position, gun_dir, "the gun's straight line"]]:
		var q := PhysicsRayQueryParameters3D.create(line[0], line[0] + (line[1] as Vector3) * 60.0)
		q.exclude = f.get_exclude_rids()
		var ch := space.intersect_ray(q)
		if not ch.is_empty() and ch.collider == n:
			bad.append("setup: %s is on N" % line[2])
	var hp0: float = n.get("health")
	gun.call("_do_fire")
	if float(n.get("health")) >= hp0 or float(n.get("frost_lv")) <= 0.0:
		bad.append("the beam didn't find N 4 deg beside the aim (took %.2f, frost %.2f)" % [hp0 - float(n.get("health")), n.get("frost_lv")])
	n.set("frost_lv", 0.0)
	n.set("_frost_hold", 0.0)

	# --- held: N walks across F's front, F tracks it for 2 s ---
	n.rotation.y = f.rotation.y - PI * 0.5
	(n.get("torso") as Node3D).rotation = (f.get("torso") as Node3D).rotation
	_set_input(n, Walker.new())
	var wf := float(Engine.physics_ticks_per_second)
	var fx: Node = VFX._fx()
	hp0 = n.get("health")
	var p_mid := Vector3.ZERO
	var slowed_ws := 0.0
	var lv_half := 0.0
	var hold := float(gun.get("build_s")) * 1.3  # T771: frozen solid by ~build_s (a tick misses now and then), then held
	for k in int(hold * wf):
		if k == int((hold - 0.4) * wf):
			p_mid = n.global_position
		if k == int(0.5 * wf):
			lv_half = float(n.get("frost_lv"))
		cam.look_at(n.call("center_mass"))
		gun.call("fire")
		await get_tree().physics_frame
		slowed_ws = float(n.get("walk_speed"))
	var held_v: float = _flat(n.global_position - p_mid).length() / 0.4
	# T682: the frost builds (RIME LT full in build_s 1.8 s): ~0.28 at 0.5 s, full by 2 s
	var want_half := 0.5 / float(gun.get("build_s"))
	if absf(lv_half - want_half) > 0.12:
		bad.append("0.5 s into the spray N's frost was %.2f (want ~%.2f: it builds)" % [lv_half, want_half])
	if absf(float(n.get("frost_lv")) - 1.0) > 0.001:
		bad.append("%.1f s into the spray N's frost is %.2f (want full, capped at 1)" % [hold, float(n.get("frost_lv"))])
	var took: float = hp0 - float(n.get("health"))
	var ticks := hold * float(gun.get("fire_rate"))
	if took < 0.8 * ticks * float(gun.get("damage")) or took > 1.2 * ticks * float(gun.get("damage")) + 0.01:
		bad.append("N took %.2f from ~%d ticks of %.2f" % [took, int(ticks), gun.get("damage")])
	if absf(slowed_ws - ws_n * Mech.FROST_SLOW_K) > 0.01:
		bad.append("held, N's walk_speed peaked at %.2f (want %.2f x %.2f = %.2f)" % [slowed_ws, ws_n, Mech.FROST_SLOW_K, ws_n * Mech.FROST_SLOW_K])
	if held_v > (Mech.FROST_SLOW_K + 0.05) * ws_n:  # T771: full frost is a standstill
		bad.append("frozen solid, N still walked %.2f m/s (want ~%.2f)" % [held_v, ws_n * Mech.FROST_SLOW_K])
	# --- after: slowed for slow_s more, then full speed ---
	var flecks0: Array = []
	for k in int(0.35 * wf):
		if k == int(0.25 * wf):  # the last hit's sparks are gone by now: anything new near N is a fleck
			flecks0 = fx.spheres().map(func(s): return s["id"])
		await get_tree().physics_frame
	var nc2: Vector3 = n.call("center_mass")
	var flecks: int = fx.spheres().filter(func(s): return not flecks0.has(s["id"]) and (s["pos"] as Vector3).distance_to(nc2) < 2.5).size()
	if flecks == 0:
		bad.append("no frost flecks on N while it's slowed")
	if absf(float(n.get("walk_speed")) - ws_n * Mech.FROST_SLOW_K) > 0.01:
		bad.append("N's frost eased within 0.35 s of the spray (frost %.2f, walk %.2f: it holds slow_s)" % [n.get("frost_lv"), n.get("walk_speed")])
	# T682: then it thaws over Mech.FROST_THAW_S -- about half 1 s into the thaw, none by its end
	for k in int((float(gun.get("slow_s")) - 0.35 + 1.0) * wf):
		await get_tree().physics_frame
	var lv_thaw := float(n.get("frost_lv"))
	if absf(lv_thaw - (1.0 - 1.0 / Mech.FROST_THAW_S)) > 0.12:
		bad.append("1 s into the thaw N's frost was %.2f (want ~%.2f)" % [lv_thaw, 1.0 - 1.0 / Mech.FROST_THAW_S])
	for k in int((Mech.FROST_THAW_S - 1.0 + 0.1) * wf):
		await get_tree().physics_frame
	var p0 := n.global_position
	for k in int(0.5 * wf):
		await get_tree().physics_frame
	var after_v: float = _flat(n.global_position - p0).length() / 0.5
	if float(n.get("frost_lv")) > 0.0 or absf(float(n.get("walk_speed")) - ws_n) > 0.01:
		bad.append("N still frosted after the thaw (frost %.2f, walk %.2f / %.2f)" % [n.get("frost_lv"), n.get("walk_speed"), ws_n])
	if absf(after_v - ws_n) > 0.12 * ws_n:
		bad.append("after the slow, N walked %.2f m/s (want ~%.2f)" % [after_v, ws_n])
	_set_input(n, InputSource.new())

	# --- R past the reach, S 10 deg beside the aim, W behind a wall: untouched ---
	var hp := {}
	for m in [r, sd, w]:
		hp[m] = float(m.get("health"))
	_place(n, f.global_position - fwd * 60.0)  # out of the cone
	_place(r, f.global_position + fwd * 45.0)
	_place(sd, f.global_position + fwd.rotated(Vector3.UP, deg_to_rad(20.0)) * 15.0)
	_place(w, f.global_position + fwd.rotated(Vector3.UP, deg_to_rad(-40.0)) * 15.0)
	var wall := StaticBody3D.new()
	var wcs := CollisionShape3D.new()
	var wb := BoxShape3D.new()
	wb.size = Vector3(6, 8, 0.5)
	wcs.shape = wb
	wall.add_child(wcs)
	arena.add_child(wall)
	var wdir := fwd.rotated(Vector3.UP, deg_to_rad(-40.0))
	wall.global_position = f.global_position + wdir * 7.0 + Vector3.UP * 3.0
	wall.look_at(f.global_position + Vector3.UP * 3.0)
	for i in 3:
		await get_tree().physics_frame
	for c in [[r, (r.call("center_mass") as Vector3)], [sd, (sd.call("center_mass") as Vector3) - cam.global_position],
			[w, (w.call("center_mass") as Vector3)]]:
		for k in 3:
			if c[0] == sd:
				cam.look_at(cam.global_position + (c[1] as Vector3).rotated(Vector3.UP, deg_to_rad(-10.0)))
			else:
				cam.look_at(c[1])
			gun.set("_cooldown", 0.0)
			gun.call("fire")
			await get_tree().physics_frame
	for pair in [[r, "R 45 m (past the 40 m reach)"], [sd, "S 10 deg beside the aim"], [w, "W behind a wall"]]:
		if float(pair[0].get("health")) < hp[pair[0]] or float(pair[0].get("frost_lv")) > 0.0:
			bad.append("%s took %.2f / frost %.2f" % [pair[1], hp[pair[0]] - float(pair[0].get("health")), pair[0].get("frost_lv")])

	# --- stomp + frost: the stronger slow, not both; frost doesn't weaken N's hits ---
	n.set("slow_s", 0.0)
	n.set("frost_lv", 1.0)
	var wn: Node = (n.call("get_weapons") as Array)[0]
	var dmg: float = float(wn.get("damage"))
	var f0: float = f.get("health")
	f.call("request_damage", dmg, wn)
	if absf((f0 - float(f.get("health"))) - dmg) > 0.01:
		bad.append("frosted N's %.2f hit dealt %.2f (frost must not weaken)" % [dmg, f0 - float(f.get("health"))])
	n.set("slow_s", 5.0)
	var frost_ws := ws_n * lerpf(1.0, Mech.FROST_SLOW_K, float(n.get("frost_lv")))  # T775: the stomp adds no slow
	if absf(float(n.get("walk_speed")) - frost_ws) > 0.01:
		bad.append("stomped + frosted N walks %.2f (want the frost's alone: %.2f)" % [n.get("walk_speed"), frost_ws])
	n.set("slow_s", 0.0)

	# --- bot: a Hard bot B with a RIME LT and an enemy 20 m off -- it holds the beam on it ---
	b.call("configure_weapons", [slot])
	_place(b, Vector3(100, DECK_Y + 0.5, 150))
	_place(n, Vector3(100, DECK_Y + 0.5, 130))
	n.set("frost_lv", 0.0)
	b_ai.set("difficulty", 3)
	b.call("set_input_source", b_ai)
	var b_at := -1.0
	var n_hp: float = n.get("health")
	for k in int(4.0 * wf):
		await get_tree().physics_frame
		if float(n.get("frost_lv")) > 0.0 and float(n.get("health")) < n_hp:
			b_at = k / wf
			break
	_set_input(b, InputSource.new())
	if b_at < 0.0:
		bad.append("the bot never frosted an enemy 20 m off in 4 s")

	# T775 (user 2026-12-16: "make the white particles increase with freeze level"): frozen solid N throws off
	# several times the flecks a light frost does
	var fl_hi := await _fleck_count(n, fx, 1.0)
	var fl_lo := await _fleck_count(n, fx, 0.2)
	if fl_hi < 3 * maxi(fl_lo, 1):
		bad.append("frozen solid N threw %d flecks in 0.5 s, lightly frosted %d (want several times more)" % [fl_hi, fl_lo])
	n.set("frost_lv", 0.0)
	n.set("_frost_hold", 0.0)

	# --- the frosted player's HUD ---
	me.set("frost_lv", 1.0)
	me.set("_frost_hold", 5.0)
	await get_tree().process_frame
	await get_tree().process_frame
	var lbl := arena.get("hud").find_child("Frosted", true, false) as Label
	if lbl == null or not lbl.is_visible_in_tree() or not lbl.text.begins_with("FROSTED"):
		bad.append("a frosted player's HUD doesn't say FROSTED")
	# T773 (user: "Frozen should get a blue hud overlay at high levels of freeze." + "Like the damaged tint, but blue."):
	# frozen solid, the screen wears a blue tint as strong as the damage tint; light frost: none
	var hud: Node = arena.get("hud")
	var ft := hud.find_child("FrostTint", true, false) as ColorRect
	if ft == null or ft.color.b <= ft.color.r or absf(ft.modulate.a - float(hud.get("TINT_A"))) > 0.01:
		bad.append("frozen solid, no blue tint like the damage one (%s)" % [ft.modulate.a if ft != null else "none"])
	me.set("frost_lv", 0.3)
	await get_tree().process_frame
	if ft != null and ft.modulate.a > 0.0:
		bad.append("at frost 0.3 the blue tint already shows (%.2f)" % ft.modulate.a)
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] frost_beam done (N took %.1f in the hold, walked %.2f held / %.2f after of %.2f m/s, %d flecks, bot at %.2f s)" % [took, held_v, after_v, ws_n, flecks, b_at])
	_quit(0)
