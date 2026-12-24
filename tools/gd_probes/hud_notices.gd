extends Node
# Audit 2026-12-24: a second pickup message (or TRACERS ON / OFF) soon after the first faded out with the first one's
# timer: gone after a moment. Each shows for its own full time, then goes.

func _wait(s: float) -> void:
	for i in roundi(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame

func _ready() -> void:
	var hud: Node = load("res://scenes/ui/HUD.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
	var bad: Array = []
	for v in [["pickup", func(n: int) -> void: hud.pickup_toast("PICKUP %d" % n, Color.WHITE), "_toast", hud.TOAST_S * 0.6, hud.TOAST_S * 0.4],
			["tracer", func(n: int) -> void: hud.tracer_notice(n == 2), "_tracer_label", 1.2, 0.4]]:
		v[1].call(1)
		await _wait(v[3] - 0.1)
		v[1].call(2)
		await _wait(v[3] - 0.2)  # still inside the second's full time, well past the first one's end
		var a: float = hud.get(v[2]).modulate.a
		if a < 0.99:
			bad.append("the second %s message is at %.2f before its time is up" % [v[0], a])
		await _wait(v[4] + 0.6)
		if hud.get(v[2]).modulate.a > 0.01:
			bad.append("the %s message never went" % v[0])
	if not bad.is_empty():
		push_error("[probe] hud_notices FAIL: " + "; ".join(bad))
	print("[probe] hud_notices done")
	get_tree().quit(1 if not bad.is_empty() else 0)
