extends CanvasLayer
## T581 (user 2026-11-28: "No f9 as part of tutorial. All weapons should be the same on each mech for
## tutorial, until the tutorial for the number keys. Probably have a tutorial index, where you can play
## through every one if you want, but can stop after each subsection and go play." / "The regular tutorial
## should walk you through everything, from entering your callsign, then playing a match, then modifying
## your hangar and beyond."): the tutorial director. CHAPTERS are data -- steps {text, check}; this node
## sits under the root (it outlives scene changes), shows the step and polls its check (_c_<check>;
## "" = press ENTER, T612). The real SignIn / Arena / Hangar / bots, no new map, offline (works in the browser).
## Leaving the chapter's screens (pause > quit, another menu) ends it.

const PEG := "res://resources/mechs/Pegasus.tres"
const RIFLE := "res://scenes/weapons/RifleLight.tscn"
const SHOTGUN := "res://scenes/weapons/ShotgunLight.tscn"
const ARENA := "res://scenes/arena/Arena.tscn"
const HANGAR := "res://scenes/ui/Hangar.tscn"
const SIGNIN := "res://scenes/ui/SignIn.tscn"
const MP_ENTRY := "res://scenes/ui/MPEntry.tscn"
const INDEX := "res://scenes/ui/TutorialIndex.tscn"
const _BotNames := preload("res://scripts/BotNames.gd")

## arena: [ally bots, enemy bots] (an Arena chapter); mixed: the mech's two guns differ (else both the same);
## pick: the player picks mech + drop point (else the first of each); scenes: the screens it may visit.
const CHAPTERS := [
	{"id": "welcome", "title": "WELCOME + CALLSIGN", "scenes": [SIGNIN, HANGAR], "steps": [
		{"text": "Welcome to HARDPOINT. Type your callsign (the name other pilots see) and press ENTER.", "check": "in_hangar"}]},
	{"id": "move", "title": "MOVE + LOOK", "arena": [0, 0], "pick": true, "steps": [
		{"text": "Pick a mech, then the spot to drop in.", "check": "spawned"},
		{"text": "Walk with {move_forward} {move_left} {move_back} {move_right}.", "check": "walked"},
		{"text": "Look around with the mouse. Your legs walk; your torso and guns turn where you look.", "check": "looked"}]},
	{"id": "shoot", "title": "SHOOT", "arena": [0, 0], "steps": [
		{"text": "Hold {fire_primary} to fire. Both guns on this mech are the same, so one trigger fires them all.", "check": "fired"},
		# T613 (HUMAN_FOUND 2026-12-03: "r only reloads non-RWF weapons"): rifles refill as they fire (REFILLING)
		{"text": "This rifle refills as it fires: it never needs a reload. Guns that run dry instead (machine gun, sniper, rockets) reload by themselves; press {reload} to reload one early.", "check": ""}]},
	{"id": "groups", "title": "WEAPON GROUPS", "arena": [0, 0], "mixed": true, "steps": [
		{"text": "This mech carries two different guns: a rifle and a shotgun. {fire_primary} fires both.", "check": "fired"},
		# T614 (HUMAN_FOUND 2026-12-03: "ends immediately after pressing right click, and doesn't cover the number keys"):
		# every gun starts in the right-click group (Mech._build_weapon_list), so a number key takes one OUT
		{"text": "Right now {fire_secondary} fires both too. Press {weapon_slot_1} or {weapon_slot_2} to take that gun out of your {fire_secondary} group (again puts it back). Its icon dims, bottom right.", "check": "grouped"},
		{"text": "Now hold {fire_secondary}: it fires only the gun still in the group.", "check": "fired_group"}]},
	{"id": "ability", "title": "ABILITY", "arena": [0, 0], "steps": [
		{"text": "Press {ability_1} for your mech's ability. This one jumps and repairs.", "check": "ability"},
		{"text": "Every mech has its own ability. Read what it does with the (i) in the hangar.", "check": ""}]},
	{"id": "beacons", "title": "BEACONS", "arena": [0, 0], "steps": [
		{"text": "The circles on your minimap are beacons. Stand on one until it turns your color.", "check": "captured"},  # T615: Minimap draws circles
		{"text": "Every beacon your team holds drains the enemy's score. Hold more than they do and you win.", "check": ""}]},
	{"id": "fight", "title": "FIRST FIGHT", "arena": [0, 1], "pick": true, "steps": [
		{"text": "Pick a mech and a drop point.", "check": "spawned"},
		{"text": "One Easy bot is out there. Find it and destroy it.", "check": "kill"},
		{"text": "Lose a mech and you pick the next one from your squad of five, then where it drops in. Lose all five and the match is lost.", "check": ""}]},
	{"id": "hangar", "title": "HANGAR", "scenes": [HANGAR], "steps": [
		{"text": "This is your hangar: a squad of five mechs. Click a squad slot, then pick a different mech for it.", "check": "mech_swapped"},
		{"text": "Now change one of its weapons.", "check": "weapon_swapped"},
		{"text": "Click an (i) to read what a mech or weapon does. The bars compare its stats.", "check": "info"}]},
	{"id": "skills", "title": "PILOT SKILLS", "scenes": [HANGAR], "steps": [
		{"text": "Open the PILOT tab. Every level you reach gives you one skill point.", "check": ""},
		{"text": "Spend a point: click a skill, then buy it.", "check": "skill"}]},
	{"id": "lan", "title": "PLAY WITH FRIENDS", "scenes": [HANGAR, MP_ENTRY], "steps": [
		{"text": "FIND MATCH > SINGLE PLAYER plays against bots. HOST GAME and JOIN GAME play with friends on your network. Open one.", "check": "mp_entry"}]},
]

