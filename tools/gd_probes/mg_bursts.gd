extends Node
# T634 probe (user 2026-12-05, on T627: "The problem was firing a machine gun in bursts from 10m while having a
# clear shot the entire time"): Hard bots on a deck high above the map, each 10 m from an enemy that strafes side
# to side, each with a light machine gun beside another gun (bots carry two). With the target in sight and in
# reach and the machine gun loaded, it must keep firing: no gaps, whatever the other gun is doing (locking on,
# reloading, charging). Logs each gap tick's blocking gate.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const DECK_Y := 400.0
const RANGE_M := 10.0
const PAIRS := [["MachineGunLight", "MachineGunLight"], ["PatienceHeavy", "MachineGunLight"],
		["MissileLauncherLight", "MachineGunLight"], ["MachineGunLight", "RocketLauncherLight"]]

class Strafer extends "res://scripts/InputSource.gd":
	var t := 0.0
	var sign := 1.0
	func get_move_direction() -> Vector2:
		t -= 1.0 / 60.0
		if t <= 0.0:
			t = randf_range(0.5, 1.4)
			sign = -sign
		return Vector2(sign, 0.0)

func _fail(msg: String) -> void:
	push_error("[probe] mg_bursts FAIL: " + msg)
	get_tree().quit(1)

func _arm(m: Node, names: Array) -> void:
	var slots: Array = []
	for j in names.size():
		var slot = SlotDef.new()
		slot.slot_size = 1 if String(names[j]).ends_with("Heavy") else 0
		slot.position = Vector3(0.7 * (1 if j == 0 else -1), 1.5, 0.3)
		slot.weapon_scene = load("res://scenes/weapons/%s.tscn" % names[j])
		slots.append(slot)
	m.call("configure_weapons", slots)

func _mg(m: Node) -> Node:
	for w in m.get_weapons():
		if String(w.scene_file_path).ends_with("MachineGunLight.tscn"):
			return w
	return null

func _ready() -> void:
	Game.loadout["team_size"] = PAIRS.size()
	Game.loadout["mode"] = "deathmatch"
	Game.setup_sp_match()
	for e in Game.mp_active_match["roster"]:
		e["squad"] = range(5).map(func(_i): return {"mech": "res://resources/mechs/Pegasus.tres", "weapons": ["res://scenes/weapons/RifleLight.tscn", "res://scenes/weapons/RifleLight.tscn"]})
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	arena.set("powerup_every_s", 1000.0)
	for i in 10:
		await get_tree().physics_frame
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1400, 2, 600)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(450, DECK_Y - 1.0, 0)
	var shooters: Array = arena.get("_team_mechs")[1]
	var targets: Array = arena.get("_team_mechs")[0]
	for i in PAIRS.size():
		var e: Node3D = shooters[i]
		var t: Node3D = targets[i]
		var src: Node = Strafer.new()
		add_child(src)
		t.call("set_input_source", src)
		t.set("invincible", true)
		_arm(e, PAIRS[i])
		e.set("invincible", true)
		e.get("_input_source").set("difficulty", 3)
		var base := Vector3(i * 300.0, DECK_Y + 0.5, 0.0)
		e.global_position = base
		t.global_position = base + Vector3(0, 0, RANGE_M)
	await get_tree().physics_frame
	var n := PAIRS.size()
	var gaps: Array = []
	var counted: Array = []
	var shots: Array = []
	var last_ammo: Array = []
	for i in n:
		gaps.append({})
		counted.append(0)
		shots.append(0)
		last_ammo.append(-1)
	for k in 60 * 12:
		await get_tree().physics_frame
		for i in n:
			var e: Node3D = shooters[i]
			var ai: Node = e.get("_input_source")
			var mg: Node = _mg(e)
			var ammo := int(mg.get("ammo"))
			if last_ammo[i] >= 0 and ammo < last_ammo[i]:
				shots[i] += 1
			last_ammo[i] = ammo
			if k < 60:
				continue  # first sight + reaction
			var dist := e.global_position.distance_to(targets[i].global_position)
			if dist > 20.0 or bool(mg.get("_reloading")) or ammo <= 0 or ai.get("_target") == null or not bool(ai.get("_has_clear_shot")):
				continue
			counted[i] += 1
			var mask: Array = ai.call("fire_mask") if ai.has_method("fire_mask") else []
			var mi: int = e.get_weapons().find(mg)
			if bool(ai.get("_firing")) and (mask.is_empty() or (mi < mask.size() and mask[mi])):
				continue  # this gun's trigger is down (T634: the mask, not just "any gun")
			var first: Node = e.get_weapons()[0]
			var why := "aim"
			if float(ai.get("_react_timer")) > 0.0:
				why = "reaction"
			elif first.get("requires_lock") == true and not is_instance_valid(e.get("locked_target")):
				why = "first gun has no lock"
			elif first.has_method("get_charge_progress") and first.get_charge_progress() < 0.9:
				why = "first gun charging"
			elif not bool(ai.get("_muzzle_clear")):
				why = "muzzle blocked"
			gaps[i][why] = int(gaps[i].get(why, 0)) + 1
	var report: Array = []
	var bad := false
	for i in n:
		var off: int = 0
		for v in gaps[i].values():
			off += int(v)
		report.append("%s: trigger up %d of %d ticks with a loaded MG and a clear shot %s (%d MG rounds)" % ["+".join(PAIRS[i]), off, counted[i], str(gaps[i]), shots[i]])
		if counted[i] < 60 * 3 or off > counted[i] / 20:
			bad = true
	print("[probe] mg_bursts " + " | ".join(report))
	if bad:
		_fail("a Hard bot lets go of its machine gun with a clear shot at 10 m: " + " | ".join(report))
		return
	print("[probe] mg_bursts done")
	get_tree().quit(0)
