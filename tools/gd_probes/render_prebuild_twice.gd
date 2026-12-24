extends Node
# Probe (audit 2026-12-24): leaving the title and coming back while its reel's first map still builds starts a second
# build beside the first (both under the same Game._arena_loads). Only the newer one's map is kept; the other is freed
# (the later finisher used to overwrite the earlier one's map, which then leaked). Rendered: headless never prebuilds.

func _ready() -> void:
	var before := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var done := [0]
	var build := func(path: String) -> void:
		await Game._prebuild_map(Game._arena_loads, path)
		done[0] += 1
	build.call("res://scenes/maps/Quarry.tscn")
	await get_tree().process_frame
	build.call("res://scenes/maps/MathTemple.tscn")
	while done[0] < 2:
		await get_tree().process_frame
	var kept = Game.get("_prebuilt_map")
	if not is_instance_valid(kept) or String(kept.get_meta("prebuilt_path", "")) != "res://scenes/maps/MathTemple.tscn":
		push_error("[probe] render_prebuild_twice FAIL: kept %s, not the newer build's map" % str(kept))
	if is_instance_valid(kept):
		kept.free()
	Game.set("_prebuilt_map", null)
	await get_tree().process_frame
	var left := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - before
	if left > 0:
		push_error("[probe] render_prebuild_twice FAIL: %d nodes of a replaced map leaked" % left)
		get_tree().quit(1)
		return
	print("[probe] render_prebuild_twice done")
	get_tree().quit(0)
