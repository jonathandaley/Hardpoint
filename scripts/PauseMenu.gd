extends CanvasLayer

signal resume_requested
signal quit_requested
signal self_destruct_requested  # T278

# T161: Esc while paused. Arena is pausable, so it no longer sees input while the
# tree is paused; this CanvasLayer runs PROCESS_MODE_ALWAYS.
func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if not back():
			emit_signal("resume_requested")

## T778: Esc backs out of AUDIO first (true). In MP the tree isn't paused, so Arena sees the Esc before us and asks too.
func back() -> bool:
	if not is_instance_valid(_audio):
		return false
	_close_audio()
	return true

# T778 (HUMAN_FOUND 2026-12-16: "Audio settings should be available in pause menu."): AUDIO opens Settings' own AUDIO
# page (one page, so the two never drift) over the paused match; its BACK or Esc returns here.
var _audio: Control = null

func _on_audio_pressed() -> void:
	_audio = load("res://scenes/ui/Settings.tscn").instantiate()
	_audio.name = "PauseAudio"
	_audio.process_mode = Node.PROCESS_MODE_ALWAYS  # the tree is paused
	add_child(_audio)
	(_audio.find_child("AudioButton", true, false) as Button).pressed.emit()  # straight to the AUDIO page
	for b in _audio.find_child("AudioPage", true, false).get_children():
		if b is Button and (b as Button).text == "BACK":
			(b as Button).pressed.connect(_close_audio)
	$Panel.visible = false

func _close_audio() -> void:
	if is_instance_valid(_audio):
		_audio.queue_free()
	_audio = null
	$Panel.visible = true
	Game.set_mouse_captured(false)  # the pause menu keeps the pointer

func _on_resume_pressed() -> void:
	emit_signal("resume_requested")

func _on_self_destruct_pressed() -> void:
	emit_signal("self_destruct_requested")

func _on_quit_pressed() -> void:
	emit_signal("quit_requested")
