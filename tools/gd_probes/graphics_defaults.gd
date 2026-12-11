extends Node
# T687 probe (user 2026-12-10: "All graphics should default to fancy."): a fresh profile (the runner's empty user
# data) starts with every GRAPHICS setting at its fanciest; a saved choice still wins (save -> load keeps "off").

const FANCY := {"fancy_hangar": true, "map_effects": true, "camera_shake": true, "casings_long": true,
	"fancy_effects": true, "render_scale": 1.0}

func _ready() -> void:
	var bad: Array = []
	for k in FANCY:
		if Game.settings.get(k) != FANCY[k]:
			bad.append("%s starts %s (want %s)" % [k, str(Game.settings.get(k)), str(FANCY[k])])
	Game.settings["fancy_effects"] = false
	Game.save_settings()
	Game.settings["fancy_effects"] = true
	Game._load_settings()
	if Game.settings.get("fancy_effects") != false:
		bad.append("a saved FANCY EFFECTS off came back %s" % str(Game.settings.get("fancy_effects")))
	if not bad.is_empty():
		push_error("[probe] graphics_defaults FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] graphics_defaults done (%s)" % ", ".join(FANCY.keys()))
	get_tree().quit(0)
