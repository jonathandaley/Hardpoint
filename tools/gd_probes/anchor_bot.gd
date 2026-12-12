extends Node
# T706 probe (round 3: bot Denalis sat planted ~50% of their lives under the T703 toggle): a planted bot with its
# target in reach lets go after ANCHOR_BLIND_S with no clear shot, after ANCHOR_HOLD_S in a beacon mode, and holds on
# in a deathmatch while it has the shot. Drives AIInputSource._use_abilities a tick at a time on a planted mech.
const Anchor := preload("res://resources/abilities/Anchor.tres")
const AI := preload("res://scripts/AIInputSource.gd")

func _ready() -> void:
	await get_tree().process_frame
	var m: Node = (load("res://scenes/mech/Mech.tscn") as PackedScene).instantiate()
	add_child(m)
	m.set_physics_process(false)
	m.call("configure_abilities", [Anchor])
	var bad: Array = []
	var out: Array = []
	var beacon := Node3D.new()
	add_child(beacon)
	# [label, clear shot, beacons, want a release press by (s) or -1 = none in 10 s]
	for c in [["deathmatch, clear shot", true, [], -1.0], ["deathmatch, no shot", false, [], AI.ANCHOR_BLIND_S],
			["beacons, clear shot", true, [beacon], AI.ANCHOR_HOLD_S]]:
		var ai: Node = AI.new()
		ai.set("_beacons", c[2])
		m.set("anchored", true)
		m.get("_ability_cooldowns")["anchor"] = 3.0  # the plant's own lockout
		var at := -1.0
		for k in 600:
			ai.set("_has_clear_shot", c[1])
			var cds: Dictionary = m.get("_ability_cooldowns")
			cds["anchor"] = maxf(0.0, float(cds["anchor"]) - 1.0 / 60.0)
			ai.call("_use_abilities", m, true, 1.0, true, 10.0, 50.0)
			if ai.get("_ability_press"):
				at = (k + 1) / 60.0
				break
		ai.free()
		out.append("%s: %s" % [c[0], "held 10 s" if at < 0.0 else "let go at %.2f s" % at])
		var want: float = c[3]
		if (want < 0.0) != (at < 0.0) or (want >= 0.0 and absf(at - maxf(want, 3.0)) > 0.1):
			bad.append(out.back() + " (want %s)" % ("held" if want < 0.0 else "%.1f s" % want))
	if not bad.is_empty():
		push_error("[probe] anchor_bot FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] anchor_bot done (" + "; ".join(out) + ")")
	get_tree().quit(0)
