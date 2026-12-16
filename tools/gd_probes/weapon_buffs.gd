extends Node
# T767 + T768 probe (user 2026-12-15: "Heavy missile launcher is too weak." / "Rime is too weak."): the floors they
# were raised to -- MISSILE LAUNCHER HV: (direct + splash) x refill >= 30 dps sustained (was 21: 11.25 + 6.25 at
# 1.2 / s); RIME: >= 1.3 a tick heavy / >= 0.65 light (x1.75) (was 0.8 / 0.4).

func _ready() -> void:
	var bad: Array = []
	var ml: Node = load("res://scenes/weapons/MissileLauncherHeavy.tscn").instantiate()
	var sus := (float(ml.get("damage")) + float(ml.get("splash_damage"))) * float(ml.get("refill_rate"))
	if sus < 30.0:
		bad.append("MISSILE LAUNCHER HV sustains %.1f dps (want >= 30)" % sus)
	# T772 (user 2026-12-15: "Make the magazines the same."): HV holds as many missiles as LT
	var lt: Node = load("res://scenes/weapons/MissileLauncherLight.tscn").instantiate()
	if int(ml.get("max_ammo")) != int(lt.get("max_ammo")):
		bad.append("MISSILE LAUNCHER HV holds %d, LT %d (want the same)" % [int(ml.get("max_ammo")), int(lt.get("max_ammo"))])
	lt.free()
	ml.free()
	for wf in [["FrostBeamHeavy", 1.3], ["FrostBeamLight", 0.65]]:
		var w: Node = load("res://scenes/weapons/%s.tscn" % wf[0]).instantiate()
		if float(w.get("damage")) < float(wf[1]):
			bad.append("%s does %.2f a tick (want >= %.2f)" % [wf[0], float(w.get("damage")), wf[1]])
		w.free()
	if not bad.is_empty():
		push_error("[probe] weapon_buffs FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] weapon_buffs done (missile HV %.1f dps sustained)" % sus)
	get_tree().quit(0)
