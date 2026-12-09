extends Node
# T551 probe (user 2026-11-21: "Add tracer round pilot skill, sibling of scope, you pick a hotkey to toggle
# tracers that anyone can see. Applies to every projectile weapon except shotgun."): a mech whose pilot owns
# Tracer Rounds and has them on fires tracer shots -- rifle, sniper, MG, missile salvo, mortar shell -- and
# the FX pool draws a streak for each; off, or without the skill, or from a shotgun: none. The skill is one
# level (an unlock) and its "i" says so (probe skill_info).
# T568 (user: "Tracer rounds are just brighter shots instead of a trail"): a tracer shot leaves fading
# trail segments (FX pool beams) behind it that outlive the shot, then go.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const InputSource := preload("res://scripts/InputSource.gd")

func _fail(msg: String) -> void:
	push_error("[probe] tracer_rounds FAIL: " + msg)
	get_tree().quit(1)

func _shots() -> Array:
	return get_tree().current_scene.find_children("*", "Node3D", true, false).filter(func(n): return n is Projectile)

func _fire(m: Node3D, scene: String, skills: Dictionary, on: bool) -> Array:
	var slot := SlotDef.new()
	slot.slot_size = 1 if scene.ends_with("Heavy") else 0
	slot.position = Vector3(0.7, 1.5, 0.3)
	slot.weapon_scene = load("res://scenes/weapons/%s.tscn" % scene)
	m.call("configure_weapons", [slot])
	m.set("pilot_skills", skills)
	m.set("tracers_on", on)
	await get_tree().physics_frame
	var before := _shots()
	var w: Node = m.get_weapons()[0]
	if w is Mortar:
		w.call("launch_at", m.global_position - m.global_transform.basis.z * 30.0)
	else:
		w.call("_do_fire")
	await get_tree().process_frame
	return _shots().filter(func(p): return not before.has(p))

