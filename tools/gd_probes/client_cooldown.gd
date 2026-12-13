extends Node
# T728 probe (HUMAN_FOUND: "Sniper overlay for firing delay is not visible in client."): a client never runs fire()
# (V38), so its weapons' cooldown -- the WeaponHUD gray overlay -- never started. The server's ammo sync dropping a
# weapon's count (Mech._sync_ammo, what a client gets for each shot) starts the cooldown there; a refill doesn't.

const SlotDef := preload("res://scripts/WeaponSlotDef.gd")

func _fail(msg: String) -> void:
	push_error("[probe] client_cooldown: " + msg)

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = ["res://resources/mechs/Taurus.tres"]
	Game.loadout["team_size"] = 1
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 30:
		await get_tree().physics_frame
	var m: Node = arena.get("player_mech")
	m.invincible = true
	for scene in ["res://scenes/weapons/SniperHeavy.tscn", "res://scenes/weapons/MortarHeavy.tscn"]:
		var s := SlotDef.new()
		s.slot_size = 1
		s.position = Vector3(0.6, 1.8, 0)
		s.weapon_scene = load(scene)
		m.call("configure_weapons", [s])
		await get_tree().physics_frame
		var w: Node = m.call("get_weapons")[0]
		var a0 := int(w.get("ammo"))
		m.call("_sync_ammo", 0, a0 - 1)
		var cf: float = w.call("get_cooldown_fraction")
		if cf < 0.9:
			_fail("%s: a synced shot left the cooldown at %.2f (want ~1: the overlay full)" % [scene.get_file(), cf])
		w.set("_cooldown", 0.0)
		m.call("_sync_ammo", 0, a0)
		if float(w.call("get_cooldown_fraction")) > 0.0:
			_fail("%s: a synced refill started a cooldown" % scene.get_file())
	print("[probe] client_cooldown done")
	get_tree().quit(0)
