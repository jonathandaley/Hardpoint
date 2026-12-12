extends Node
# T733 probe (HUMAN_FOUND: "Orbital strike shouldn't tilt with aim."): a mech's guns tilt with the aim
# pitch (T569), but a hardpoint holding an orbital strike stays level whatever the pitch; a rifle beside it
# still tilts.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")

func _fail(msg: String) -> void:
	push_error("[probe] orbital_level: " + msg)

func _ready() -> void:
	var md: Resource = load("res://resources/mechs/Taurus.tres")
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = [md.resource_path]
	Game.loadout["team_size"] = 1
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 60:
		await get_tree().physics_frame
	var m: Node = arena.get("player_mech")
	m.invincible = true
	var orb := SlotDef.new()
	orb.slot_size = 1
	orb.position = Vector3(0.6, 1.8, 0)
	orb.weapon_scene = load("res://scenes/weapons/OrbitalStrikeHeavy.tscn")
	var rif := SlotDef.new()
	rif.slot_size = 0
	rif.position = Vector3(-0.6, 1.8, 0)
	rif.weapon_scene = load("res://scenes/weapons/RifleLight.tscn")
	m.call("configure_weapons", [orb, rif])
	await get_tree().physics_frame
	var orb_hp: Node3D = null
	var rif_hp: Node3D = null
	for w in m.call("get_weapons"):
		if w is OrbitalStrike:
			orb_hp = (w as Node).get_parent()
		else:
			rif_hp = (w as Node).get_parent()
	if orb_hp == null or rif_hp == null:
		_fail("couldn't arm the orbital + rifle")
		get_tree().quit(0)
		return
	var worst := 0.0
	var rifle_moved := 0.0
	for pitch in [-0.5, 0.4]:
		m.set("_camera_pitch", pitch)
		for i in 10:
			await get_tree().process_frame
			m.call("_tilt_guns")
		worst = maxf(worst, absf(orb_hp.rotation.x))
		rifle_moved = maxf(rifle_moved, absf(rif_hp.rotation.x))
	if worst > 0.001:
		_fail("the orbital strike tilted %.3f rad with the aim" % worst)
	if rifle_moved < 0.05:
		_fail("the rifle beside it didn't tilt either (%.3f) -- the check isn't seeing aim changes" % rifle_moved)
	print("[probe] orbital_level done (orbital %.3f rad, rifle up to %.3f)" % [worst, rifle_moved])
	get_tree().quit(0)
