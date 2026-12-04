extends Node
# T628 probe (HUMAN_FOUND 2026-12-03: "It looks like the enemy beacon bar is shrinking from the right and then being
# moved to the right. It should shrink from the left toward the right, and the right edge should stay constant."):
# the score bars sit by the player's side -- own team left (its color, its alive count under it), the enemy right --
# for a player on team 0 or team 1, and the enemy's bar loses width from its left with its right edge fixed.

func _fail(msg: String) -> void:
	push_error("[probe] score_bars FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 1
	Game.loadout["mode"] = "beacons"
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 5:
		await get_tree().physics_frame
	var hud: Node = arena.get("hud")
	var match_node: Node = hud.get("_match")
	var limit := float(match_node.get("score_limit"))
	var bad: Array = []
	for pt in [0, 1]:
		var enemy: int = 1 - pt
		Game.local_team = pt
		hud.set("_player_team", pt)
		hud.call("setup_beacon_bars", get_tree().get_nodes_in_group("beacons"))
		var scores: Array = match_node.get("scores")
		scores[pt] = limit
		scores[enemy] = limit
		await get_tree().process_frame
		var bars: Array = hud.get("_score_bars")
		var right0: float = (bars[1]["fg"] as ColorRect).get_global_rect().end.x
		scores[enemy] = limit * 0.5
		await get_tree().process_frame
		var own_r := (bars[0]["fg"] as ColorRect).get_global_rect()
		var foe_r := (bars[1]["fg"] as ColorRect).get_global_rect()
		if own_r.position.x > foe_r.position.x:
			bad.append("team %d: own bar right of the enemy's" % pt)
		if not (bars[0]["fg"] as ColorRect).color.is_equal_approx(Game.team_color(pt)):
			bad.append("team %d: the left bar isn't ours (color %s)" % [pt, (bars[0]["fg"] as ColorRect).color])
		if absf(foe_r.end.x - right0) > 0.5:
			bad.append("team %d: the enemy bar's right edge moved %.1f -> %.1f" % [pt, right0, foe_r.end.x])
		if absf(foe_r.size.x - float(bars[1]["max_w"]) * 0.5) > float(bars[1]["max_w"]) * 0.1:
			bad.append("team %d: the enemy bar at half score is %.0f of %.0f wide" % [pt, foe_r.size.x, float(bars[1]["max_w"])])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] score_bars done (own left, enemy right, its right edge fixed -- on team 0 and team 1)")
	get_tree().quit(0)