static func done_ids() -> Array:
	return Game.profile.get("tutorial_done", [])

## Start chapter i (ends any running one).
static func start(i: int) -> void:
	_run(i, CHAPTERS[i])

## T582: a TRY IT drill (from a hangar (i) box): a chapter built by drill_weapon / drill_mech.
static func start_drill(d: Dictionary) -> void:
	_run(-1, d)

static func _run(i: int, d: Dictionary) -> void:
	var tree := Game.get_tree()
	# T617 (HUMAN_FOUND 2026-12-03: chapter 8 "sticks right away, can't click on anything"): Esc in a single-player
	# arena pauses the tree, and this director runs paused, so NEXT took the pause into the hangar (frozen)
	tree.paused = false
	for old in tree.get_nodes_in_group("tutorial"):
		old.set("_handoff", true)
		old.queue_free()
	var t: CanvasLayer = load("res://scripts/Tutorial.gd").new()
	t.set("chapter", i)
	t.set("def", d)
	tree.root.add_child(t)

# ---- T582 (user 2026-11-28: "Possibly link to a tutorial for each (i) marker? Make it really easy to
# understand how each weapon and mech works in context?"): TRY IT drills. Data: a weapon family (the
# catalog name's first word) -> how to use it; a mech's drill reads its ability line from its own
# description. A target dummy (the one enemy bot, parked) stands 25 m ahead.

