extends Node
# T723 probe (user 2026-12-12: "Rime's description runs over the edge of the screen."): every weapon's info
# box, opened from every weapon slot of every roster mech, lies wholly inside the window (only pilot skills'
# boxes were kept on screen; a weapon's opened under its row and RIME's -- the longest text -- ran off the
# bottom from the lower slots).

func _fail(msg: String) -> void:
	push_error("[probe] info_box_fit: " + msg)

func _ready() -> void:
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 3:
		await get_tree().process_frame
	var roster: Array = h.get_script().get_script_constant_map()["ROSTER"]
	var vp: Rect2 = h.get_viewport().get_visible_rect()
	var checked := 0
	var worst := ""
	var worst_out := 0.0
	for path in roster:
		Game.loadout["mech_def"] = load(path)
		Game.loadout["weapon_overrides"] = []
		h.call("_update_mech_panel")
		await get_tree().process_frame
		var picker: Control = h.find_child("WeaponPicker", true, false)
		if picker == null:
			continue
		var md: Resource = load(path)
		var catalog: Array = h.get_script().get_script_constant_map()["WEAPON_CATALOG"]
		for s in md.get("weapon_slots").size():
			var size := int(md.get("weapon_slots")[s].get("slot_size"))
			for wi in catalog.size():
				if int(catalog[wi]["slot_size"]) != size:
					continue
				var ov: Array = []
				ov.resize(md.get("weapon_slots").size())
				ov[s] = load(catalog[wi]["path"])
				Game.loadout["weapon_overrides"] = ov
				h.call("_update_mech_panel")
				await get_tree().process_frame
				picker = h.find_child("WeaponPicker", true, false)  # rebuilt by _update_mech_panel
				var row: Node = picker.get_node_or_null("Slot%d" % s) if picker != null else null
				var info: Button = row.find_child("Info", true, false) if row != null else null
				if info == null:
					continue
				var name := String(catalog[wi]["name"])
				info.pressed.emit()
				for f in 4:  # the wrapped text settles a layout pass or two later
					await get_tree().process_frame
				var box: Control = h.get("_info_box")
				var r := box.get_global_rect()
				var out := maxf(maxf(vp.position.y - r.position.y, r.end.y - vp.end.y), maxf(vp.position.x - r.position.x, r.end.x - vp.end.x))
				checked += 1
				if out > 0.5 and out > worst_out:
					worst_out = out
					worst = "%s slot %d: %s (%.0f px past the edge, box %s in %s)" % [path.get_file(), s, name, out, r, vp]
				if box.visible:
					info.pressed.emit()  # close
				await get_tree().process_frame
	if checked < 30:
		_fail("only %d info boxes opened" % checked)
	if worst != "":
		_fail("an info box leaves the window: " + worst)
	print("[probe] info_box_fit done (%d boxes, all inside %s)" % [checked, vp.size])
	get_tree().quit(0)
