extends Node
# T702 probe (user 2026-12-11: "for Taurus, give it incoming damage reduction that scales with the charge level
# like its ram damage."): 100 damage on a mech takes 100 walking, 90 at a fresh charge, 65 at half level, 40 at
# a full one (Mech.CHARGE_DR_FLOOR / MAX by charge_level, as the ram's RAM_FLOOR / MAX).

func _ready() -> void:
	await get_tree().process_frame  # the root is still adding its children during _ready
	var m: Node = (load("res://scenes/mech/Mech.tscn") as PackedScene).instantiate()
	add_child(m)
	m.set_physics_process(false)
	m.set("max_health", 10000.0)
	var bad: Array = []
	var got: Array = []
	for c in [[false, 0.0, 100.0], [true, 0.0, 90.0], [true, 0.5, 65.0], [true, 1.0, 40.0]]:
		m.set("health", 10000.0)
		m.set("lunging", c[0])
		m.set("_charge", c[0])
		m.set("_charge_l0", c[1])
		m.set("lunge_t", 0.0)
		m.set("_charge_end_t", INF)
		m.call("_apply_damage", 100.0, null)
		var took: float = 10000.0 - float(m.get("health"))
		got.append(snappedf(took, 0.1))
		if absf(took - c[2]) > 0.5:
			bad.append("%s at level %.1f took %.1f of 100 (want %.0f)" % ["charging" if c[0] else "walking", c[1], took, c[2]])
	if not bad.is_empty():
		push_error("[probe] charge_armor FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] charge_armor done (took %s of 100: walking, fresh, half, full)" % str(got))
	get_tree().quit(0)