const DRILL_HOW := {
	"RIFLE": "Put the crosshair on the target and hold {fire_primary}.",
	"SNIPER": "Long range, slow and heavy: aim and fire {fire_primary}. With the Scope skill the mouse wheel zooms.",
	"MG": "Hold {fire_primary} on the target: it spins up and fires faster the longer you hold.",
	"SHOTGUN": "Pellets spread: walk close to the target, then fire {fire_primary}.",
	"MISSILE": "Fire {fire_primary} at the target: the salvo splashes around it.",
	"ROCKET": "Hold the crosshair on the target until the lock box fills, then fire {fire_primary}.",
	"LASER": "Hold {fire_primary} and keep the beam on the target.",
	"ARC": "Hold the crosshair on the target until it locks, then fire {fire_primary}: the lightning can't miss.",
	"INFERNO": "Walk close and hold {fire_primary}: the cone sets the target burning.",
	"RIME": "Hold {fire_primary} with the target near the crosshair: the spray finds it, and the longer it holds, the slower the target walks.",  # T664, T682
	"MORTAR": "Roll the mouse wheel to put the landing ring on the target, then fire {fire_primary}. It lobs over walls.",
	"ORBITAL": "Fire {fire_primary}: the map opens -- click the target on it. The strike lands 10 s later and hits everything in the ring.",
	"SWARM": "Lock the target, then fire {fire_primary}: the rockets home in and loop back if they miss.",
	"PATIENCE": "It charges by itself (the longer, the harder: up to 12 s). Wait, then fire {fire_primary} with the crosshair on the target.",
}

static func drill_weapon(cat: Dictionary) -> Dictionary:
	var fam: String = String(cat["name"]).get_slice(" ", 0)
	var mech: String = "res://resources/mechs/Everest.tres" if int(cat["slot_size"]) == 1 else PEG  # every slot fits it
	return {"id": "drill:" + String(cat["path"]), "title": "TRY IT: " + String(cat["long"]), "arena": [0, 1], "dummy": true,
		"mech": mech, "guns": [cat["path"], cat["path"]], "steps": [
		{"text": DRILL_HOW.get(fam, "Aim at the target and fire {fire_primary}."), "check": "hit"}]}

static func drill_mech(path: String) -> Dictionary:
	var md: Resource = load(path)
	var steps: Array = []
	# T684: the ability's first sentence (a "3.5 m" doesn't end it)
	var m := RegEx.create_from_string("([A-Z+ ]+) \\(SPACE\\): (.*?\\.)(?:\\s|$)").search(String(md.get("description")))
	if m != null:
		steps.append({"text": "Press {ability_1}: %s. %s" % [m.get_string(1).strip_edges(), m.get_string(2).strip_edges()], "check": "ability"})
	steps.append({"text": "Now hit the target with %s's guns ({fire_primary})." % String(md.get("display_name")).to_upper(), "check": "hit"})
	return {"id": "drill:" + path, "title": "TRY IT: " + String(md.get("display_name")).to_upper(), "arena": [0, 1], "dummy": true,
		"mech": path, "guns": [], "steps": steps}

var chapter := 0  # -1: a drill
var def: Dictionary = {}
var step := 0
var _handoff := false  # a next chapter takes over: keep the loadout we changed
var _done := false
var _free_play := false  # T684: a drill past its last step -- no more checks
var _arrived := false  # reached one of the chapter's screens (before that, the launch is still loading it)
var _seen := {}  # per step: what its check has watched so far
var _text: Label
var _buttons: HBoxContainer
var _panel: PanelContainer

func _ch() -> Dictionary:
	return def

func _ready() -> void:
	add_to_group("tutorial")
	if chapter < 0:
		add_to_group("drill")  # T684: Arena leaves Esc to us
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	var panel := PanelContainer.new()  # bottom center, between the weapon HUD and the edge: clear of the HUD bars and the pickers
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.06, 0.1, 0.92)
	bg.border_color = Color(0.2, 0.5, 1.0)
	bg.set_border_width_all(1)
	bg.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", bg)
	add_child(panel)  # placed by _place_panel (T631)
	_panel = panel
	var box := VBoxContainer.new()
	panel.add_child(box)
	var head := Label.new()
	# T684 (user 2026-12-10: "there should be no timed cutoff, just a banner reading (ESC TO EXIT)")
	head.text = _ch()["title"] + "   (ESC TO EXIT)" if chapter < 0 else "TUTORIAL %d/%d  %s" % [chapter + 1, CHAPTERS.size(), _ch()["title"]]
	head.add_theme_font_size_override("font_size", 10)
	head.modulate = Color(0.6, 0.75, 1.0)
	box.add_child(head)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 12)
	_text.custom_minimum_size = Vector2(370, 0)
	box.add_child(_text)
	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_END
	box.add_child(_buttons)
	if not Game.has_meta("tutorial_loadout"):  # the player's own picks, back when the tutorial ends
		if Game.loadout.has("sp_map_def"):  # T670: their map pick, kept aside by a gauntlet / quick match: setup_sp_match would fly the drill there
			Game.loadout["map_def"] = Game.loadout["sp_map_def"]
			Game.loadout.erase("sp_map_def")
		Game.set_meta("tutorial_loadout", {"team_size": Game.loadout.get("team_size", 1), "mode": Game.loadout.get("mode", "beacons"),
			"sp_bots": Game.loadout.get("sp_bots"), "map_def": Game.loadout.get("map_def")})
	_show_step()
	_launch.call_deferred()