func _ready() -> void:
	if Game.skill_max("tracer_rounds") != 1 or Game.SKILL_TREE["tracer_rounds"]["parents"] != ["spread_reduction"]:
		_fail("tracer_rounds: max %d, parents %s (want 1, spread_reduction)" % [Game.skill_max("tracer_rounds"),
			Game.SKILL_TREE["tracer_rounds"]["parents"]])
		return
	if not InputMap.has_action("toggle_tracers"):
		_fail("no toggle_tracers input action")
		return
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var m: Node3D = arena.get("_team_mechs")[1][0]
	var src: Node = InputSource.new()
	add_child(src)
	m.call("set_input_source", src)
	var fx: Node = VFX._fx()
	var own := {"spread_reduction": 1, "tracer_rounds": 1}
	var bad: Array = []
	# [weapon, skills, on, want tracer]
	for c in [["RifleLight", own, true, true], ["SniperHeavy", own, true, true], ["MachineGunLight", own, true, true],
			["MissileLauncherLight", own, true, true], ["MortarHeavy", own, true, true],
			["RifleLight", own, false, false], ["RifleLight", {"spread_reduction": 1}, true, false],
			["ShotgunLight", own, true, false]]:
		var s0: int = fx.call("streaks") if fx != null else 0
		var shots: Array = await _fire(m, c[0], c[1], c[2])
		if shots.is_empty():
			bad.append("%s fired no projectile" % c[0])
			continue
		var traced: bool = shots.any(func(p): return p.get("tracer"))
		if traced != c[3]:
			bad.append("%s (skills %s, on %s): tracer %s (want %s)" % [c[0], c[1].keys(), c[2], traced, c[3]])
		if fx != null and c[3] and int(fx.call("streaks")) <= s0:
			bad.append("%s: tracer shots but no streak in the FX pool" % c[0])
	if fx != null:
		# T625: a machine gun's streaks never reach back past the gun (they drew 4 m back from the muzzle)
		var mg: Array = await _fire(m, "MachineGunLight", own, true)
		var gun: Vector3 = (m.get_weapons()[0] as Node3D).global_position
		for i in 6:
			for sp in fx.call("streak_spans"):
				if mg.has(sp[0]):
					var fwd: Vector3 = -(sp[0] as Node3D).global_transform.basis.z
					if (sp[1] - gun).dot(fwd) < -0.1:
						bad.append("an MG tracer streak reaches %.1f m behind the gun" % -(sp[1] - gun).dot(fwd))
						break
			await get_tree().physics_frame
		for i in int(2.0 * Engine.physics_ticks_per_second):  # the earlier shots' trails fade out
			await get_tree().physics_frame
		# T630 (user 2026-12-03: "The smoke trails on rifle shots are choppy"): an untraced rifle round's smoke is
		# segments laid end to end (was a 16 cm puff every 3.3 m: beads)
		var ids0: Array = fx.call("beams").map(func(b): return b["id"])
		var smoked: Array = await _fire(m, "RifleLight", {}, false)
		var muzzle: Vector3 = (m.get_weapons()[0] as Node3D).global_position
		var segs: Array = []
		for i in 12:
			await get_tree().physics_frame
			for b in fx.call("beams"):
				if not ids0.has(b["id"]) and b["color"] == Projectile.SMOKE_COLOR and (b["from"] as Vector3).distance_to(muzzle) < 20.0 \
						and not segs.any(func(x): return x["id"] == b["id"]):  # (an earlier sniper round may still be smoking far off)
					segs.append(b)
		var loose := 0
		for b in segs:
			loose += 0 if _joined(b, segs) else 1
		if segs.size() < 3 or loose > 0:
			bad.append("a rifle round's smoke: %d segments, %d not joined to the next (want 3+ laid end to end)" % [segs.size(), loose])
		# T672 (HUMAN_FOUND 2026-12-09: "The new smoke trails are too strong, make them fainter."): see-through from the start
		var top := 0.0
		for b in segs:
			top = maxf(top, float(b["alpha"]))
		if top > Projectile.SMOKE_ALPHA + 0.01:
			bad.append("a rifle round's smoke is %.2f opaque at its densest (want <= %.2f)" % [top, Projectile.SMOKE_ALPHA])
		for p in smoked:
			if is_instance_valid(p):
				p.queue_free()
		for i in int(1.0 * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
		var b0: int = fx.call("beams").size()
		var ids1: Array = fx.call("beams").map(func(b): return b["id"])
		var shot: Array = await _fire(m, "RifleLight", own, true)
		var most := 0
		var faded := false
		for i in 40:  # T630: only this shot's trail segments (it smokes too); 2/3 s to see one fade (quadratic ease-in)
			await get_tree().physics_frame
			var bs: Array = fx.call("beams").filter(func(b): return not ids1.has(b["id"]) and b["color"] == fx.TRAIL_COLOR)
			if i < 20:  # 1/3 s of flight (physics ticks: headless process frames outrun real time)
				most = maxi(most, bs.size())
			faded = faded or bs.any(func(b): return float(b["alpha"]) < 0.9)
		if most < 2 or not faded:
			bad.append("a tracer rifle shot left %d trail segments (want 2+), faded %s" % [most, faded])
		for i in int((fx.TRAIL_S + 0.3) * Engine.physics_ticks_per_second):
			await get_tree().physics_frame
		for p in shot:
			if is_instance_valid(p):
				p.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		if fx.call("beams").size() > b0 + 1:  # the freed shot's last segments are fading
			for i in int((fx.TRAIL_S + 0.1) * Engine.physics_ticks_per_second):
				await get_tree().physics_frame
		if fx.call("beams").size() > b0:
			bad.append("trail segments outlast the shot by more than %.1f s (%d left)" % [fx.TRAIL_S, fx.call("beams").size() - b0])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] tracer_rounds done (rifle / sniper / MG / missiles / mortar traced; off, unowned, shotgun not)")
	get_tree().quit(0)

## T630: does smoke segment b share an end with another one?
func _joined(b: Dictionary, segs: Array) -> bool:
	for o in segs:
		if o["id"] == b["id"]:
			continue
		for q in [o["from"], o["to"]]:
			if (q as Vector3).distance_to(b["from"]) < 0.05 or (q as Vector3).distance_to(b["to"]) < 0.05:
				return true
	return false
