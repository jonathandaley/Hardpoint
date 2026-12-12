extends Node
# T704 probe (user 2026-12-11: "Reorder the mech list in the hangar so it makes sense (l/m/h, probably ranked by
# speed within those categories)."): Lobby.ROSTER (the hangar's picker order) runs Light, Medium, Heavy (the class
# its description opens with), fastest walker first within each.
const Lobby := preload("res://scripts/Lobby.gd")

func _ready() -> void:
	var rank := {"Light": 0, "Medium": 1, "Heavy": 2}
	var prev := [-1, INF]
	var bad: Array = []
	var names: Array = []
	for path in Lobby.ROSTER:
		var md: Resource = load(path)
		var cls := String(md.description).get_slice(",", 0)
		if not rank.has(cls):
			bad.append("%s: no class at the start of its description ('%s')" % [md.display_name, cls])
			continue
		var key := [int(rank[cls]), float(md.walk_speed)]
		if key[0] < prev[0] or (key[0] == prev[0] and key[1] > prev[1]):
			bad.append("%s (%s, walk %.2f) after %s" % [md.display_name, cls, key[1], names.back()])
		if key[0] != prev[0]:
			prev = [key[0], INF]
		prev = [key[0], key[1]]
		names.append(md.display_name)
	if not bad.is_empty():
		push_error("[probe] roster_order FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] roster_order done (%s)" % ", ".join(names))
	get_tree().quit(0)
