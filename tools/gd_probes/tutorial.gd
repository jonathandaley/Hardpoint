extends Node
# T581 probe: every tutorial chapter, from the index, completes on its scripted run -- each step's
# done-check fires on the action it teaches (keys held, guns fired, a beacon stood on, the bot killed,
# hangar picks changed, a skill bought) and steps with nothing to do on ENTER (T612: no CONTINUE button
# anywhere -- the mouse is captured; ENTER also takes a finished chapter's NEXT). The chapter is ticked in the
# profile; chapter 3 flies two of the same gun, chapter 4 two different ones; no tutorial match ends itself.

const T := preload("res://scripts/Tutorial.gd")
const BotNames := preload("res://scripts/BotNames.gd")

func _fail(msg: String) -> void:
	push_error("[probe] tutorial FAIL: " + msg)
	get_tree().quit(1)

func _dir() -> Node:
	var d := get_tree().get_nodes_in_group("tutorial")
	return d[0] if not d.is_empty() and not d[0].is_queued_for_deletion() else null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _run() -> void:
	get_tree().current_scene = null  # the probe stays under the root while the tutorial changes scenes
	Game.settings["bot_difficulty"] = 4  # T616: a player whose bots are Elite still meets an Easy, plain bot
	if T.bind_text("{move_forward}/{fire_primary}/{fire_secondary}") != "W/LEFT-CLICK/RIGHT-CLICK":
		_fail("bindings text: " + T.bind_text("{move_forward}/{fire_primary}/{fire_secondary}"))
		return
	get_tree().change_scene_to_file(T.INDEX)
	for i in 3:
		await get_tree().process_frame
	var idx := get_tree().current_scene
	if idx == null or idx.get_node_or_null("Center/Box/Grid/Chapter%d" % T.CHAPTERS.size()) == null:
		_fail("the index lists no chapter %d" % T.CHAPTERS.size())
		return
	var screen := Rect2(Vector2.ZERO, Vector2(640, 360))  # the canvas (stretch mode canvas_items)
	for b in idx.find_children("*", "Button", true, false):
		if not screen.encloses((b as Button).get_global_rect()):
			_fail("index button %s off screen at %s" % [b.name, (b as Button).get_global_rect()])
			return
	(idx.get_node("Center/Box/Grid/Chapter1") as Button).pressed.emit()
	for c in T.CHAPTERS.size():
		var ch: Dictionary = T.CHAPTERS[c]
		for i in 20:
			await get_tree().process_frame
		var d := _dir()
		if d == null or int(d.get("chapter")) != c:
			_fail("chapter %d (%s) didn't start" % [c + 1, ch["id"]])
			return
		if ch["id"] == "hangar":  # T617: the hangar answers a player's click (a squad slot opens its mech page)
			if get_tree().paused:
				_fail("the hangar chapter started with the game paused (frozen screen)")
				return
			var h := get_tree().current_scene
			var slot: Button = (h.get("_slot_btns") as Array)[0]
			var at := slot.get_global_rect().get_center()
			for down in [true, false]:
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = down
				ev.position = at
				get_viewport().push_input(ev, true)
			await get_tree().process_frame
			if int(h.get("_detail_slot")) != 0:
				_fail("the hangar chapter's hangar didn't answer a click on squad slot 1")
				return
		for s in (ch["steps"] as Array).size():
			var check: String = ch["steps"][s]["check"]
			var ok := false
			for f in 60 * 30:
				await get_tree().physics_frame
				d = _dir()
				if d == null:
					_fail("chapter %s ended itself at step %d (scene %s)" % [ch["id"], s + 1, get_tree().current_scene.scene_file_path])
					return
				if int(d.get("step")) > s or d.get("_done"):
					if check == "grouped" and f < 30:
						_fail("chapter %s: the number-key step passed before a key was pressed (frame %d)" % [ch["id"], f])
						return
					ok = true
					break
				if f == 0 and not ch.has("arena"):  # T631: the panel never sits on a button the screen offers (before acting)
					var cs := get_tree().current_scene
					var panel: Control = d.find_children("*", "PanelContainer", true, false)[0]
					for b in (cs.find_children("*", "BaseButton", true, false) if cs != null else []):
						if (b as Control).is_visible_in_tree() and panel.get_global_rect().has_point((b as Control).get_global_rect().get_center()):
							_fail("chapter %s step %d: the tutorial box covers %s ('%s')" % [ch["id"], s + 1, b.name, b.get("text")])
							return
				_act(d, check, f)
			Input.action_release("move_forward")
			if not ok:
				_fail("chapter %s step %d (%s) never completed" % [ch["id"], s + 1, check if check != "" else "CONTINUE"])
				return
		if not T.done_ids().has(ch["id"]):
			_fail("chapter %s not ticked in the profile" % ch["id"])
			return
		if ch.has("arena"):
			var me: Node = get_tree().current_scene.get("player_mech")
			var guns: Array = (me.get("_weapons") as Array).map(func(w): return w.scene_file_path)
			if guns.size() != 2 or (guns[0] == guns[1]) == bool(ch.get("mixed", false)):
				_fail("chapter %s guns %s (mixed=%s)" % [ch["id"], guns, ch.get("mixed", false)])
				return
			for e in Game.mp_active_match["roster"]:  # T616: no Elite name, build, hangar or style on a tutorial bot
				if int(e["peer_id"]) == 0 and (int(e.get("difficulty", -1)) != 0 or BotNames.ELITE.has(e["name"])
						or not (e.get("skills", {}) as Dictionary).is_empty() or e.has("personality")):
					_fail("chapter %s bot %s isn't a plain Easy bot: %s" % [ch["id"], e["name"], e])
					return
		if _button(d, "CONTINUE") != null:
			_fail("chapter %s shows a CONTINUE button" % ch["id"])
			return
		if ch.has("arena") and c + 1 < T.CHAPTERS.size() and not T.CHAPTERS[c + 1].has("arena"):
			get_tree().current_scene.call("_toggle_pause")  # T617: Esc (single player pauses), then NEXT to the hangar
		if c + 1 < T.CHAPTERS.size():
			_enter()  # T612: NEXT
	_button(_dir(), "GO PLAY").pressed.emit()
	for i in 5:
		await get_tree().process_frame
	if _dir() != null or Game.tutorial_hold_end or get_tree().current_scene.scene_file_path != T.HANGAR:
		_fail("GO PLAY left the tutorial running or not in the hangar")
		return
	print("[probe] tutorial done")
	get_tree().quit(0)

