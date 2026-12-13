extends Node
# T748 probe (user: "Kanch mountain hits the hangar ceiling ... the repair drone go inside bigger mechs"):
# the hangar lineup with the five biggest mechs (Kanchenjunga's mountain the tallest): no gantry part over a bay
# (beam, arm, lamp; not the light shaft or the cables that plug into the mech) touches that bay's mech, the
# tallest fits under the lineup camera's ~4 m view (Kanchenjunga, 4.05 m, shown at ~3.55 m), and over
# 20 s of the fancy hangar's drone swarm no drone ever touches a mech. Then a small squad: the gantries sit back
# at their usual height (only a tall mech raises one).

const BIG := ["Kanchenjunga", "Everest", "Denali", "Eiger", "Vesuvius"]
const SMALL := ["Slip", "Cesh", "Seeker", "Swift", "Pegasus"]

func _fail(msg: String) -> void:
	push_error("[probe] hangar_clearance: " + msg)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _bounds(n: Node3D, space: Node3D, skip := []) -> AABB:
	var out := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		if g.mesh == null or not g.is_visible_in_tree() or g.name == &"Shaft" or g.get_parent().name == &"Cables":
			continue
		var a: AABB = space.global_transform.affine_inverse() * g.global_transform * g.get_aabb()
		out = a if first else out.merge(a)
		first = false
	return out

func _hangar(names: Array) -> Node:
	Game.loadout["squad"] = names.map(func(n): return "res://resources/mechs/%s.tres" % n)
	Game.settings["fancy_hangar"] = true
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child(h)
	await _frames(3)
	return h

func _ready() -> void:
	Game.has_profile = true
	await _frames(1)
	var h: Node = await _hangar(BIG)
	var bay: Node3D = h.get("_bay")
	if bay == null:
		_fail("no hangar bay")
		get_tree().quit(0)
		return
	var mechs: Array = h.get("_squad_nodes")
	var boxes: Array = []
	for i in mechs.size():
		boxes.append(_bounds(mechs[i], bay))
	var top := 0.0
	for i in boxes.size():
		top = maxf(top, (boxes[i] as AABB).end.y)
		var g: Node3D = bay.get_node_or_null("Gantry%d" % i)
		if g == null:
			_fail("bay %d has no Gantry node" % i)
			continue
		var gb := _bounds(g, bay)
		if gb.intersects(boxes[i]):
			_fail("bay %d: the gantry (bottom %.2f m) touches its %s (top %.2f m)" % [i, gb.position.y, BIG[i], boxes[i].end.y])
	if top < 3.4 or top > 3.6:
		_fail("the tallest lineup mech tops out at %.2f m (want Kanchenjunga shrunk to ~3.55 m to fit the camera)" % top)
	var drones: Array = bay.find_children("SwarmDrone*", "Node3D", false, false)
	if drones.size() < 3:
		_fail("%d swarm drones (fancy hangar off?)" % drones.size())
	var hits := {}
	for f in 400:  # 20 s at 0.05 s
		bay.call("_animate_fancy", 0.05)
		for d in drones:
			var db := _bounds(d, bay)
			for i in boxes.size():
				if db.intersects(boxes[i]):
					hits["%s in %s" % [d.name, BIG[i]]] = hits.get("%s in %s" % [d.name, BIG[i]], 0) + 1
	if not hits.is_empty():
		_fail("drones inside mechs (frames of 400): %s" % str(hits))
	h.queue_free()
	await _frames(2)
	h = await _hangar(SMALL)
	bay = h.get("_bay")
	for i in SMALL.size():
		var g: Node3D = bay.get_node_or_null("Gantry%d" % i)
		if g != null and absf(g.position.y) > 0.001:
			_fail("bay %d (%s) gantry raised %.2f m" % [i, SMALL[i], g.position.y])
	print("[probe] hangar_clearance done (tallest %.2f m, %d drone-frames inside a mech)" % [top, hits.values().reduce(func(a, b): return a + b, 0)])
	get_tree().quit(0)
