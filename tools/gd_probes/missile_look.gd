extends Node
# T692 probe (user 2026-12-10: "Missiles should actually look like missiles (rockets, too). Toggled with fancy."):
# FANCY EFFECTS on -- a MISSILE LAUNCHER shot and a ROCKET LAUNCHER rocket are drawn by FxPool's missile set (their
# own meshes hidden), pointing along their flight; a client's missile ghost too. Off -- neither is (today's look).

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")

func _fail(msg: String) -> void:
	push_error("[probe] missile_look FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var bad: Array = []
	var me: Node3D = arena.get("player_mech")
	var foe: Node3D = arena.get("_team_mechs")[1][0]
	var slots: Array = []
	for w in ["MissileLauncherLight", "RocketLauncherLight"]:
		var sl := SlotDef.new()
		sl.slot_size = 0
		sl.weapon_scene = load("res://scenes/weapons/%s.tscn" % w)
		slots.append(sl)
	me.call("configure_weapons", slots)
	var fwd := -(me.get("torso") as Node3D).global_transform.basis.z
	fwd.y = 0.0
	foe.global_position = me.global_position + fwd.normalized() * 60.0
	foe.set_physics_process(false)
	(me.get("camera") as Camera3D).look_at(foe.call("center_mass"))
	me.set("locked_target", foe)
	var fx: Node = VFX._fx()
	var ws: Array = me.get_weapons()
	for fancy in [true, false]:
		Game.settings["fancy_effects"] = fancy
		var root: Node = get_tree().current_scene  # where launchers put their shots
		var before := root.get_children().size()
		ws[0].call("_do_fire")
		ws[1].call("_do_fire")
		await get_tree().physics_frame
		await get_tree().process_frame
		var shots: Array = root.get_children().slice(before).filter(func(n): return n is Projectile or n is HomingProjectile)
		var drawn: Array = fx.missiles().map(func(m): return m[0])
		for s in shots:
			var kind := "missile" if s is Projectile else "rocket"
			var mi := s.get_node_or_null("Mesh") as MeshInstance3D
			if fancy and (not drawn.has(s) or (mi != null and mi.visible)):
				bad.append("fancy: the %s isn't drawn as a missile (pooled %s, own mesh %s)" % [kind, drawn.has(s), mi != null and mi.visible])
			if not fancy and drawn.has(s):
				bad.append("plain: the %s is drawn as a missile" % kind)
		if shots.size() < 2:
			bad.append("fancy %s: %d shots in flight (want the missile and the rocket)" % [fancy, shots.size()])
		for s in shots:
			s.queue_free()
		await get_tree().process_frame
	# a client's ghost of a missile wears the look too
	Game.settings["fancy_effects"] = true
	var ghost: Projectile = load("res://scenes/weapons/ProjectileGrey.tscn").instantiate()
	ghost.missile_look = ws[0].get("missile_look") == true
	ghost.is_ghost = true
	arena.add_child(ghost)
	if not fx.missiles().map(func(m): return m[0]).has(ghost):
		bad.append("a missile ghost isn't drawn as a missile")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] missile_look done")
	get_tree().quit(0)
