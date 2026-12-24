extends Node
# T748 probe (user: "some buttons overlap"): every UI screen and sub-page -- title, the hangar's squad / detail /
# pilot / presets / find match / single-player map pages, the lobby as host, settings (every tab), the
# pause menu, MP entry, the tutorial list; the lobby also with Bot Fill off and with a full 5v5 LAN -- laid out at the 640x360 base (stretch canvas_items, so the same at
# every window size). No two visible buttons / inputs (spin boxes, sliders, text fields) may overlap, no text may run over one,
# and none may run off the screen (a parent / child pair aside), clipped to the
# containers that clip them. A panel drawn over a button hides it (a modal over the lineup is fine).
# The lobby's rows line up in columns that stay on the screen whatever the names (and [RDY] with them).
# Settings keeps a margin on every page, and its first page fits without scrolling.
# On demand, rendered: xvfb-run ... godot --path . --audio-driver Dummy res://tools/gd_probes/ui_overlap.tscn -- <dir>
# saves a PNG of each page.

const MIN_OVERLAP_PX := 4.0  # px^2 of shared area at the 640x360 base

var _hits: Array = []
var _counts: Array = []
var _shots := ""  # "screen buttons" -- proof each page was really laid out

func _fail(msg: String) -> void:
	push_error("[probe] ui_overlap: " + msg)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _rect(c: Control) -> Rect2:
	var r := c.get_global_rect()
	var p := c.get_parent()
	while p != null:
		if p is Control and (p as Control).clip_contents:
			r = r.intersection((p as Control).get_global_rect())
		p = p.get_parent()
	return r

## A panel drawn after `under` (later in the tree), holding `over` and covering `area`, hides `under` there
## (a modal over the hangar lineup is not an overlap).
func _hidden_by_panel(under: Control, over: Control, area: Rect2) -> bool:
	var p := over.get_parent()
	while p != null and p is Control:
		var c := p as Control
		if not c.is_ancestor_of(under) and c.mouse_filter == Control.MOUSE_FILTER_STOP \
				and c.get_global_rect().encloses(area) and under.is_greater_than(c) == false:
			return true
		p = p.get_parent()
	return false

func _label(b: Control) -> String:
	return "%s'%s'" % [b.name, String(b.get("text") if b.get("text") != null else "").left(16)]

func _scan(screen: String, root: Node) -> void:
	await _frames(3)
	if _shots != "":  # rendered runs (xvfb): -- <dir> saves a PNG per page
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_shots, screen.replace("/", "_")])
	var bs: Array = []
	for b in root.find_children("*", "Control", true, false):
		var c := b as Control
		if not (c is BaseButton or c is LineEdit or (c is Range and not c is ScrollBar and not c is ProgressBar)):
			continue
		if c.is_visible_in_tree() and _rect(c).get_area() > 0.0:
			bs.append(c)
	_counts.append("%s %d" % [screen, bs.size()])
	var screen_r := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	for c in bs:
		if not screen_r.grow(1.0).encloses(_rect(c)):
			_hits.append("%s: %s runs off the screen (%s)" % [screen, _label(c), str(_rect(c))])
	for l in root.find_children("*", "Label", true, false):  # text over a control (a list that outgrew its box)
		var lc := l as Label
		if not lc.is_visible_in_tree() or lc.text.strip_edges() == "":
			continue
		var lr := _rect(lc)
		var ink := Rect2(lr.position, Vector2(minf(lr.size.x, lc.get_minimum_size().x), lr.size.y))  # the text, not the stretch
		for c in bs:
			if c.is_ancestor_of(lc) or lc.get_parent() == c.get_parent() and lc.get_parent() is Container \
					or _rect(c).encloses(ink):
				continue  # a control's own label / its row neighbor (laid out by the row) / a caption on its hit area
			var x := ink.intersection(_rect(c))
			if x.get_area() >= MIN_OVERLAP_PX * 4.0 and not _hidden_by_panel(lc, c, x) and not _hidden_by_panel(c, lc, x):
				_hits.append("%s: label '%s' over %s (%.0fx%.0f px)" % [screen, lc.text.left(16), _label(c), x.size.x, x.size.y])
	for i in bs.size():
		for j in range(i + 1, bs.size()):
			var a: Control = bs[i]
			var b: Control = bs[j]
			if a.is_ancestor_of(b) or b.is_ancestor_of(a):
				continue
			var x := _rect(a).intersection(_rect(b))
			if x.get_area() >= MIN_OVERLAP_PX and not _hidden_by_panel(a, b, x) and not _hidden_by_panel(b, a, x):
				_hits.append("%s: %s overlaps %s (%.0fx%.0f px)" % [screen, _label(a), _label(b), x.size.x, x.size.y])
	# every tab of every TabContainer
	for t in root.find_children("*", "TabContainer", true, false):
		var tc := t as TabContainer
		if not tc.is_visible_in_tree() or tc.has_meta("_scanned"):
			continue
		tc.set_meta("_scanned", true)
		var was := tc.current_tab
		for k in tc.get_tab_count():
			if k != was:
				tc.current_tab = k
				await _scan("%s/tab%d" % [screen, k], root)
		tc.current_tab = was

func _open(path: String) -> Node:
	var n: Node = load(path).instantiate()
	get_tree().root.add_child(n)
	get_tree().current_scene = n
	await _frames(3)
	return n

func _close(n: Node) -> void:
	get_tree().current_scene = null
	n.queue_free()
	await _frames(2)