## T612: the Enter key, as a player presses it (through the viewport, so Tutorial._input sees it).
func _enter() -> void:
	for down in [true, false]:
		var k := InputEventKey.new()
		k.keycode = KEY_ENTER
		k.physical_keycode = KEY_ENTER
		k.pressed = down
		get_viewport().push_input(k)

func _button(d: Node, prefix: String) -> Button:
	for b in d.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(prefix) and not b.is_queued_for_deletion():
			return b
	return null

## The scripted player: what a step asks for, once a frame.
func _act(d: Node, check: String, f: int) -> void:
	var cs := get_tree().current_scene
	var me: Node3D = cs.get("player_mech") if cs != null and cs.scene_file_path == T.ARENA else null
	match check:
		"":
			if _button(d, "CONTINUE") != null:
				_fail("a step shows a CONTINUE button (T612: ENTER)")
			elif f % 20 == 10:
				_enter()
		"in_hangar":
			if cs != null and cs.scene_file_path == T.SIGNIN:
				(cs.get_node("NameEdit") as LineEdit).text = "Probe"
				cs.call("_confirm")
		"spawned":
			if cs.get("_start_pick_open") and f % 10 == 5:
				cs.get("hud").squad_slot_selected.emit(0)
				cs.get("hud").spawn_selected.emit(0)
		"walked":
			Input.action_press("move_forward")
			if f % 360 == 359 and me != null:  # a wall ahead: turn
				(me.get("torso") as Node3D).rotate_y(1.0)
		"looked":
			if me != null:
				(me.get("torso") as Node3D).rotate_y(0.05)
		"fired":
			if me != null:
				for i in (me.get("_weapons") as Array).size():
					me.fire_weapon(i)
		"grouped":  # T614: nothing pressed yet -> the step waits; then the number key, as a player presses it
			if f == 30:
				Input.action_press("weapon_slot_1")
			elif f == 32:
				Input.action_release("weapon_slot_1")
		"fired_group":
			if me != null:
				var aset: Array = me.get("_active_set")
				me.fire_weapon(aset.find(true))
		"ability":
			if me != null and f % 30 == 1:
				me._activate_ability(me.get("_abilities")[0])
		"captured":
			if me != null and f == 1:
				var b: Node3D = get_tree().get_nodes_in_group("beacons")[0]
				me.global_position = b.global_position + Vector3(0, 1, 0)
				me.velocity = Vector3.ZERO
		"kill":
			if me != null and f % 30 == 1:
				for m in get_tree().get_nodes_in_group("mechs"):
					if int(m.get("team")) != int(me.get("team")) and float(m.get("health")) > 0.0:
						m.set("invincible", false)
						m.take_damage(100000.0, me)
		"mech_swapped":
			if f == 1:
				var sq: Array = Game.loadout["squad"].duplicate()
				sq[0] = "res://resources/mechs/Heron.tres" if sq[0] != "res://resources/mechs/Heron.tres" else T.PEG
				Game.loadout["squad"] = sq
		"weapon_swapped":
			if f == 1:
				Game.set_slot_weapons(0, [T.SHOTGUN, T.SHOTGUN])
		"info":
			if f == 1:
				for b in cs.find_children("*", "Button", true, false):
					if b.has_meta("info"):
						(b as Button).pressed.emit()
						break
		"skill":
			if f == 1:
				for k in Game.SKILL_TREE:
					if Game.unlock_skill(k):
						break
		"mp_entry":
			if f == 1:
				cs.call("_open_mp_entry", 0)
