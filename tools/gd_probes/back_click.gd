extends Node
# T759 probe (HUMAN_FOUND 2026-12-15: "The back buttons don't make any noise."): any button -- the BACK buttons had no
# click of their own -- plays ui_click when pressed; one whose handler also plays it still clicks once. Audit
# 2026-12-24: so does one moved to another parent (the hangar's (i) box), with no "already connected" error.

var _clicks := 0

func _press(extra_click: bool) -> int:
	var b := Button.new()
	b.text = "BACK"
	add_child(b)
	_clicks = 0
	b.pressed.emit()
	if extra_click:
		SoundManager.play_sfx_2d("ui_click")  # the handler's own, same frame
	b.queue_free()
	return _clicks

func _ready() -> void:
	get_tree().root.child_entered_tree.connect(func(n: Node) -> void:
		if n is AudioStreamPlayer and n.stream != null and String(n.stream.resource_path).ends_with("ui/click.wav"):
			_clicks += 1)
	await get_tree().process_frame
	var plain := _press(false)
	await get_tree().process_frame
	var both := _press(true)
	await get_tree().process_frame
	var box := VBoxContainer.new()
	add_child(box)
	var moved := Button.new()
	add_child(moved)
	moved.reparent(box)
	_clicks = 0
	moved.pressed.emit()
	if _clicks != 1 or moved.pressed.get_connections().size() != 1:
		push_error("[probe] back_click FAIL: a moved button played %d clicks (want 1), %d connections" % [_clicks, moved.pressed.get_connections().size()])
		get_tree().quit(1)
		return
	if plain != 1 or both != 1:
		push_error("[probe] back_click FAIL: a plain button press played %d clicks, with its handler's own %d (want 1, 1)" % [plain, both])
		get_tree().quit(1)
		return
	print("[probe] back_click done")
	get_tree().quit(0)
