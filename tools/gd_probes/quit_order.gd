extends Node
# T847 probe (release_check, 2026-12-31: a host's game crashed as it quit, 2 of 22 LAN runs): at quit the Game autoload can go
# before the last bots, and a bot clears its plan with Game as it goes -- a SCRIPT ERROR on the debug engine, a silent
# segfault in a release. The suite fails a probe on any SCRIPT ERROR in its log.

func _ready() -> void:
	await get_tree().process_frame
	var mech := Node3D.new()  # stands in for the bot's mech
	var bot: Node = load("res://scripts/AIInputSource.gd").new()
	mech.add_child(bot)  # never in the tree: only its end matters here
	Game.ai_director_set_intent(mech, null, 0)
	bot.free()
	var cleared: bool = Game._bot_intents.is_empty()  # the ordinary case still works
	var last: Node = load("res://scripts/AIInputSource.gd").new()
	mech.add_child(last)
	Game.free()
	mech.free()
	print("[probe] quit_order: plan cleared %s, bot freed after Game -> %s" % [cleared, "OK" if cleared else "FAIL"])
	get_tree().quit(0 if cleared else 1)
