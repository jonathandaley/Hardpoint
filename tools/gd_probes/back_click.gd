extends Node
# T759 probe (HUMAN_FOUND 2026-12-15: "The back buttons don't make any noise."): any button -- the BACK buttons had no
# click of their own -- plays ui_click when pressed; one whose handler also plays it still clicks once.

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
	if plain != 1 or both != 1:
		push_error("[probe] back_click FAIL: a plain button press played %d clicks, with its handler's own %d (want 1, 1)" % [plain, both])
		get_tree().quit(1)
		return
	print("[probe] back_click done")
	get_tree().quit(0)
