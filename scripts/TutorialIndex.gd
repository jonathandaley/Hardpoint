extends Control
## T581: the tutorial index -- every chapter, ticked when done; any can be played, in any order.
## A first run (no callsign yet) lands here from PLAY; SKIP goes straight to the callsign.

const Tutorial := preload("res://scripts/Tutorial.gd")

func _ready() -> void:
	Game.set_mouse_captured(false)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.name = "Center"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.custom_minimum_size = Vector2(384, 0)
	box.add_theme_constant_override("separation", 2)
	center.add_child(box)
	var head := Label.new()
	head.text = "TUTORIAL" if Game.has_profile else "NEW PILOT? START WITH 1, OR SKIP."
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var grid := GridContainer.new()  # two columns: ten chapters fit the 360 px canvas
	grid.name = "Grid"
	grid.columns = 2
	box.add_child(grid)
	var done: Array = Tutorial.done_ids()
	for i in Tutorial.CHAPTERS.size():
		var ch: Dictionary = Tutorial.CHAPTERS[i]
		var b := Button.new()
		b.name = "Chapter%d" % (i + 1)
		b.text = "%d  %s%s" % [i + 1, ch["title"], "   DONE" if done.has(ch["id"]) else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 12)
		b.custom_minimum_size = Vector2(190, 0)
		b.pressed.connect(func() -> void: Tutorial.start(i))
		grid.add_child(b)
	var back := Button.new()
	back.name = "Back"
	back.text = "BACK" if Game.has_profile else "SKIP"
	back.pressed.connect(func() -> void:
		get_tree().change_scene_to_file("res://scenes/ui/TitleScreen.tscn" if Game.has_profile else "res://scenes/ui/SignIn.tscn"))
	box.add_child(back)
