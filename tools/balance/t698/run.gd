extends Node
func _ready() -> void:
	Game.settings["fancy_effects"] = not ("plain" in OS.get_cmdline_user_args())
	var s := Node.new()
	s.set_script(load("res://tools/balance/t698/sampler.gd"))
	get_tree().root.add_child.call_deferred(s)
	var bm := Node.new()
	bm.set_script(load("res://tools/balance/balance_match.gd"))
	add_child(bm)
