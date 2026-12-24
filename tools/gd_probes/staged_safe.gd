extends Node
# A mech riding its drop pod isn't in play (T754), but blasts find mechs by distance, not collision (audit 2026-12-24:
# an avalanche took a staged mech from 60 to 7 HP and froze it; a splash killed one). An Everest is dropping in at 6 m
# from an enemy: an avalanche landing, a missile's splash, an orbital strike, a direct hit, fire and frost
# all leave its health, shield, frost and hit strength alone. Landed, the same blast hurts it; and a self-destruct in the
# pod still kills.

const DECK_Y := 400.0

var arena: Node

func _t(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	arena = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	get_tree().current_scene = arena
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	await _t(10)
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var x := BoxShape3D.new()
	x.size = Vector3(400, 2, 400)
	c.shape = x
	b.add_child(c)
	arena.add_child(b)
	b.global_position = Vector3(0, DECK_Y - 1.0, 0)
	for side in 2:
		for m in arena.get("_team_mechs")[side]:
			var idle := InputSource.new()
			add_child(idle)
			m.call("set_input_source", idle)
			m.global_position = Vector3(100, DECK_Y + 0.5, 100.0 + 20.0 * side)
	var s: Node3D = arena.get("_team_mechs")[0][0]
	s.global_position = Vector3(6, DECK_Y + 0.05, 0)
	var t: Node3D = arena.call("_spawn_one_mech", load("res://resources/mechs/Everest.tres"), 1, 1, 2, [], "Fresh", 0)
	arena.call("_refresh_team_bars", 1)
	t.global_position = Vector3(0, DECK_Y + 0.05, 0)
	arena.call("_begin_drop", t, 3.0)
	await _t(5)
	var bad: Array = []
	if not t.get_meta("staged", false):
		bad.append("setup: not staged")
	var gun: Node3D = (s.call("get_weapons") as Array)[0]
	var shield: Node = t.get("_shield")
	var hits := {
		"an avalanche": func() -> void: s.call("_stomp_land"),
		"a splash": func() -> void: _burst("ProjectileGrey", t, s),
		"an orbital strike": func() -> void: _orbital(t.global_position, s),
		"a direct hit": func() -> void: t.call("take_damage", 10.0, gun),
		"fire": func() -> void: t.call("ignite", 2.0, 30.0, gun),
		"frost": func() -> void: t.call("frost", 0.5, 0.5),
		"a hit on its shield": func() -> void: shield.call("take_damage", 20.0, gun),
	}
	for h in hits:
		var hp: float = t.get("health")
		var sh: float = shield.get("shield_hp")
		(hits[h] as Callable).call()
		await _t(20)
		if float(t.get("health")) < hp or float(shield.get("shield_hp")) < sh:
			bad.append("%s took %.1f health, %.1f shield off a mech in its pod" % [h, hp - float(t.get("health")), sh - float(shield.get("shield_hp"))])
		if float(t.get("frost_lv")) > 0.0 or float(t.get("slow_s")) > 0.0 or float(t.get("burn_s")) > 0.0:
			bad.append("%s left it frosted %.2f, weakened %.1f s, burning %.1f s" % [h, t.get("frost_lv"), t.get("slow_s"), t.get("burn_s")])
		t.set("health", t.get("max_health"))
		shield.set("shield_hp", shield.get("max_shield_hp"))
		t.set("frost_lv", 0.0)
		t.set("slow_s", 0.0)
		t.set("burn_s", 0.0)
	if t.get_meta("staged", false) != true:
		bad.append("setup: it landed before the blasts were done")
	await _t(120)
	if t.get_meta("staged", false):
		bad.append("setup: it never landed")
	var hp1: float = t.get("health")
	s.call("_stomp_land")
	if float(t.get("health")) >= hp1 or float(t.get("frost_lv")) < 1.0:
		bad.append("landed, an avalanche did nothing to it")
	t.set("health", 100.0)
	arena.call("_begin_drop", t, 3.0)
	await _t(3)
	t.set("owner_peer_id", 77)
	arena.call("_self_destruct", 77)
	if not t.get("is_dead"):
		bad.append("a self-destruct in the pod did nothing")
	if not bad.is_empty():
		push_error("[probe] staged_safe FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] staged_safe done")
	get_tree().quit(0)

func _burst(scene: String, t: Node3D, s: Node3D) -> void:
	var p: Node3D = load("res://scenes/weapons/%s.tscn" % scene).instantiate()
	p.set("splash_radius", 8.0)
	p.set("splash_damage", 50.0)
	p.set("team", s.get("team"))
	arena.add_child(p)
	p.global_position = t.global_position + Vector3(0, 1, 2)
	p.call("_splash", null)
	p.queue_free()

func _orbital(at: Vector3, s: Node3D) -> void:
	var w: Node3D = load("res://scenes/weapons/OrbitalStrikeHeavy.tscn").instantiate()
	w.set("owner_mech", s)
	s.add_child(w)
	w.call("_land", at, int(s.get("team")))
	w.queue_free()
