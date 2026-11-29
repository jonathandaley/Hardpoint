extends Node
# T578 probe (user 2026-11-28: "Make bots smarter about indirect avoidance of orbital strikes (they will
# currently not walk towards it to get away when confined)"): AIInputSource.strike_exit picks the way out of a
# ring by WALKING distance (path_len). Open ground: straight out. Walled in on the outward side (a dead end:
# no path there): a point on another side, even past the centre. No paths at all (no navmesh): straight out.
const AI := preload("res://scripts/AIInputSource.gd")

func _ready() -> void:
	var bad: Array = []
	var c := Vector3(0, 0, 0)
	var from := Vector3(6, 0, 0)  # 6 m east of the centre, ring 10 m
	var r := 11.0
	var straight := func(a: Vector3, b: Vector3) -> float: return a.distance_to(b)
	var p: Vector3 = AI.strike_exit(from, c, r, straight)
	if p.distance_to(Vector3(11, 0, 0)) > 0.1:
		bad.append("open ground: exit %s, want straight out (11, 0, 0)" % p)
	# a dead end: east half walled off (no path east of x = 3); the rest via the walls' gap, through the middle
	var dead_end := func(a: Vector3, b: Vector3) -> float:
		return INF if b.x > 3.0 else a.distance_to(c) + c.distance_to(b)
	p = AI.strike_exit(from, c, r, dead_end)
	if p == Vector3.INF or p.x > 3.0 or Vector2(p.x, p.z).length() < 10.5:
		bad.append("dead end east: exit %s, want a reachable point outside the ring (x <= 3)" % p)
	var none := func(_a: Vector3, _b: Vector3) -> float: return INF
	p = AI.strike_exit(from, c, r, none)
	if p.distance_to(Vector3(11, 0, 0)) > 0.1:
		bad.append("no paths: exit %s, want straight out" % p)
	if not bad.is_empty():
		push_error("[probe] ai_strike FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] ai_strike done")
	get_tree().quit(0)
