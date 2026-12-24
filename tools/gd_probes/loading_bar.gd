extends Node
# T752 probe (user 2026-12-14: "There's currently no smooth transition from lobby to match, so anything that takes a
# bit should have a loading bar."): an SP match started the real way (Game.start_sp_match): a loading screen is up
# from the same frame, on top of everything; its bar only moves forward and ends full; it covers the arena's build
# and stays until the bots' nav bake is in; then it goes and the match is there. Audit 2026-12-24: ENTER, SPACE or
# TAB + ENTER behind it never press PLAY a second time (it restarted the load).

func _fail(msg: String) -> void:
	push_error("[probe] loading_bar FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# the scene change frees the current scene: hand that role to a stand-in so the probe lives on
	var stand_in := Node.new()
	get_tree().root.add_child.call_deferred(stand_in)
	await get_tree().process_frame
	get_tree().current_scene = stand_in
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "beacons"
	var plays := [0]
	var play := Button.new()  # the hangar's PLAY, focused by the click that started the match
	play.pressed.connect(func() -> void: plays[0] += 1)
	stand_in.add_child(play)
	play.grab_focus()
	Game.start_sp_match()
	for k in [KEY_ENTER, KEY_SPACE, KEY_TAB, KEY_ENTER]:
		for down in [true, false]:
			var e := InputEventKey.new()
			e.keycode = k
			e.physical_keycode = k
			e.pressed = down
			Input.parse_input_event(e)
		Input.flush_buffered_events()
	if plays[0] != 0:
		_fail("ENTER behind the loading screen pressed PLAY %d times more" % plays[0])
		return
	var ls = Game.get("loading")
	if ls == null or not is_instance_valid(ls) or not ls.is_inside_tree():
		_fail("no loading screen the moment the match starts")
		return
	if int(ls.get("layer")) < 100:
		_fail("loading screen layer %d: not on top" % int(ls.get("layer")))
		return
	var last := 0.0
	var saw_arena_under := false
	var gone_at := -1
	for i in 3000:
		await get_tree().process_frame
		var arena := get_tree().current_scene
		var is_arena := arena != null and arena.name == "Arena"
		if not is_instance_valid(ls):
			gone_at = i
			if not is_arena:
				_fail("the loading screen went before the arena was in")
				return
			var region = arena.get("_nav_region")
			if region != null and (region.is_baking() or region.navigation_mesh.get_polygon_count() == 0):
				_fail("the loading screen went before the bots' nav bake was in")
				return
			break
		var p: float = ls.call("progress")
		if p + 0.0001 < last:
			_fail("the bar ran backward (%.2f -> %.2f)" % [last, p])
			return
		last = p
		if is_arena:
			saw_arena_under = true
	if gone_at < 0:
		_fail("the loading screen never went")
		return
	if not saw_arena_under:
		_fail("the arena was never built under the loading screen (it showed the build's frozen frame)")
		return
	if DisplayServer.get_name() == "headless" and int(Game.get("threaded_loads")) != 0:
		_fail("T758: %d threaded loads under --headless (the dummy renderer's RIDs aren't thread-safe)" % int(Game.get("threaded_loads")))
		return
	if last < 0.99:
		_fail("the bar ended at %.2f" % last)
		return
	print("[probe] loading_bar done (gone after %d frames, bar %.2f)" % [gone_at, last])
	get_tree().quit(0)
