extends Node
# T756 probe (user 2026-12-15: "Rime looks too much like a white inferno. Make it more like billowing fog than the
# current spray, and make the particles smaller."): both Rime guns' puffs
#  - really change size (a particle billboard drops its scale without billboard_keep_scale: T682's grow never showed),
#    start small at the muzzle and end no bigger than the old 0.3 m puff;
#  - slow to a stop at the target (damped fog that hangs there), not streak through at a steady speed;
#  - churn (spin) and some stop short, so they fill the column;
#  - T757 (user 2026-12-15: "it doesn't look thick enough/opaque enough"): thick -- peak alpha >= 0.5, >= 300 puffs.

func _fail(msg: String) -> void:
	push_error("[probe] rime_fog FAIL: " + msg)
	get_tree().quit(1)

func _ready() -> void:
	var rows: Array = []
	for path in ["res://scenes/weapons/FrostBeamLight.tscn", "res://scenes/weapons/FrostBeamHeavy.tscn"]:
		var w: Node3D = load(path).instantiate()
		add_child(w)
		await get_tree().process_frame
		var sp: CPUParticles3D = w.get("_spray")
		var mat := (sp.mesh as QuadMesh).material as StandardMaterial3D
		if not mat.billboard_keep_scale:
			_fail("%s: puffs can't change size (billboard_keep_scale off)" % path.get_file())
			return
		var base := (sp.mesh as QuadMesh).size.x
		var first := base * sp.scale_amount_max * sp.scale_amount_curve.sample(0.0)
		var biggest := base * sp.scale_amount_max
		if first > 0.1 or biggest > 0.35:
			_fail("%s: puffs %.2f -> %.2f m (want small: <= 0.1 at the muzzle, <= 0.35)" % [path.get_file(), first, biggest])
			return
		w.call("_beam_fx", w.global_position + Vector3(0, 0, -20))
		if sp.damping_max <= 0.0 or absf(float(w.call("spray_reach")) - 20.0) > 0.3:
			_fail("%s: the puffs don't slow to a stop at the target (damping %.1f, reach %.1f m)" % [path.get_file(), sp.damping_max, float(w.call("spray_reach"))])
			return
		if sp.lifetime * sp.damping_max <= sp.initial_velocity_max * 1.2:
			_fail("%s: the puffs don't hang at the end (they die as they arrive)" % path.get_file())
			return
		if sp.angular_velocity_max <= 0.0 or sp.initial_velocity_min >= sp.initial_velocity_max * 0.9:
			_fail("%s: no churn / every puff runs the full way (a spray)" % path.get_file())
			return
		# T824 (user 2026-12-30: "really good at like 5m, but doesn't look like it sprays properly beyond about twice
		# that"): how many puffs deep the column is, its length x its width at the end, against 5 m's
		var deep := {}
		for m in [5.0, 12.0, 25.0, 38.0]:
			w.call("_beam_fx", w.global_position + Vector3(0, 0, -m))
			var puff := base * (sp.scale_amount_min + sp.scale_amount_max) * 0.5
			deep[m] = sp.amount * puff * puff / (m * maxf(m * tan(deg_to_rad(sp.spread)), puff))
			var gap: float = m * pow(sp.initial_velocity_min / sp.initial_velocity_max, 2.0)  # where the first puffs stop
			if deep[m] < 0.25 * deep[5.0] or gap > 5.0:
				_fail("%s: at %d m the fog is %.2f deep (%.2f at 5 m), starting %.1f m out" % [path.get_file(), m, deep[m], deep[5.0], gap])
				return
		var peak := 0.0  # T757 (user: "it doesn't look thick enough/opaque enough"): a puff at its thickest
		for i in sp.color_ramp.get_point_count():
			peak = maxf(peak, sp.color_ramp.get_color(i).a)
		if peak < 0.5 or sp.amount < 300:
			_fail("%s: thin fog (peak alpha %.2f, %d puffs; want >= 0.5, >= 300)" % [path.get_file(), peak, sp.amount])
			return
		rows.append("%s %.2f->%.2f m, %d puffs, alpha %.2f" % [path.get_file().get_basename(), first, biggest, sp.amount, peak])
		w.queue_free()
	print("[probe] rime_fog done (%s)" % ", ".join(rows))
	get_tree().quit(0)
