extends Node
# T796 probe (user 2026-12-18: "autodebug the shots"): the reel director's judge() catches what the user caught by eye --
# a death on screen with no cue and no killer in view, a cued kill that never lands, an ability leap that goes nowhere,
# a star standing idle -- and passes a clean shot.

const Director := preload("res://tools/attract/director.gd")

func _shot(n: int, moving: bool, deaths := {}) -> Array:  # n frames, the star walking 3 m/s (or standing), deaths by frame
	var out: Array = []
	for f in n:
		out.append([Vector3(f * 0.1 if moving else 0.0, 0, 0), false, true, deaths.get(f, [])])
	return out

func _framed(n: int, h: float, fg: float, turn_deg: float) -> Array:  # T798: a walking star, framed so
	var out: Array = _shot(n, true)
	for f in n:
		out[f].append(out[f][0] + Vector3(0, 4, 10))
		out[f].append("")
		out[f].append({"h": h, "x": 0.5, "y": 0.5, "fg": fg, "look": Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(turn_deg * f))})
	return out

func _ready() -> void:
	var errs: Array[String] = []
	var clean := Director.judge({"acts": [[1.0, "kill", 0]], "cam": "orbit"}, "Pegasus",
		_shot(120, true, {60: [["Hornet", true, "Pegasus", true, true, false]]}), [])
	if not clean.is_empty():
		errs.append("clean shot judged faulty: %s" % [clean])
	var framed := Director.judge({"cam": "orbit"}, "Swift", _framed(120, 0.3, 0.0, 1.0), [])
	if not framed.is_empty():
		errs.append("well-framed shot judged faulty: %s" % [framed])
	var bad := {
		"whip": Director.judge({"cam": "orbit"}, "Swift", _framed(120, 0.3, 0.0, 10.0), []),
		"lens blocked": Director.judge({"cam": "orbit"}, "Swift", _framed(120, 0.3, 0.5, 1.0), []),
		"speck": Director.judge({"cam": "orbit"}, "Swift", _framed(120, 0.03, 0.0, 1.0), []),
		"random death": Director.judge({"cam": "orbit"}, "Swift", _shot(120, true, {50: [["Taurus", true, "Everest", false, false, false]]}), []),
		"missed cue": Director.judge({"acts": [[1.0, "kill", 0]], "cam": "orbit"}, "Eiger", _shot(120, true), []),
		"short leap": Director.judge({"cam": "orbit"}, "Kanchenjunga", _shot(120, false).map(func(x): x[1] = true; return x), [1.0]),
		"waived idle still checks leaps": Director.judge({"cam": "orbit", "waive": ["idle"]}, "Pegasus", _shot(120, false), [1.0]),
		"idle": Director.judge({"cam": "orbit"}, "Pegasus", _shot(120, false), []),
		"spotted sneak": Director.judge({"cam": "orbit", "unseen": true}, "Cesh", _shot(120, true).map(func(x): x.append(x[0] + Vector3(0, 4, 10)); x.append("targeted by Seeker" if x[0].x > 6.0 else ""); return x), []),
		# T800 (user 2026-12-22 notes)
		"shaky camera": Director.judge({"cam": "orbit"}, "Swift", _framed(120, 0.3, 0.0, 0.0).map(func(x): x[6]["look"] = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(0.3 * (int(x[0].x * 10.0) % 2))); return x), []),
		"marching on": Director.judge({"cam": "orbit"}, "Taurus", _framed(120, 0.3, 0.0, 0.0).map(func(x): x.append(true); return x), []),
		"kill with no hit": Director.judge({"acts": [[1.0, "kill", 0]], "cam": "orbit"}, "Pegasus", _shot(120, true, {60: [["Cesh", true, "Pegasus", true, true, false, true]]}), []),
		"drop out of view": Director.judge({"cam": "orbit"}, "Swift", _shot(120, true, {40: [["Everest", false, "Swift", false, false, true]]}), []),
		"leap hit a wall": Director.judge({"cam": "orbit"}, "Kanchenjunga", _shot(120, true), [0.0]),  # 6.6 m: a 14 m leap cut short
		"cut by the frame": Director.judge({"cam": "low"}, "Swift", _framed(120, 0.8, 0.0, 0.0).map(func(x): x[6]["x"] = 0.1; return x), []),
		"mech across the lens": Director.judge({"cam": "orbit"}, "Swift", _framed(120, 0.3, 0.0, 0.0).map(func(x): x[6]["fm"] = 0.7 if x[0].x > 5.0 else 0.0; return x), []),
		"jammed camera": Director.judge({"cam": "orbit"}, "Swift", _shot(120, true).map(func(x): x.append(x[0] + Vector3(0, 2, 1)); return x), []),
	}
	for k in bad:
		if (bad[k] as Array).size() != 1:
			errs.append("%s: want one fault, got %s" % [k, bad[k]])
	var drop := Director.judge({"cam": "orbit"}, "Denali", _shot(120, true, {40: [["Taurus", true, "Denali", false, false, true]]}), [])
	if not drop.is_empty():
		errs.append("a cued drop judged random: %s" % [drop])
	if not errs.is_empty():
		push_error("[probe] attract_critic FAIL: " + "; ".join(errs))
		get_tree().quit(1)
		return
	print("[probe] attract_critic PASS")
	get_tree().quit(0)
