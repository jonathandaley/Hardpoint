extends Node
# T663 probe (user 2026-12-09 picked "Bulwark (deployable cover)": a new heavy with a WALL; named Eiger -- "Note
# that either the bulwark name needs to change, or the elite with the same name."): the Eiger is in the hangar /
# lobby roster as a Heavy with two heavy hardpoints and WALL on SPACE (8 s up, 20 s recharge); it walks just over
# AIInputSource.HUNT_WALK (bots play beacons with it rather than hunt, T654) with heavy health (850..1000, the other
# heavies' band); it has a kit model and bot weapon weights; picked in the hangar, the "i" box shows its description.

const Lobby := preload("res://scripts/Lobby.gd")
const PATH := "res://resources/mechs/Eiger.tres"
const MechKit := preload("res://scripts/MechKit.gd")

func _fail(msg: String) -> void:
	push_error("[probe] eiger_roster FAIL: " + msg)
	_quit(1)

func _quit(code: int) -> void:  # B124: the hangar's click sounds stop before the quit
	for n in get_tree().root.find_children("*", "", true, false):
		if n is AudioStreamPlayer3D or n is AudioStreamPlayer:
			n.stop()
	await get_tree().create_timer(0.5, true, false, true).timeout
	get_tree().quit(code)

func _ready() -> void:
	var bad: Array = []
	if not Lobby.ROSTER.has(PATH) or not ResourceLoader.exists(PATH):
		_fail("the Eiger is not in Lobby.ROSTER")
		return
	var md: Resource = load(PATH)
	if md.display_name != "Eiger" or md.class_tag != "Heavy":
		bad.append("named %s, class %s (want Eiger, Heavy)" % [md.display_name, md.class_tag])
	if md.weapon_slots.size() != 2 or md.weapon_slots.any(func(sl) -> bool: return int(sl.slot_size) != 1):
		bad.append("hardpoints %s (want 2 heavy)" % [md.weapon_slots.map(func(sl): return sl.slot_size)])
	var wall: Resource = null
	for a in md.abilities:
		if a.effect_key == "wall":
			wall = a
	if wall == null or wall.ability_name != "WALL" or wall.trigger != 0 or absf(wall.duration - 8.0) > 0.01 or absf(wall.cooldown - 20.0) > 0.01 or wall.charges != 2:
		bad.append("no WALL on SPACE lasting 8 s with 2 charges, 20 s to recharge each (T674)")
	var hunt: float = AIInputSource.HUNT_WALK
	if md.walk_speed < hunt or md.walk_speed > hunt + 0.25:
		bad.append("walks %.2f (want just over HUNT_WALK %.2f)" % [md.walk_speed, hunt])
	if md.max_health < 850.0 or md.max_health > 1000.0:
		bad.append("%.0f HP (want the heavies' 850..1000)" % md.max_health)
	if not MechKit.DATA.has("Eiger") or (MechKit.DATA["Eiger"]["mounts"] as Array).size() != 2:
		bad.append("no kit model with two mounts in MechKit")
	if not Lobby.BOT_WEAPON_WEIGHTS.has("Eiger"):
		bad.append("no bot weapon weights")
	var d: String = md.description
	for want in ["WALL", "SPACE", "8 s", "20 s"]:
		if not d.contains(want):
			bad.append("the description doesn't say %s" % want)
	# the hangar: pick it in a squad slot, open the "i"
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 3:
		await get_tree().process_frame
	h.call("_show_detail_screen", 0)
	await get_tree().process_frame
	var idx := -1
	var mechs: Array = h.get("_mechs")
	for i in mechs.size():
		if mechs[i].resource_path == PATH:
			idx = i
	if idx < 0:
		bad.append("the hangar's mech list has no Eiger")
	else:
		h.call("_on_roster_selected", idx)
		await get_tree().process_frame
		var lbl := h.get("mech_name_label") as Label
		var btn: Button = lbl.get_node_or_null("MechInfo") if lbl != null else null
		if lbl == null or not lbl.text.to_upper().contains("EIGER"):
			bad.append("picked, the hangar names %s" % (lbl.text if lbl != null else "nothing"))
		elif btn == null:
			bad.append("no info button after the Eiger's name")
		else:
			btn.pressed.emit()
			await get_tree().process_frame
			var box: Control = h.get("_info_box")
			if box == null or not box.is_visible_in_tree() or h.call("info_box_text") != d:
				bad.append("the info box doesn't show the Eiger's description")
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] eiger_roster done (%.0f HP, walk %.2f, %d chars of description)" % [md.max_health, md.walk_speed, d.length()])
	_quit(0)
