extends Node
# Audit 2026-12-24: the aim added up event.relative, which the engine scales to the 640x360 canvas, so a maximized
# 1080p window aimed a third slower than the default 1280x720 one and 1440p half as fast. The same mouse movement
# turns the same amount in every window, and the default window feels as it did (300 counts: 150). A render_ probe:
# the headless display never captures the mouse.

func _ready() -> void:
	var src: Node = preload("res://scripts/PlayerInputSource.gd").new()
	add_child(src)
	var bad := 0
	for sz: Vector2i in [Vector2i(1280, 720), Vector2i(640, 360), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(1280, 1024)]:
		get_window().size = sz
		for i in 3:
			await get_tree().process_frame
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		for i in 3:
			await get_tree().process_frame
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			push_error("[probe] render_mouse_sens FAIL: the mouse isn't captured (no display?)")
			get_tree().quit(1)
			return
		src.call("get_look_delta")  # drop the capture's own motion
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(300, -120)  # as the window system sends it: both in window pixels
		ev.screen_relative = ev.relative
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
		var got: Vector2 = src.call("get_look_delta")
		print("[probe] window %s (is %s): look %s" % [sz, get_window().size, got])
		if got.distance_to(Vector2(150, -60)) > 0.5:
			bad += 1
			push_error("[probe] render_mouse_sens FAIL: window %s: 300 counts turned %s, want (150, -60)" % [sz, got])
	print("[probe] render_mouse_sens done")
	get_tree().quit(1 if bad > 0 else 0)
