extends Control

# T192: a saved local profile counts as signed in: returning pilots go straight to the hangar;
# a first run asks for a callsign (SignIn) first.
# T588 (user 2026-11-28: "Disable and archive the online server and everything related to it. Change
# 'Play as guest' to 'Play': it is now the only game mode."): PLAY is the only entry -- accounts
# (LOG IN / SIGN UP, T207 / T552 / T576) are archived at the tag online-archive.

func _ready() -> void:
	Game.set_mouse_captured(false)
	SoundManager.play_music("theme")  # T719

func _on_play_pressed() -> void:
	# T581: a first run is offered the tutorial (its index has SKIP -> the callsign)
	get_tree().change_scene_to_file("res://scenes/ui/Hangar.tscn" if Game.has_profile else "res://scenes/ui/TutorialIndex.tscn")

func _on_tutorial_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/TutorialIndex.tscn")
