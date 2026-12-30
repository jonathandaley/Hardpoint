extends Node
# T792 probe (user 2026-12-17: the title reel replayed live from recorded state, not a 66 MB video): nothing for the
# first 7 s on the title (input restarts the wait), then the reel plays behind the logo and buttons, as long as the
# theme; a stage replays with every recorded event finding its node (a game change that breaks a recording: red),
# the recorded deaths happen (Factory: Taurus's ram) and the captured beacon flips (Glacier); afterwards the title
# is the scene again, the network API, loadout and sound are the game's own; a button mid-build leaves no arena;
# GRAPHICS > CINEMATICS off: no reel. Audit 2026-12-24: all of it for a returning player (own bot counts, a map pick
# kept aside after a quick match) in a 5:4 window -- the reel took their 1 v 2 and map, captured the pointer, left the
# match music on, and moved PLAY; their loadout comes back exactly. (T789's video probe, title_video, retired with the video.)

const AttractReel := preload("res://scripts/attract/AttractReel.gd")
const AttractNet := preload("res://scripts/attract/AttractNet.gd")

func _fail(msg: String) -> void:
	push_error("[probe] title_reel FAIL: " + msg)
	get_tree().quit(1)

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _title() -> Node:  # a child of root, the current scene (as the game has it): the reel hands the scene back to it
	var t: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
	get_tree().root.add_child.call_deferred(t)
	await get_tree().process_frame
	get_tree().current_scene = t
	return t

