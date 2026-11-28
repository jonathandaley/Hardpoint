extends Node
# T570 probe (user: "the shield capacity pilot skill should also add health to the Everest's (and other
# future physical shields)"): Mech.apply_pilot_skills scaled only the energy shield. A mech with a
# physical shield and Shield Capacity level 4 has that shield's hp x (1 + 4 x per_level).

func _ready() -> void:
	var m: Node = (load("res://scenes/mech/Mech.tscn") as PackedScene).instantiate()
	add_child(m)
	m.call("configure_shield", true, 300.0)
	m.set("pilot_skills", {"shield_capacity": 4})
	m.call("apply_pilot_skills")
	var want: float = 300.0 * (1.0 + Game.skill_effect_in({"shield_capacity": 4}, "shield_capacity"))
	var sh: Node = m.get("_shield")
	var got: Array = [sh.get("max_shield_hp"), sh.get("shield_hp")]
	m.free()
	if not is_equal_approx(got[0], want) or not is_equal_approx(got[1], want):
		push_error("[probe] shield_skill FAIL: physical shield max / hp %s, want %.0f" % [got, want])
		get_tree().quit(1)
		return
	print("[probe] shield_skill done (physical shield %.0f hp at Shield Capacity 4)" % want)
	get_tree().quit(0)
