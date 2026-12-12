extends Node
# T700 / T701 probe (user 2026-12-11: "Everest shield is gone once broken, but increase it to 1200 hp." +
# "Kestrel, decrease time-till-recharge."): a mech built the way Arena builds it from Everest.tres has a 1200 hp
# physical shield that stays broken; one from Kestrel.tres starts refilling its energy shield 3 s after a hit (was 5).

func _mech(path: String) -> Node:
	var md: Resource = load(path)
	var m: Node = (load("res://scenes/mech/Mech.tscn") as PackedScene).instantiate()
	add_child(m)
	m.set_physics_process(false)  # no floor here: frozen in place
	m.call("configure_shield", md.has_shields, md.shield_max_hp)
	m.call("configure_energy_shield", md.has_energy_shield, md.energy_shield_max_hp, md.energy_shield_regen_rate, md.energy_shield_regen_delay)
	return m

func _ready() -> void:
	var bad: Array = []
	var e := _mech("res://resources/mechs/Everest.tres")
	var sh: Node = e.get("_shield")
	if not is_equal_approx(float(sh.get("shield_hp")), 1200.0):
		bad.append("Everest's shield %.0f hp (want 1200)" % float(sh.get("shield_hp")))
	sh.call("take_damage", 5000.0)
	for i in 120:
		await get_tree().physics_frame
	if float(sh.get("shield_hp")) > 0.0:
		bad.append("Everest's broken shield came back (%.0f hp)" % float(sh.get("shield_hp")))
	var k := _mech("res://resources/mechs/Kestrel.tres")
	var es: Node = k.get("_energy_shield")
	es.call("absorb", 60.0)
	var hp0: float = float(es.get("shield_hp"))
	var t0 := Time.get_ticks_msec()
	while float(es.get("shield_hp")) <= hp0 + 0.01 and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().physics_frame
	var waited := (Time.get_ticks_msec() - t0) / 1000.0
	if waited < 2.7 or waited > 3.5:
		bad.append("Kestrel's shield began refilling %.1f s after the hit (want 3)" % waited)
	if not bad.is_empty():
		push_error("[probe] shield_tuning FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] shield_tuning done (Everest 1200 hp, stays broken; Kestrel refills %.1f s after a hit)" % waited)
	get_tree().quit(0)