func _recorded(stage: int) -> Dictionary:  # the deaths and captures the recording holds
	var f := FileAccess.open_compressed("res://attract/%s" % AttractReel._files()[stage], FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var r: Dictionary = f.get_var()
	var dead := {}
	for sh in r["shots"]:
		var evs: Array = (sh["pre"] as Array).duplicate()
		for fr in sh["f"]:
			evs.append_array(fr[2])
		for e in evs:
			if e[1] == "_sync_death":
				dead[String(e[0]).get_file()] = true
	return {"map": r["stage"]["map"], "dead": dead}

var _title_node: Node
var _side_effects := {}

func _process(_delta: float) -> void:  # every frame of every reel
	if not is_instance_valid(_title_node) or not _title_node.is_inside_tree() or not _title_node.get_node("AttractReel").playing:
		return
	if Game._want_captured:
		_side_effects["the pointer was captured"] = true
	if SoundManager.current_music() != "theme":
		_side_effects["the music was %s, not the theme" % SoundManager.current_music()] = true
	var at := _play_rect(_title_node)
	if at.position.distance_to(_play_at.position) > 1.0:
		_side_effects["PLAY moved from %s to %s" % [_play_at.position, at.position]] = true

var _play_at: Rect2
func _play_rect(t: Node) -> Rect2:  # in window pixels
	var b := t.get_node("PlayButton") as Control
	return b.get_viewport().get_final_transform() * b.get_global_rect()

func _ready() -> void:
	Game.settings["cinematics"] = true
	get_window().size = Vector2i(1280, 1024)
	Game.loadout["team_size"] = 3
	Game.loadout["sp_bots"] = [1, 2]
	Game.loadout["map_def"] = load("res://resources/maps/Badlands.tres")
	Game.loadout["sp_map_def"] = load("res://resources/maps/Quarry.tres")
	var loadout_before := Game.loadout.duplicate(true)
	var t: Node = await _title()
	_title_node = t
	_play_at = _play_rect(t)
	if t.get_node_or_null("AttractVideo") != null or ResourceLoader.exists("res://video/attract.ogv"):
		_fail("the title still has the 66 MB video")
		return
	var reel := t.get_node_or_null("AttractReel") as AttractReel
	if reel == null:
		_fail("no attract reel on the title")
		return
	var theme: AudioStream = load("res://audio/music/theme.ogg")
	var len := reel.length_s()
	if absf(len - theme.get_length()) > 0.5:
		_fail("the reel is %.1f s, the theme %.1f s" % [len, theme.get_length()])
		return
	var dim := t.get_node("ReelDim") as Control
	var fr := t.get_node("ReelFreeze") as Control
	if dim.get_index() > t.get_node("Logo").get_index() or dim.get_index() > t.get_node("PlayButton").get_index() \
			or dim.mouse_filter != Control.MOUSE_FILTER_IGNORE or fr.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		_fail("the reel's dim isn't under the logo and buttons, or an overlay takes the mouse")
		return
	# the 7 s wait, restarted by the mouse
	await _wait(4.0)
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(100, 100)
	Input.parse_input_event(mm)
	await _wait(5.0)
	if reel.playing:
		_fail("the reel started though the mouse moved 5 s ago")
		return
	await _wait(2.5)
	if not reel.playing:
		_fail("7 s idle and the reel isn't playing")
		return
	await _wait(1.0)
	if not get_tree().get_multiplayer() is AttractNet or get_tree().root.get_node_or_null("Arena") == null:
		_fail("the reel plays with no arena / not on its replay network")
		return
	# a button: the reel and its arena go at once
	reel.stop()
	await get_tree().process_frame
	await get_tree().process_frame
	if get_tree().root.get_node_or_null("Arena") != null or get_tree().current_scene != t \
			or get_tree().get_multiplayer() is AttractNet:
		_fail("stopped, the reel left its arena / the scene / its network behind")
		return
	# whole stages: Factory (Taurus's ram) and Glacier (a capture)
	var stalled := false
	for map in ["Factory", "Glacier"]:  # by name: the reel's order changes (T796)
		var stage := -1
		for i in AttractReel._files().size():
			if AttractReel._files()[i].ends_with("_%s.reel" % map):
				stage = i
		if stage < 0:
			_fail("no %s stage in the reel" % map)
			return
		var want := _recorded(stage)
		reel.stop_at_stage = stage
		reel.misses = 0
		reel.shots_played.clear()
		reel.play()
		var dead := {}
		var flipped := false
		var owners := {}
		var shown_at := [0.0]
		reel.started.connect(func() -> void: shown_at[0] = Time.get_ticks_msec() * 0.001, CONNECT_ONE_SHOT)
		while reel.playing:
			# T816: a 1.5 s stall as the first shot ends (a map build): the next one starts that far in, the music never waits
			if map == "Factory" and not stalled and shown_at[0] > 0.0 and float(reel.get("_shot_end")) - Time.get_ticks_msec() * 0.001 < 0.1:
				stalled = true
				OS.delay_msec(1600)
			var ar := get_tree().root.get_node_or_null("Arena")
			if ar != null and ar.get("hud") != null and ar.get("hud").visible:
				_fail("%s: the arena's HUD (the spawn picker) shows over the reel" % want["map"])  # T800
				return
			for m in get_tree().get_nodes_in_group("mechs"):
				if m.get("is_dead"):
					dead[String(m.name)] = true
			for b in get_tree().get_nodes_in_group("beacons"):
				var o := int(b.get("owner_team"))
				if owners.get(b.get_instance_id(), o) == 1 and o == 0:
					flipped = true
				owners[b.get_instance_id()] = o
			await get_tree().process_frame
		if map == "Factory":
			var took: float = Time.get_ticks_msec() * 0.001 - shown_at[0]
			var want_s := 0.0
			for sh in reel.get("_reels")[stage]["shots"]:
				want_s += float(sh["len"])
			if not stalled or absf(took - want_s) > 0.6:
				_fail("Factory with a 1.6 s stall between its shots took %.1f s, its music is %.1f s" % [took, want_s])  # T816
				return
		if reel.misses > 0:
			_fail("%s: %d recorded events found no node (re-record: tools/attract/record.sh)" % [want["map"], reel.misses])
			return
		if reel.shots_played.is_empty():
			_fail("%s: no shot played" % want["map"])
			return
		for n in want["dead"]:
			if not dead.has(n):
				_fail("%s: %s died in the recording, not in the replay" % [want["map"], n])
				return
		if want["map"] == "Glacier" and not flipped:
			_fail("Glacier: the captured beacon never turned blue")
			return
		print("[probe] title_reel %s: %d shots, deaths %s, misses 0" % [want["map"], reel.shots_played.size(), want["dead"].keys()])
	await get_tree().process_frame
	if get_tree().current_scene != t or get_tree().get_multiplayer() is AttractNet \
			or Game.loadout != loadout_before:
		_fail("after the reel the title isn't the scene, or the network / loadout is still the reel's")
		return
	if not _side_effects.is_empty() or Game.attract:
		_fail("while the reel played: %s%s" % [", ".join(_side_effects.keys()), " (still marked as on)" if Game.attract else ""])
		return
	for b in AudioServer.bus_count:
		if AudioServer.is_bus_mute(b):
			_fail("after the reel the %s bus is still muted" % AudioServer.get_bus_name(b))
			return
	# a button while the first stage is still building
	reel.stop_at_stage = -1
	reel.play()
	await get_tree().process_frame
	reel.stop()
	for i in 12:
		await get_tree().process_frame
	if get_tree().root.get_node_or_null("Arena") != null or get_tree().root.find_child("Arena*", false, false) != null:
		_fail("stopped mid-build, an arena was left behind")
		return
	t.queue_free()
	Game.settings["cinematics"] = false
	var off: Node = await _title()
	await get_tree().process_frame
	if off.get_node_or_null("AttractReel") != null:
		_fail("CINEMATICS off and the title still has the reel")
		return
	Game.settings["cinematics"] = true
	print("[probe] title_reel done (reel %.1f s, theme %.1f s)" % [len, theme.get_length()])
	get_tree().quit(0)