func _launch() -> void:
	var ch := _ch()
	if ch.has("arena"):
		Game.tutorial_hold_end = int(ch["arena"][1]) == 0 or ch.get("dummy", false)  # no real foe: nothing should end it; the fight ends like a match
		Game.loadout["team_size"] = 1
		Game.loadout["mode"] = "beacons"
		Game.loadout["sp_bots"] = ch["arena"]
		Game.loadout["map_def"] = load("res://resources/maps/MathTemple.tres")
		Game.setup_sp_match()
		var guns: Array = ch.get("guns", [RIFLE, SHOTGUN] if ch.get("mixed", false) else [RIFLE, RIFLE])
		var mech: String = ch.get("mech", PEG)
		var roster: Array = Game.mp_active_match["roster"]
		var taken: Array = roster.map(func(e): return e.get("name", ""))
		for e in roster:
			if int(e["peer_id"]) != 0:
				e["squad"] = range(5).map(func(_i): return {"mech": mech, "weapons": guns.duplicate()})
			else:
				# T616 (HUMAN_FOUND 2026-12-03: the Easy bot was "vantablack"): the roster dealt the bot by the saved
				# difficulty -- an Elite's name with its build, hangar and style; a tutorial bot is a plain Easy one,
				# a Pegasus with rifles (not the player's mech: a drill's Everest dummy held its shield slab up)
				e["squad"] = range(5).map(func(_i): return {"mech": PEG, "weapons": [RIFLE, RIFLE]})
				e["difficulty"] = 0
				e["skills"] = {}
				e.erase("personality")
				e.erase("elite")
				if _BotNames.ELITE.has(e["name"]):
					e["name"] = _BotNames.next_name(taken, false)
					taken.append(e["name"])
		get_tree().change_scene_to_file(ARENA)
	else:
		Game.tutorial_hold_end = false
		var first: String = ch["scenes"][0]
		if _scene_path() != first:
			get_tree().change_scene_to_file(first)

func _exit_tree() -> void:
	if _handoff:
		return
	Game.tutorial_hold_end = false
	Game.ui_needs_pointer = false
	if Game.has_meta("tutorial_loadout"):
		var keep: Dictionary = Game.get_meta("tutorial_loadout")
		for k in keep:
			if keep[k] == null:
				Game.loadout.erase(k)
			else:
				Game.loadout[k] = keep[k]
		Game.remove_meta("tutorial_loadout")

func _scene_path() -> String:
	var s := get_tree().current_scene
	return s.scene_file_path if s != null else ""

func _arena() -> Node:
	var s := get_tree().current_scene
	return s if s != null and s.scene_file_path == ARENA else null

func _me() -> Node3D:
	var a := _arena()
	if a == null:
		return null
	var m = a.get("player_mech")
	return m if m != null and is_instance_valid(m) and float(m.get("health")) > 0.0 else null

# ---- steps ----

