extends Node
# Playtest 2026-12-30: closing the game while a map builds on its worker thread (the loading screen, the title reel
# between stages) never ended: the worker waits for the main thread to serve its RenderingServer calls, the engine's
# exit for the worker. Needs a real renderer (headless builds no map ahead). Red: the runner's timeout.

func _ready() -> void:
	Game._prebuild_map(Game._arena_loads, "res://scenes/maps/%s.tscn" % "Glacier")
	for i in 3:
		await get_tree().process_frame
	if Game._prebuilt_map != null:
		push_error("[probe] render_quit_loading FAIL: setup: the map was built before the quit")
		get_tree().quit(1)
		return
	print("[probe] render_quit_loading done (quit mid-build; a hang here is the bug)")
	get_tree().quit(0)