func _press(root: Node, method: String, args := []) -> void:
	root.callv(method, args)
	await _frames(2)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.has_profile = true
	if not OS.get_cmdline_user_args().is_empty():
		_shots = OS.get_cmdline_user_args()[0]
		DirAccess.make_dir_recursive_absolute(_shots)
	await _frames(1)
	for p in ["res://scenes/ui/TitleScreen.tscn", "res://scenes/ui/Settings.tscn", "res://scenes/ui/MPEntry.tscn",
			"res://scenes/ui/TutorialIndex.tscn"]:
		var n := await _open(p)
		await _scan(p.get_file().get_basename(), n)
		if n.name == "Settings":
			if (n.get_node("Scroll") as ScrollContainer).get_v_scroll_bar().visible:
				_hits.append("Settings: the first page scrolls (its last row is cut off)")
			for page in ["", "ControlsPage", "GraphicsPage", "AudioPage"]:
				if page != "":
					(n.get_node(page) as Control).visible = true
					await _scan(page, n.get_node(page))
				var root: Node = n if page == "" else n.get_node(page)
				var box := root.find_children("*", "ScrollContainer", true, false)[0].get_child(0) as Control
				if page == "ControlsPage" and (box.get_parent() as ScrollContainer).get_v_scroll_bar().visible:
					_hits.append("Settings ControlsPage: it scrolls (its last row is cut off)")
				if box.global_position.x < 16.0:
					_hits.append("Settings %s: no left margin (%d px)" % [page, roundi(box.global_position.x)])
		await _close(n)
	var h := await _open("res://scenes/ui/Hangar.tscn")
	await _scan("hangar_squad", h)
	await _press(h, "_on_presets_pressed")
	await _scan("hangar_presets", h)
	await _press(h, "_on_preset_close_pressed")
	await _press(h, "_on_matchmaking_pressed")
	await _scan("find_match", h)
	await _press(h, "_on_find_sp_pressed")
	await _scan("find_sp_maps", h)
	await _press(h, "_on_find_cancel_pressed")
	await _press(h, "_on_slot_btn_pressed", [0])
	await _scan("hangar_detail", h)
	await _press(h, "_open_weapon_table")
	await _scan("weapon_table", h)
	h.get("_weapon_table").queue_free()
	await _press(h, "_on_back_pressed")
	await _press(h, "_show_tab", [1])
	await _scan("hangar_pilot", h)
	await _close(h)
	Game.lobby_hangar = true  # the lobby's own trip: BACK TO LOBBY in place of FIND MATCH
	h = await _open("res://scenes/ui/Hangar.tscn")
	await _scan("hangar_from_lobby", h)
	await _close(h)
	Game.lobby_hangar = false
	Game.mp_lobby = {"peers": {}, "bot_fill": true, "team_size": 1, "mode": "beacons", "map_path": "res://resources/maps/MathTemple.tres", "match_seed": 0}
	var lobby := await _open("res://scenes/ui/Lobby.tscn")
	Game.mp_lobby["peers"][multiplayer.get_unique_id()] = lobby.call("_local_peer_meta")
	Game.mp_lobby["peers"][77] = {"pilot_name": "Guest", "squad": [], "ready": true}
	Game.broadcast_lobby()
	await _scan("lobby", lobby)
	lobby.get_node("HostControls/BotFillRow/BotFillCheck").button_pressed = false  # T507's per-side bot counts
	await _scan("lobby_no_bot_fill", lobby)
	for k in 9:  # a full 5v5 LAN
		Game.mp_lobby["peers"][100 + k] = {"pilot_name": "Pilot%d" % k, "squad": [], "ready": k % 2 == 0}
	Game.broadcast_lobby()
	await _scan("lobby_full", lobby)
	var big := ["Kanchenjunga", "Kestrel", "Hippogriff", "Pegasus", "Vesuvius"].map(func(m): return {"mech": "res://resources/mechs/%s.tres" % m, "weapons": []})
	var pilots := ["ScrapyardSally", "WWWWMMMMWWWWMMMM", "Al", "Hammerhead Henry"]
	Game.mp_lobby["peers"] = {}
	for k in 4:
		Game.mp_lobby["peers"][100 + k] = {"pilot_name": pilots[k], "squad": big if k != 2 else big.slice(1, 2), "elo": 1000 + 111 * k,
			"ready": k % 2 == 1, "hangar": k == 0, "team_pref": k - 2}
	Game.broadcast_lobby()
	await _scan("lobby_long_names", lobby)
	var cols: Array = []
	for row in lobby.get("_peer_list").get_children():
		var xs: Array = row.get_children().map(func(l): return roundi((l as Control).global_position.x))
		var end: float = (row.get_child(-1) as Control).get_global_rect().end.x
		if end > 632.0:
			_hits.append("lobby: the row of '%s' ends at x %d of 640" % [(row.get_child(0) as Label).text, roundi(end)])
		if not cols.is_empty() and xs != cols:
			_hits.append("lobby: the row of '%s' is out of line (columns at %s, the first row's %s)" % [(row.get_child(0) as Label).text, xs, cols])
		cols = xs if cols.is_empty() else cols
	await _close(lobby)
	var pm := await _open("res://scenes/ui/PauseMenu.tscn")
	pm.set("visible", true)  # a CanvasLayer, hidden until paused
	await _scan("pause", pm)
	await _close(pm)
	for s in _hits:
		_fail(s)
	for c in _counts:
		if c.ends_with(" 0"):
			_fail("no visible buttons on %s (the walk broke)" % c)
	print("[probe] ui_overlap done (%d overlaps; buttons per page: %s)" % [_hits.size(), ", ".join(_counts)])
	get_tree().quit(0)
