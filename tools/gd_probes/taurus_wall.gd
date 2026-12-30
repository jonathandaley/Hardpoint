extends Node
# T837 probe (HUMAN_FOUND 2026-12-30: "Taurus got stuck while charging on Quarry."): in the recorded match a bot
# Taurus had an enemy on the far side of a prop and charged into the prop once a second until it died (T769: it sets off
# again after every impact, facing its target). At that recorded spot, enemy where he stood: a wall that stopped
# a charge isn't charged again the same way from the same place -- at most MAX_HITS wall impacts in 25 s, and it
# goes round the prop to him (closing in follows the nav path); it still charges.

const AT := Vector3(-34.6, -3.0, 2.6)
const ENEMY := Vector3(-45.0, -2.7, 5.9)
const MAX_HITS := 3

func _fail(msg: String) -> void:
	push_error("[probe] taurus_wall FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "deathmatch"
	Game.loadout["sp_bots"] = [0, 1]
	Game.loadout["map_def"] = load("res://resources/maps/Quarry.tres")
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		if int(e["peer_id"]) == 0:
			e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Taurus.tres", "weapons": ["res://scenes/weapons/ShotgunLight.tscn", "res://scenes/weapons/ShotgunLight.tscn"]})
			e["difficulty"] = 3
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 10:
		await get_tree().physics_frame
	var bot: Node3D = arena.get("_team_mechs")[1][0]
	var foe: Node3D = arena.get("player_mech")
	if not (bot.get("_abilities") as Array).any(func(ab): return ab.effect_key == "charge"):
		_fail("no Taurus bot on the other team")
		return
	for m in [bot, foe]:
		m.set("max_health", 1.0e6)
		m.set("health", 1.0e6)
		m.set("velocity", Vector3.ZERO)
	bot.global_position = AT
	foe.global_position = ENEMY
	var hits := 0
	var charges := 0
	var was_hit := false
	var was_on := false
	var far := 0.0
	for k in 60 * 25:
		await get_tree().physics_frame
		var on: bool = bot.call("charging")
		var hit: bool = bot.get("lunging") and bot.get("_lunge_hit")
		if on and not was_on:
			charges += 1
		if hit and not was_hit and bot.global_position.distance_to(foe.global_position) > 4.0:  # not a ram
			hits += 1
			print("  wall at %.1f s, %s" % [k / 60.0, bot.global_position])
		was_on = on
		was_hit = hit
		far = maxf(far, bot.global_position.distance_to(AT))
	if charges < 1 or hits > MAX_HITS or far < 7.0:
		_fail("%d charges, %d into a wall in 25 s (want 1+, at most %d), got %.1f m from the spot (want 7+)" % [charges, hits, MAX_HITS, far])
		return
	print("[probe] taurus_wall done (%d charges, %d into a wall, %.1f m from the spot)" % [charges, hits, far])
	get_tree().quit(0)