func _show_step() -> void:
	for b in _buttons.get_children():
		b.queue_free()
	_buttons.visible = false
	if _done:
		_text.text = "CHAPTER DONE."
		if chapter + 1 < CHAPTERS.size():
			_button("NEXT: " + CHAPTERS[chapter + 1]["title"] + "  [ENTER]", func() -> void: start(chapter + 1))
		_button("GO PLAY", _go_play)
		_button("INDEX", func() -> void: _leave(INDEX))
		return
	_text.text = bind_text(_ch()["steps"][step]["text"])
	if _ch()["steps"][step]["check"] == "":
		_text.text += "\n" + ENTER_TEXT

## T612 (HUMAN_FOUND 2026-12-03: "Don't have a Continue button anywhere in the tutorial, as the mouse is captured.
## You could do a press enter to continue instead."): ENTER moves on -- a step with nothing to do, the no-skill-
## point note, a finished chapter's first choice (NEXT). Only the Enter keys: ui_accept is Space too (an ability).
const ENTER_TEXT := "Press ENTER to continue."

func _input(e: InputEvent) -> void:
	if chapter < 0 and e.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_play()  # T684: Esc leaves a drill
		return
	var k := e as InputEventKey
	if k == null or not k.pressed or k.echo or not (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER):
		return
	if _done:
		var first: Button = null
		for b in _buttons.get_children():
			if not b.is_queued_for_deletion():
				first = b
				break
		if first == null:
			return
		first.pressed.emit()
	elif _seen.get("enter", false) or _ch()["steps"][step]["check"] == "":
		_advance()
	else:
		return
	get_viewport().set_input_as_handled()

