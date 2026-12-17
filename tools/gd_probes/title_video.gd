extends Node
# T789 probe (user 2026-12-16: "the title screen should have a video that plays if you leave it open for 7s, with the
# buttons still overlayed ... The video length should last as long as the title screen soundtrack."): nothing for the
# first 7 s (input restarts the wait); then the reel plays behind the logo and buttons (which still take clicks), as
# long as the theme to within half a second; GRAPHICS > CINEMATICS off: no reel.

func _fail(msg: String) -> void:
	push_error("[probe] title_video FAIL: " + msg)
	get_tree().quit(1)

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _ready() -> void:
	Game.settings["cinematics"] = true
	var t: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
	add_child(t)
	var v := t.get_node_or_null("AttractVideo") as VideoStreamPlayer
	if v == null or v.stream == null:
		_fail("no attract video on the title")
		return
	if v.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST:  # T791 ("It's blurry"): no smearing when scaled up
		_fail("the video scales up smoothed (blurry), not pixel-sharp")
		return
	await _wait(4.0)
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(100, 100)
	Input.parse_input_event(mm)  # someone at the mouse: the 7 s start again
	await _wait(5.0)
	if v.is_playing() or v.visible:
		_fail("the video started though the mouse moved 5 s ago")
		return
	await _wait(2.5)
	if not v.is_playing() or not v.visible:
		_fail("7 s idle and the video isn't playing")
		return
	var play := t.get_node("PlayButton") as Control
	if v.get_index() > play.get_index() or v.get_index() > t.get_node("Logo").get_index() or v.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		_fail("the video isn't under the logo and buttons, or it takes the mouse")
		return
	var theme: AudioStream = load("res://audio/music/theme.ogg")
	var len := v.get_stream_length()
	if absf(len - theme.get_length()) > 0.5:
		_fail("the video is %.1f s, the theme %.1f s" % [len, theme.get_length()])
		return
	t.queue_free()
	Game.settings["cinematics"] = false
	var off: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
	add_child(off)
	await get_tree().process_frame
	if off.get_node_or_null("AttractVideo") != null:
		_fail("CINEMATICS off and the title still has the video")
		return
	Game.settings["cinematics"] = true
	print("[probe] title_video done (video %.1f s, theme %.1f s)" % [len, theme.get_length()])
	get_tree().quit(0)
