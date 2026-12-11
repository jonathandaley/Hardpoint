extends Node
# T686 probe (user 2026-12-10: "the \"all weapons\" list isn't scrollable."): the hangar's ALL WEAPONS table fits
# the 640 x 360 screen, the mouse wheel over it scrolls it (it stays open) until the last weapon's row shows, and
# a plain click still closes it.

func _wheel(at: Vector2) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = at
	mv.global_position = at
	get_viewport().push_input(mv, true)  # canvas coordinates (hangar_weapon_info's _click)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
		ev.pressed = pressed
		ev.position = at
		ev.global_position = at
		get_viewport().push_input(ev, true)

func _ready() -> void:
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 3:
		await get_tree().process_frame
	h.call("_open_weapon_table")
	for i in 3:
		await get_tree().process_frame
	var bad: Array = []
	var t: Control = h.get("_weapon_table")
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var r := t.get_global_rect()
	if r.position.y < 0.0 or r.end.y > vp.y + 0.5:
		bad.append("the table runs off the %s screen (%s)" % [str(vp), str(r)])
	var labels: Array = t.find_children("*", "Label", true, false)
	var last: Label = labels[-6]  # the last row's name
	var last_name := last.text
	var rows := labels.size() / 6
	var view := r
	var sc: ScrollContainer = t.find_children("*", "ScrollContainer", true, false)[0] if not t.find_children("*", "ScrollContainer", true, false).is_empty() else null
	if sc != null:
		view = sc.get_global_rect()
	for i in 60:
		if view.encloses(last.get_global_rect()):
			break
		_wheel(r.get_center())
		await get_tree().process_frame
		if h.get("_weapon_table") == null:
			bad.append("the wheel closed the table")
			break
	if h.get("_weapon_table") != null and not view.encloses(last.get_global_rect()):
		bad.append("the last row (%s) never scrolled into view (%s, view %s)" % [last.text, str(last.get_global_rect()), str(view)])
	if h.get("_weapon_table") != null:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		ev.position = Vector2(4, 4)
		get_viewport().push_input(ev, true)
		for i in 2:
			await get_tree().process_frame
		if h.get("_weapon_table") != null:
			bad.append("a click didn't close it")
	if not bad.is_empty():
		push_error("[probe] weapon_table_scroll FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] weapon_table_scroll done (%d rows, last %s reached)" % [rows, last_name])
	get_tree().quit(0)
