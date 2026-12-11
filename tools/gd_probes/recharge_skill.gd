extends Node
# T691 probe (user 2026-12-10: "the ability recharge ability is too strong. halve its power ... with this nerf, the
# dash-specific exception should disappear"): ABILITY RECHARGE at 12 takes 30% off every ability's recharge (was
# 60%, dash 15%), DASH included; none at 0. Slip staying faster than Swift: the dash probe.

func _ready() -> void:
	var MechScene: PackedScene = load("res://scenes/mech/Mech.tscn")
	var m: Node = MechScene.instantiate()
	add_child(m)
	var bad: Array = []
	var dir := DirAccess.open("res://resources/abilities")
	for f in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var ab: Resource = load("res://resources/abilities/" + f)
		for lv in [0, 12]:
			m.set("pilot_skills", {"ability_recharge": lv})
			var want: float = float(ab.cooldown) * (1.0 if lv == 0 else 0.7)
			var got: float = m.call("ability_cooldown", ab)
			if absf(got - want) > 0.001:
				bad.append("%s at level %d: %.2f s (want %.2f)" % [ab.ability_name, lv, got, want])
	if not bad.is_empty():
		push_error("[probe] recharge_skill FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] recharge_skill done (every ability -30% at 12)")
	get_tree().quit(0)
