extends Node
# T681 probe (user 2026-12-10: "make sure the long names fit in the display (kanchenjunga doesn't, and avalanche
# might not either). The names are good, just make the space work." -- "Mech picker in hangar, may other places too"):
# with a Kanchenjunga squad, every visible label / button showing its name (or AVALANCHE) -- hangar squad lineup,
# mech page list, the mech page's name, the match's start pick, the HUD ability line -- draws its text inside its
# own box, its parent's and the 640 x 360 screen; the mech page's name and its (i) stop short of the 3D preview.
# Renders: tools/art/long_names*.tscn -> docs/review/T681.

const K := "res://resources/mechs/Kanchenjunga.tres"
var bad: Array = []

func _check(root: Node, where: String) -> int:
	var n := 0
	var vp := get_viewport().get_visible_rect()
	for c in root.find_children("*", "Control", true, false):
		if not (c is Label or c is Button) or not (c as Control).is_visible_in_tree():
			continue
		var text: String = c.text
		if not (text.contains("KANCHENJUNGA") or text.contains("AVALANCHE")):
			continue
		n += 1
		var f: Font = c.get_theme_font("font")
		var fs: int = c.get_theme_font_size("font_size")
		var w := 0.0
		for line in text.split("\n"):
			w = maxf(w, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		var r: Rect2 = (c as Control).get_global_rect()
		var x0 := r.position.x
		if c is Button or (c is Label and (c as Label).horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER):
			x0 = r.get_center().x - w * 0.5
		var span := Rect2(x0, r.position.y, w, r.size.y)
		var p := (c as Control).get_parent() as Control
		if w > r.size.x + 1.0 or x0 < vp.position.x - 0.5 or span.end.x > vp.end.x + 0.5 \
				or (p != null and not (p is ScrollContainer) and p.get_global_rect().size.x > 0.0 and (x0 < p.get_global_rect().position.x - 1.0 or span.end.x > p.get_global_rect().end.x + 1.0)):
			bad.append("%s: \"%s\" (%s) draws %.0f px over x %.0f-%.0f in a box %s" % [where, text.replace("\n", " / "), c.name, w, x0, span.end.x, str(r)])
	return n

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.loadout["squad"] = [K, K, K, K, K]
	Game.loadout["mech_def"] = load(K)
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 5:
		await get_tree().process_frame
	var seen := _check(h, "hangar squad")
	h.call("_show_detail_screen", 0)
	Game.loadout["mech_def"] = load(K)
	h.call("_update_mech_panel")
	for i in 4:
		await get_tree().process_frame
	for b in h.find_children("Roster_Kanchenjunga", "Button", true, false):
		var sc := b.get_parent()
		while sc != null and not (sc is ScrollContainer):
			sc = sc.get_parent()
		if sc != null:
			(sc as ScrollContainer).ensure_control_visible(b)
	for i in 3:
		await get_tree().process_frame
	seen += _check(h, "hangar mech page")
	var name_l: Label = h.get("mech_name_label")
	var info: Control = name_l.get_node("MechInfo")
	var prev: Control = h.get("_diorama_container")
	if info.get_global_rect().end.x > prev.get_global_rect().position.x + 0.5:
		bad.append("the mech page's name + (i) reach x %.0f, under the preview from %.0f" % [info.get_global_rect().end.x, prev.get_global_rect().position.x])
	h.queue_free()
	await get_tree().process_frame
	Game.loadout["team_size"] = 2
	Game.loadout["mode"] = "beacons"
	Game.setup_sp_match()
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(arena)
	for i in 20:
		await get_tree().process_frame
	seen += _check(arena.get("hud"), "start pick")
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 30:
		await get_tree().physics_frame
	seen += _check(arena.get("hud"), "HUD")
	if seen < 14:
		bad.append("only %d labels with the names seen (5 lineup + list + page + 5 start pick + ability: want 14+)" % seen)
	if not bad.is_empty():
		push_error("[probe] long_names FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] long_names done (%d labels with KANCHENJUNGA / AVALANCHE)" % seen)
	get_tree().quit(0)
