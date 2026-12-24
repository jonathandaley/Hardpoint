extends Node
# T161 probe: the single-player pause (Arena._toggle_pause sets get_tree().paused)
# must freeze the match -- match clock, bots, beacons -- while the pause menu
# still works. Pre-T161 Arena set itself PROCESS_MODE_ALWAYS and every child
# inherited it, so pausing froze nothing. Audit 2026-12-24: also in a match that isn't paused (MP), Esc on the AUDIO
# page goes back to the menu, not out of it.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # the probe itself must run while paused
	Game.mp_active_match["roster"] = []      # Arena sets up SP from the loadout (T184)
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):  # T187: keep slot 0, as a player would
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 180:  # let the match start and bots get moving
		await get_tree().physics_frame
	var match_node: Node = arena.get_node_or_null("BeaconMatch")
	var before := _state(arena, match_node)
	arena.call("_toggle_pause")  # exactly what Esc does
	for i in 120:
		await get_tree().physics_frame
	var during := _state(arena, match_node)
	var moved: Array = []
	for k in before:
		if k != "elapsed" and (before[k] as Vector3).distance_to(during[k]) > 0.01:
			moved.append(k)
	if absf(float(during["elapsed"]) - float(before["elapsed"])) > 0.001:
		push_error("[probe] sp_pause: match clock ran while paused (%.2f -> %.2f s)" % [before["elapsed"], during["elapsed"]])
	if not moved.is_empty():
		push_error("[probe] sp_pause: mechs moved while paused: %s" % str(moved))
	if not arena.get_node("PauseMenu").visible:
		push_error("[probe] sp_pause: pause menu not shown")
	# T778 (HUMAN_FOUND 2026-12-16: "Audio settings should be available in pause menu."): AUDIO opens the AUDIO page
	# over the paused match, its sliders work paused, Esc backs out to the pause menu (still paused)
	var pm: Node = arena.get_node("PauseMenu")
	var ab := pm.find_child("AudioButton", true, false) as Button
	if ab == null:
		push_error("[probe] sp_pause: no AUDIO on the pause menu")
	else:
		ab.pressed.emit()
		await get_tree().process_frame
		var page := pm.find_child("AudioPage", true, false) as Control
		var sl: HSlider = page.find_child("VolMusic", true, false).get_node("Slider") if page != null else null
		if page == null or not page.is_visible_in_tree() or sl == null:
			push_error("[probe] sp_pause: AUDIO didn't open the audio page over the pause menu")
		else:
			var keep := sl.value
			sl.value = 0.3
			var bi := AudioServer.get_bus_index("Music")
			if absf(AudioServer.get_bus_volume_db(bi) - linear_to_db(0.3)) > 0.01:
				push_error("[probe] sp_pause: the music slider did nothing while paused")
			sl.value = keep
			var back := InputEventAction.new()
			back.action = "ui_cancel"
			back.pressed = true
			Input.parse_input_event(back)
			for i in 10:
				await get_tree().physics_frame
			if pm.find_child("PauseAudio", true, false) != null or not get_tree().paused or not (pm.get_node("Panel") as Control).visible:
				push_error("[probe] sp_pause: Esc on the audio page didn't return to the (still paused) pause menu")
		# the same in MP: the tree runs on under the menu, and Arena gets the Esc first
		get_tree().paused = false
		ab.pressed.emit()
		await get_tree().process_frame
		var mp_esc := InputEventAction.new()
		mp_esc.action = "ui_cancel"
		mp_esc.pressed = true
		Input.parse_input_event(mp_esc)
		for i in 10:
			await get_tree().process_frame
		if not pm.visible or pm.find_child("PauseAudio", true, false) != null or not (pm.get_node("Panel") as Control).visible:
			push_error("[probe] sp_pause: in an unpaused (MP) match Esc on the audio page closed the whole menu (menu %s, page %s)" % [
				pm.visible, pm.find_child("PauseAudio", true, false) != null])
			arena.call("_on_pause_resume")
			arena.call("_toggle_pause")
		get_tree().paused = true
		during = _state(arena, match_node)
	var esc := InputEventAction.new()  # resume the way a player does: Esc while paused
	esc.action = "ui_cancel"
	esc.pressed = true
	Input.parse_input_event(esc)
	for i in 30:
		await get_tree().physics_frame
	if get_tree().paused or arena.get_node("PauseMenu").visible:
		push_error("[probe] sp_pause: Esc while paused did not resume")
	if float(_state(arena, match_node)["elapsed"]) <= float(during["elapsed"]):
		push_error("[probe] sp_pause: match clock did not resume")
	print("[probe] sp_pause done (moved while paused: %d, clock %.2f -> %.2f)" % [moved.size(), before["elapsed"], during["elapsed"]])
	get_tree().paused = false
	get_tree().quit(0)

func _state(arena: Node, match_node: Node) -> Dictionary:
	var d := {"elapsed": match_node.get("elapsed") if match_node != null else 0.0}
	for m in get_tree().get_nodes_in_group("mechs"):
		d[m.name] = (m as Node3D).global_position
	return d
