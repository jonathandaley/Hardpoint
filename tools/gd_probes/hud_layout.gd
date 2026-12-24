extends Node
# Probe (layout audit 2026-12-24): the match HUD at 16:9, 16:10, 4:3 and 21:9 -- the score bars clear the health bar; the
# orbital strike's banner clears the health / shield bars and the alive counts, on top of its map, with no toast across
# it; names over bunched-up enemies never print over each other (and at least one is up); pickup / tracer messages
# stand clear of the own mech; the mech picker's names stand on one line whatever each mech carries.

const SHAPES := {"16:9": Vector2i(1280, 720), "16:10": Vector2i(1152, 720), "4:3": Vector2i(960, 720), "21:9": Vector2i(1680, 720)}
var _failed := false

func _fail(msg: String) -> void:
	push_error("[probe] hud_layout FAIL: " + msg)
	_failed = true

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _ink(l: Label) -> Rect2:  # the text, not the box it stands in
	var r := l.get_global_rect()
	var w := minf(l.get_minimum_size().x, r.size.x) if l.autowrap_mode == TextServer.AUTOWRAP_OFF \
		else minf(l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x, r.size.x)
	var x := r.position.x
	if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
		x += (r.size.x - w) * 0.5
	elif l.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
		x += r.size.x - w
	return Rect2(x, r.position.y + 2.0, w, r.size.y - 4.0)  # a line box has empty room above and below the letters

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await _frames(1)
	Game.settings["cinematics"] = true
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 5
	Game.loadout["mode"] = "beacons"
	Game.loadout["squad"] = ["Everest", "Hippogriff", "Vesuvius", "Pegasus", "Kanchenjunga"].map(func(n): return "res://resources/mechs/%s.tres" % n)
	Game.shoulder = 0.0
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(arena)
	await _frames(5)
	var hud: Node = arena.get("hud")
	var ys := {}
	for b in (hud.get("_squad_picker") as Node).find_child("MechCards", true, false).find_children("*", "Button", true, false):
		if b.name != "Pick":
			ys[roundi((b as Control).global_position.y)] = (b as Button).text
	if ys.size() != 1:
		_fail("the picker's mech names stand at different heights: %s" % ys)
	hud.squad_slot_selected.emit(0)
	await _frames(1)
	hud.spawn_selected.emit(0)
	await _frames(20)
	var me: Node3D = arena.get("player_mech")
	var foes: Array = arena.get("_team_mechs")[1 - int(me.get("team"))]
	for m in get_tree().get_nodes_in_group("mechs"):
		m.set("invincible", true)
		m.process_mode = Node.PROCESS_MODE_INHERIT if m == me else Node.PROCESS_MODE_DISABLED
	var fwd := -me.global_basis.z.normalized()
	for i in foes.size():
		foes[i].global_position = me.global_position + fwd * (30.0 + i) + me.global_basis.x.normalized() * (i - 2) * 2.5
	for shape in SHAPES:
		get_window().size = SHAPES[shape]
		await _frames(5)
		var health := (hud.get_node("HealthBarBG") as Control).get_global_rect()
		var shield := (hud.get_node("ShieldBarBG") as Control).get_global_rect()
		for e in hud.get("_score_bars"):
			if (e["bg"] as Control).get_global_rect().intersects(health):
				_fail("%s: a score bar lies over the health bar" % shape)
		var up: Array = (hud.get("_name_tags") as Array).filter(func(t): return t.visible)
		if up.is_empty():
			_fail("%s: no name over five enemies in view" % shape)
		for i in up.size():
			for j in i:
				if _ink(up[i]).intersects(_ink(up[j])):
					_fail("%s: '%s' prints over '%s'" % [shape, up[i].text, up[j].text])
		hud.call("pickup_toast", "DAMAGE x1.5  (10 s)", Color(1.0, 0.25, 0.2))
		hud.call("tracer_notice", true)
		await _frames(2)
		var cam := get_viewport().get_camera_3d()
		var at := cam.unproject_position(me.global_position + Vector3.UP * 1.5)
		for l in [hud.get("_toast"), hud.get("_tracer_label")]:
			if _ink(l).grow(30.0).has_point(Vector2(at.x, _ink(l).get_center().y)):
				_fail("%s: '%s' prints over the own mech" % [shape, l.text])
		hud.call("orbital_targeting_shown", true, 2)
		await _frames(2)
		var ban := hud.get("_orbital_banner") as Control
		for l in ([ban] if ban is Label else ban.get_children()):
			var ink := _ink(l)
			for o in [["health bar", health], ["shield bar", shield]] + (hud.get("_team_count_labels") as Array).map(func(c): return ["alive count", _ink(c)]):
				if ink.intersects(o[1]):
					_fail("%s: '%s' lies over the %s" % [shape, l.text, o[0]])
		if (hud.get("_toast") as Label).is_visible_in_tree():
			_fail("%s: a toast over the orbital strike's map" % shape)
		hud.call("orbital_targeting_shown", false, 0)
		await _frames(1)
	print("[probe] hud_layout done (%d window shapes, the last canvas %s)" % [SHAPES.size(), get_viewport().get_visible_rect().size])
	get_tree().quit(1 if _failed else 0)
