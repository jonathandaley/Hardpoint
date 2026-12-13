extends Node
# T739 probe (HUMAN_FOUND 2026-12-12: "team b should see their side as the bottom of the map." / "On badlands, it's
# side to side instead of up and down, and the teams see their sides as different."): on every map, each team's
# minimap (HUD.setup_minimap -> Minimap.face_side) shows its own spawns below the center and the other side's
# above, with from_map still undoing to_map.

func _ready() -> void:
	var bad: Array = []
	var dir := DirAccess.open("res://resources/maps")
	var n := 0
	for f in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var md = load("res://resources/maps/" + f)
		var sp = md.get("scene_path")
		if not sp is String or not ResourceLoader.exists(sp):
			continue
		var map: Node = load(sp).instantiate()
		add_child(map)
		await get_tree().process_frame
		for team in 2:
			var mm: Control = load("res://scripts/Minimap.gd").new()
			mm.size = Vector2(100, 100)
			mm.center = map.get("center")
			mm.half = float(map.get("minimap_half"))
			mm.face_side(map.call("spawn_points", team))
			var own := Vector2.ZERO
			var foe := Vector2.ZERO
			for p in map.call("spawn_points", team):
				own += mm.to_map(p) - mm.size * 0.5
			for p in map.call("spawn_points", 1 - team):
				foe += mm.to_map(p) - mm.size * 0.5
			if own.y <= absf(own.x) or foe.y >= -absf(foe.x) * 0.5:
				bad.append("%s team %d: own spawns at %s, the enemy's at %s from the center (want own below, enemy above)" % [
					f.get_basename(), team, own, foe])
			var w := Vector3(mm.center.x + 13.0, 0.0, mm.center.y - 7.0)
			if mm.from_map(mm.to_map(w)).distance_to(w) > 0.01:
				bad.append("%s team %d: from_map(to_map(%s)) = %s" % [f.get_basename(), team, w, mm.from_map(mm.to_map(w))])
			mm.free()
		map.queue_free()
		await get_tree().process_frame
		n += 1
	if n < 10:
		bad.append("only %d maps checked" % n)
	if not bad.is_empty():
		push_error("[probe] minimap_sides FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] minimap_sides done (%d maps, both teams: own side at the bottom)" % n)
	get_tree().quit(0)