func _button(label: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	_buttons.add_child(b)
	_buttons.visible = true

func _advance() -> void:
	if chapter < 0 and step + 1 >= (_ch()["steps"] as Array).size():
		_free_play = true  # T684: a drill runs on after its last step, until Esc or its target dies
		return
	_seen = {}
	step += 1
	if step >= (_ch()["steps"] as Array).size():
		_done = true
		if chapter < 0:
			_show_step()
			return
		var ids: Array = done_ids().duplicate()
		if not ids.has(_ch()["id"]):
			ids.append(_ch()["id"])
		Game.profile["tutorial_done"] = ids
		Game.save_profile()
	_show_step()

func _go_play() -> void:
	_leave(HANGAR)

func _leave(path: String) -> void:
	get_tree().paused = false  # T617
	queue_free()
	get_tree().change_scene_to_file(path)

## T631 (HUMAN_FOUND 2026-12-03: "The tutorial box blocks the play button for chapter 10."): in the arena the box sits
## bottom center (clear of the HUD); on any other screen it is a little narrower and takes the first spot -- bottom,
## top, middle -- that covers no button's middle (FIND MATCH, the squad slots, the tabs ...).
func _place_panel() -> void:
	var s := get_tree().current_scene
	var arena := s == null or s.scene_file_path == ARENA
	_text.custom_minimum_size.x = 370.0 if arena else 290.0
	_panel.reset_size()
	var vp := get_viewport().get_visible_rect().size
	var sz := _panel.get_combined_minimum_size()
	var x := (vp.x - sz.x) / 2.0
	var ys: Array = [vp.y - sz.y - 4.0] if arena else [vp.y - sz.y - 4.0, 2.0, (vp.y - sz.y) / 2.0]
	var mids: Array = []
	if not arena:
		for b in s.find_children("*", "BaseButton", true, false):
			if (b as Control).is_visible_in_tree():
				mids.append((b as Control).get_global_rect().get_center())
	_panel.position = Vector2(x, ys[0])  # nowhere free: the bottom
	for y in ys:
		var r := Rect2(Vector2(x, y), sz)
		if not mids.any(func(p): return r.has_point(p)):
			_panel.position = r.position
			return

func _process(_delta: float) -> void:
	_place_panel()  # ponytail: a button search a frame on menu screens (a few hundred nodes); throttle if it shows
	var here := _scene_path()
	var ok: Array = [ARENA] if _ch().has("arena") else _ch()["scenes"]
	if ok.has(here):
		_arrived = true
	elif _arrived and here != "":
		queue_free()  # the player left the chapter's screens
		return
	if _done:
		if _arena() != null:  # buttons need the pointer; the arena would take it back
			Game.ui_needs_pointer = true
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Game.set_mouse_captured(false)
		return
	var a := _arena()
	if a != null and not _ch().get("pick", false) and a.get("_start_pick_open"):
		a.get("hud").squad_slot_selected.emit(0)
		a.get("hud").spawn_selected.emit(0)
	if a != null and _ch().get("dummy", false):
		_park_dummies(a)
	var check: String = _ch()["steps"][step]["check"]
	if check != "" and not _free_play and call("_c_" + check):
		_advance()

## "{action}" -> the key bound to it now ("W", "LEFT-CLICK").
static func bind_text(t: String) -> String:
	var rx := RegEx.create_from_string("\\{([a-z_0-9]+)\\}")
	for m in rx.search_all(t):
		t = t.replace(m.get_string(), key_name(m.get_string(1)))
	return t

static func key_name(action: String) -> String:
	for ev in (InputMap.action_get_events(action) if InputMap.has_action(action) else []):
		if ev is InputEventMouseButton:
			return {MOUSE_BUTTON_LEFT: "LEFT-CLICK", MOUSE_BUTTON_RIGHT: "RIGHT-CLICK"}.get((ev as InputEventMouseButton).button_index, "MOUSE")
		if ev is InputEventKey:
			var k := ev as InputEventKey
			return OS.get_keycode_string(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode).to_upper()  # ponytail: US layout names
	return action.to_upper()

# ---- done-checks (polled each frame; _seen holds what a step watched) ----

func _c_in_hangar() -> bool:
	return _scene_path() == HANGAR

func _c_mp_entry() -> bool:
	return _scene_path() == MP_ENTRY

func _c_spawned() -> bool:
	return _me() != null and not _arena().get("_start_pick_open")

func _c_walked() -> bool:
	var me := _me()
	if me == null:
		return false
	if not _seen.has("from"):
		_seen["from"] = me.global_position
	var d: Vector3 = me.global_position - (_seen["from"] as Vector3)
	return Vector2(d.x, d.z).length() > 8.0

func _c_looked() -> bool:
	var me := _me()
	if me == null:
		return false
	var yaw: float = (me.get("torso") as Node3D).global_rotation.y
	_seen["turned"] = float(_seen.get("turned", 0.0)) + absf(angle_difference(float(_seen.get("yaw", yaw)), yaw))
	_seen["yaw"] = yaw
	return float(_seen["turned"]) > PI * 0.5

## Shots per weapon slot since the step began: a gun's cooldown starting = a shot.
func _shots() -> Array:
	var me := _me()
	var weapons: Array = me.get("_weapons") if me != null else []
	var n: Array = _seen.get("shots", [])
	var was: Array = _seen.get("cool", [])
	n.resize(weapons.size())
	was.resize(weapons.size())
	for i in weapons.size():
		var c: bool = is_instance_valid(weapons[i]) and float(weapons[i].get("_cooldown")) > 0.0
		if c and not was[i]:
			n[i] = int(n[i] if n[i] != null else 0) + 1
		was[i] = c
	_seen["shots"] = n
	_seen["cool"] = was
	return n.map(func(x): return 0 if x == null else int(x))

func _c_fired() -> bool:
	return _shots().reduce(func(a, b): return a + b, 0) >= 5

## T614: a number key changed the group since the step began, and it holds some guns but not all (it starts full).
func _c_grouped() -> bool:
	var me := _me()
	if me == null:
		return false
	var aset: Array = me.get("_active_set")
	if not _seen.has("group0"):
		_seen["group0"] = aset.duplicate()
	return aset != _seen["group0"] and aset.has(true) and aset.has(false)

## Only the right-click group fired: 3+ shots from it, none from the rest.
func _c_fired_group() -> bool:
	var me := _me()
	if me == null:
		return false
	var s := _shots()
	var aset: Array = me.get("_active_set")
	var grp := 0
	for i in s.size():
		if i < aset.size() and aset[i]:
			grp += s[i]
		elif s[i] > 0:
			_seen.erase("shots")  # a primary burst: start over
			return false
	return grp >= 3

func _c_ability() -> bool:
	var me := _me()
	if me == null:
		return false
	if me.has_method("charging") and me.charging():  # Taurus CHARGE: a toggle, no cooldown
		return true
	for d in [me.get("_ability_cooldowns"), me.get("_ability_active_timers")]:
		for v in (d as Dictionary).values():
			if float(v) > 0.0:
				return true
	return false

func _c_captured() -> bool:
	var me := _me()
	if me == null:
		return false
	for b in get_tree().get_nodes_in_group("beacons"):
		if int(b.get("owner_team")) == int(me.get("team")):
			return true
	return false

func _c_kill() -> bool:
	var me = _arena().get("player_mech") if _arena() != null else null
	if me == null:
		return false
	for m in get_tree().get_nodes_in_group("mechs"):
		if int(m.get("team")) != int(me.get("team")) and not m.is_connected("died", _on_foe_died):
			m.died.connect(_on_foe_died)
	return _seen.has("kill")

func _on_foe_died() -> void:
	_seen["kill"] = true

func _hangar_state() -> Array:
	return [Game.loadout.get("squad", []).duplicate(), range(5).map(func(i): return Game.slot_weapons(i).duplicate())]

func _c_mech_swapped() -> bool:
	if not _seen.has("was"):
		_seen["was"] = _hangar_state()
	return _hangar_state()[0] != _seen["was"][0]

func _c_weapon_swapped() -> bool:
	if not _seen.has("was"):
		_seen["was"] = _hangar_state()
	return _hangar_state()[1] != _seen["was"][1]

func _c_info() -> bool:
	var s := get_tree().current_scene
	var box = s.get("_info_box") if s != null else null
	return box != null and is_instance_valid(box) and (box as Control).visible  # only a click on an (i) shows it

func _c_skill() -> bool:
	var total: int = (Game.profile.get("skills", {}) as Dictionary).values().reduce(func(a, b): return a + int(b), 0)
	if not _seen.has("skills"):
		_seen["skills"] = total
		if Game.skill_points_available() < 1:
			_text.text = "No skill point to spend yet: you get one each level. Come back after a match or two.\n" + ENTER_TEXT
			_seen["enter"] = true  # T612
	return total > int(_seen["skills"])

## T582: the drill's target -- every enemy mech (a respawn too) parked 25 m ahead of where the player
## dropped in, standing still (its physics off: no walking, no shooting). Hits on it end "hit" steps.
func _park_dummies(a: Node) -> void:
	var me := _me()
	if me == null:
		return
	if not _seen.has("spot"):
		var fwd: Vector3 = -(me.get("torso") as Node3D).global_transform.basis.z
		var at: Vector3 = me.global_position + Vector3(fwd.x, 0.0, fwd.z).normalized() * 25.0
		var hit := me.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 30.0, at + Vector3.DOWN * 30.0, 1))
		set_meta("spot", (hit["position"] as Vector3) if not hit.is_empty() else at)
		_seen["spot"] = true
	for m in get_tree().get_nodes_in_group("mechs"):
		if int(m.get("team")) != int(me.get("team")) and not m.has_meta("dummy") and float(m.get("health")) > 0.0:
			m.set_meta("dummy", true)
			m.set_physics_process(false)
			m.global_position = (get_meta("spot") as Vector3) + Vector3.UP * 0.1
			m.damaged.connect(func() -> void: _seen["hit"] = true)
			m.died.connect(func() -> void:
				_seen["hit"] = true
				if chapter < 0:  # T684: "It should exit automatically if the enemy dies" -- a beat to see it go
					get_tree().create_timer(1.5, true).timeout.connect(_go_play))

func _c_hit() -> bool:
	return _seen.get("hit", false)
