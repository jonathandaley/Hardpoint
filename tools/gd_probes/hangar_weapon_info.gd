extends Node
# T283 + T308 probe (user 2026-11-05: weapon range "in a drop-down mouseover menu", not the
# name; mech stats "partially occluded by the mech visual, fix that by using more of the space
# under the weapon picker"; T336 "Make the box background opaque"): every weapon in the hangar
# picker has an "i" (T466; was a hover tooltip) that opens, on an opaque box, its
# range; for every roster mech the
# stats text sits under the picker and every line fits inside the picker's width.

func _fail(msg: String) -> void:
	push_error("[probe] hangar_weapon_info FAIL: " + msg)

func _ready() -> void:
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	get_tree().root.add_child.call_deferred(h)
	for i in 3:
		await get_tree().process_frame
	var bad := false
	var roster: Array = h.get_script().get_script_constant_map()["ROSTER"]
	var stats: Label = h.get("mech_stats_label")
	var row_w := -1.0
	# T574: shield HP (with the pilot's Shield Capacity: 4 levels = +20%) and an energy shield's regen
	Game.profile["skills"] = {"shield_capacity": 4}
	var cap := 1.0 + Game.skill_effect_in(Game.profile["skills"], "shield_capacity")
	for path in roster:
		Game.loadout["mech_def"] = load(path)
		h.call("_update_mech_panel")
		await get_tree().process_frame
		var picker: Control = h.find_child("WeaponPicker", true, false)
		if picker == null:
			_fail("%s: no weapon picker" % path.get_file())
			bad = true
			continue
		for lbl in picker.find_children("Weapon", "Label", true, false):
			# T466: the numbers sit behind the row's "i" (was a hover tooltip), on an opaque box
			var info: Button = lbl.get_parent().get_node_or_null("Info")
			var tip: String = String(info.get_meta("info", "")) if info != null else ""
			if not tip.contains("RANGE") or not tip.contains(" m"):
				_fail("%s: weapon %s has no range info (info '%s')" % [path.get_file(), (lbl as Label).text, tip])
				bad = true
				continue
			info.pressed.emit()
			var ib: PanelContainer = h.get("_info_box")
			var box = ib.get_theme_stylebox("panel") if ib != null else null  # T336: opaque box
			if not (box is StyleBoxFlat) or (box as StyleBoxFlat).bg_color.a < 1.0:
				_fail("%s: the weapon info box isn't opaque (%s)" % [path.get_file(), box])
				bad = true
			elif h.call("info_box_text") != tip or not ib.visible:  # T537: rows + bars, then the description
				_fail("%s: weapon %s's info button doesn't open its info" % [path.get_file(), (lbl as Label).text])
				bad = true
			ib.visible = false
		# T482: the rows keep one width whatever the names; T486: a shieldless mech shows its ability
		var mdef: Resource = load(path)
		if row_w < 0.0:
			row_w = picker.get_combined_minimum_size().x
		elif absf(picker.get_combined_minimum_size().x - row_w) > 0.5:
			_fail("%s: the picker is %.0f wide (another mech's was %.0f)" % [path.get_file(), picker.get_combined_minimum_size().x, row_w])
			bad = true
		if not mdef.has_shields and not mdef.has_energy_shield and (stats.text.contains("SHIELDS") or not stats.text.contains("ABILITY:")):
			_fail("%s: no shield, but the stats read '%s'" % [path.get_file(), stats.text.replace("\n", " | ")])
			bad = true
		var want := ""
		if mdef.has_shields:
			want = "SHIELDS: %.0f HP" % (mdef.shield_max_hp * cap)
		elif mdef.has_energy_shield:
			want = "SHIELDS: %.0f HP, +%.0f/s after %.0f s" % [mdef.energy_shield_max_hp * cap, mdef.energy_shield_regen_rate, mdef.energy_shield_regen_delay]
		if want != "" and not stats.text.contains(want):
			_fail("%s: stats read '%s', want '%s'" % [path.get_file(), stats.text.replace("\n", " | "), want])
			bad = true
		var pr := picker.get_global_rect()
		var sr := stats.get_global_rect()
		var font := stats.get_theme_font("font")
		var fs := stats.get_theme_font_size("font_size")
		for line in stats.text.split("\n"):
			var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if sr.position.x + w > pr.end.x + 1.0:
				_fail("%s: stats line '%s' runs %.0f px past the picker into the preview" % [path.get_file(), line, sr.position.x + w - pr.end.x])
				bad = true
		if sr.position.y < pr.end.y - 1.0:
			_fail("%s: stats overlap the picker" % path.get_file())
			bad = true
	if not await _real_clicks(h):
		bad = true
	if bad:
		get_tree().quit(1)
		return
	print("[probe] hangar_weapon_info done (%d mechs)" % roster.size())
	get_tree().quit(0)

## T618 (user 2026-12-03: '"all weapons" and the "try it" buttons don't work'): a player's click -- pushed through
## the viewport, so Hangar._input sees it first, as in the game -- on the (i) box's buttons reaches them.
## (.pressed.emit() above skips _input: it never saw the box eat every click inside it.)
func _click(c: Control) -> void:
	var at := c.get_global_rect().get_center()
	var mv := InputEventMouseMotion.new()
	mv.position = at
	mv.global_position = at
	get_viewport().push_input(mv, true)  # canvas coordinates, as get_global_rect gives them
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		get_viewport().push_input(ev, true)

func _box_button(h: Node, has: String) -> Button:
	for b in (h.get("_info_box") as Node).find_children("*", "Button", true, false):
		if (b as Button).text.contains(has) and (b as Button).is_visible_in_tree():
			return b
	return null

func _real_clicks(h: Node) -> bool:
	h.call("_show_detail_screen", 0)  # where a player meets the box: a squad slot's mech page
	await get_tree().process_frame
	var info: Button = h.find_children("Info", "Button", true, false).filter(func(x): return x.has_meta("weapon_idx")).front()
	info.pressed.emit()
	await get_tree().process_frame
	var all := _box_button(h, "ALL WEAPONS")
	if all == null:
		_fail("no ALL WEAPONS button in a weapon's (i) box")
		return false
	_click(all)
	await get_tree().process_frame
	var table = h.get("_weapon_table")
	if table == null or not is_instance_valid(table) or not (table as Control).visible:
		_fail("a click on ALL WEAPONS opened no weapon table")
		return false
	_click(info)  # any click closes the table
	await get_tree().process_frame
	info.pressed.emit()
	await get_tree().process_frame
	var tryit := _box_button(h, "TRY IT")
	if tryit == null:
		_fail("no TRY IT button in a weapon's (i) box")
		return false
	for c in tryit.pressed.get_connections():  # the drill itself is tutorial_drills'; here only the click
		tryit.pressed.disconnect(c["callable"])
	var got := [false]
	tryit.pressed.connect(func() -> void: got[0] = true)
	_click(tryit)
	await get_tree().process_frame
	if not got[0]:
		_fail("a click on TRY IT never pressed it")
		return false
	print("[probe] hangar_weapon_info: real clicks reach ALL WEAPONS and TRY IT")
	return true
