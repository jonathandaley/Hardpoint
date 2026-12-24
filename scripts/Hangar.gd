extends Control

const MechVisuals = preload("res://scripts/MechVisuals.gd")

const DEBUG_BOT_PICKER := false

# T391: one catalog, Lobby's -- the server's squad whitelist (Game.clean_squad_entry) reads the same lists
const _BotNames := preload("res://scripts/BotNames.gd")  # T658
const _Lobby = preload("res://scripts/Lobby.gd")
const ROSTER: Array = _Lobby.ROSTER
const WEAPON_CATALOG: Array = _Lobby.WEAPON_CATALOG
const _Tutorial := preload("res://scripts/Tutorial.gd")  # T582: TRY IT drills

@onready var mech_panel: Control = $Content/MechPanel
@onready var pilot_panel: Control = $Content/PilotPanel
@onready var pilot_label: Label = $TopBar/PilotLabel
@onready var pilot_name_label: Label = $Content/PilotPanel/PilotName
@onready var pilot_record_label: Label = $Content/PilotPanel/PilotRecord
@onready var mech_name_label: Label = $Content/MechPanel/MechName
@onready var mech_stats_label: Label = $Content/MechPanel/MechStats
@onready var weapon_slot_label: Label = $Content/MechPanel/WeaponSlot
@onready var roster_list: VBoxContainer = $Content/MechPanel/RosterPanel/RosterScroll/RosterList
@onready var bot_roster_list: VBoxContainer = $Content/MechPanel/RosterPanel/BotRosterScroll/BotRosterList

const SQUAD_SIZE := 5
# Default squad uses first 5 non-debug mechs from ROSTER.
const DEFAULT_SQUAD: Array = [
	"res://resources/mechs/Slip.tres",
	"res://resources/mechs/Cesh.tres",
	"res://resources/mechs/Seeker.tres",
	"res://resources/mechs/Hornet.tres",
	"res://resources/mechs/Hippogriff.tres",
]

var _mechs: Array = []
var _selected: int = 0
var _bot_selected: int = 0
var _weapon_indices: Array = []      # WEAPON_CATALOG index per slot for the selected mech
var _weapon_name_labels: Array = []  # Label refs in the picker, updated in-place on cycle

# Squad and mode state
var _squad_paths: Array = []         # 5 mech resource paths
var _squad_mechs: Array = []         # loaded MechDef resources
var _squad_nodes: Array = []         # mech instances in lineup viewport
var _detail_slot: int = -1           # -1 = squad screen, 0-4 = detail for that slot

# Lineup (5-mech) viewport
var _lineup_container: SubViewportContainer = null
var _lineup_viewport: SubViewport = null
var _slot_btns: Array = []
var _slot_labels: Array = []

# Back button (detail screen)
var _back_btn: Button = null

# Single-mech diorama (detail screen)
var _diorama_container: SubViewportContainer = null
var _diorama_viewport: SubViewport = null
var _diorama_spin: Node3D = null
var _diorama_mech_node = null

const MAPS: Array = [
	"res://resources/maps/MathTemple.tres",
	"res://resources/maps/Badlands.tres",
	"res://resources/maps/City.tres",
	"res://resources/maps/Forest.tres",
	"res://resources/maps/Giza.tres",
	"res://resources/maps/Swamp.tres",
	"res://resources/maps/Factory.tres",
	"res://resources/maps/Corvette.tres",
	"res://resources/maps/Glacier.tres",  # T459 / T460
	"res://resources/maps/Caldera.tres",
	"res://resources/maps/Quarry.tres",  # T665
]

var _pilot_stats_label: Label = null
var _prog_nodes_container: Control = null

func _ready() -> void:
	Game.set_mouse_captured(false)
	SoundManager.play_music("hangar")  # T719 (carries on into the lobby)
	weapon_slot_label.visible = false
	_opaque_tooltips()
	var pilot_name: String = Game.profile.get("pilot_name", "Pilot")
	pilot_label.text = pilot_name
	pilot_name_label.text = "NAME: " + pilot_name.to_upper()
	var wins: int = Game.profile.get("wins", 0)
	var losses: int = Game.profile.get("losses", 0)
	pilot_record_label.text = "WINS: %d   LOSSES: %d" % [wins, losses]
	_load_roster()
	_load_squad()
	_ensure_default_mech()
	_build_roster_buttons()
	if DEBUG_BOT_PICKER:
		_ensure_default_bot()
		_build_bot_roster_buttons()
	else:
		_hide_bot_picker()
		if Game.loadout.get("bot_def") == null and _mechs.size() > 0:
			Game.loadout["bot_def"] = _mechs[0]
	# T275 (HUMAN_FOUND 2026-11-05): no team-size picker here any more -- match setup owns it
	# (SP bot counts T251, the lobby). Game.loadout.team_size stays as the SP "fill" default.
	_build_back_btn()
	_setup_lineup_viewport()
	_setup_diorama()
	_init_map_selection()
	_build_pilot_extras()
	_show_tab(0)
	move_child($FindMatchPanel, -1)  # T176: above the controls built in code above
	move_child($PresetPanel, -1)  # T177
	if Game.lobby_hangar:  # T731: opened from the lobby -- FIND MATCH goes back there; TITLE would strand the peer
		$MatchmakingButton.text = "BACK TO LOBBY"
		$MatchmakingButton.pressed.disconnect(_on_matchmaking_pressed)
		$MatchmakingButton.pressed.connect(_on_back_to_lobby)
		$TitleButton.visible = false

func _on_back_to_lobby() -> void:
	SoundManager.play_sfx_2d("ui_click")
	Game.save_loadout()
	Game.set_lobby_hangar(false)
	get_tree().change_scene_to_file("res://scenes/ui/Lobby.tscn")

func _load_squad() -> void:
	var saved: Array = Game.loadout.get("squad", [])
	_squad_paths.clear()
	for i in SQUAD_SIZE:
		var path: String = saved[i] if i < saved.size() else DEFAULT_SQUAD[i % DEFAULT_SQUAD.size()]
		if not ROSTER.has(path):  # T304: e.g. a squad saved with the removed debug mech
			path = DEFAULT_SQUAD[i % DEFAULT_SQUAD.size()]
		_squad_paths.append(path)
	_squad_mechs.clear()
	for path in _squad_paths:
		var md = load(path)
		_squad_mechs.append(md)
	Game.loadout["squad"] = _squad_paths
	# Sync mech_def to slot 0
	if _squad_mechs.size() > 0 and _squad_mechs[0] != null:
		Game.loadout["mech_def"] = _squad_mechs[0]

func _build_back_btn() -> void:
	_back_btn = Button.new()
	_back_btn.name = "BackBtn"
	_back_btn.text = "< BACK"
	_back_btn.offset_left   = 4.0
	_back_btn.offset_top    = 316.0
	_back_btn.offset_right  = 190.0
	_back_btn.offset_bottom = 348.0
	_back_btn.add_theme_font_size_override("font_size", 20)
	_back_btn.pressed.connect(_on_back_pressed)
	add_child(_back_btn)
	_back_btn.visible = false

var _bay: Node3D = null  # T208
const LINEUP_UI := Vector2(640, 210)  # T529: UI units the lineup / preview take
const DIORAMA_UI := Vector2(214, 236)
const LINEUP_MAX_H := 3.55  # T748: m; the lineup camera shows ~4 m (less behind the mech), Kanchenjunga stands 4.05
const LINEUP_YAW := 215.0  # T220 3/4 view; T227: forward is -Z and the camera is at +Z, so 180 + 35 (35 alone was 3/4 AWAY)

func _setup_lineup_viewport() -> void:
	_lineup_container = SubViewportContainer.new()
	# T220: render the 3D lineup at the window's pixel size, shown 1:1 in the 640x210 UI area -- stretched
	# from 640x210 the light weapons blurred into the hull. T529: at the window's REAL size (was 1280x420
	# fixed: blurred again on a 1080p window), MechVisuals.fit_pixels
	_lineup_container.offset_left   = 0.0
	_lineup_container.offset_top    = 0.0
	_lineup_container.stretch = false
	mech_panel.add_child(_lineup_container)

	_lineup_viewport = SubViewport.new()
	MechVisuals.fit_pixels(_lineup_container, _lineup_viewport, LINEUP_UI)
	_lineup_viewport.own_world_3d      = true
	_lineup_viewport.transparent_bg    = false
	_lineup_viewport.handle_input_locally = false
	_lineup_container.add_child(_lineup_viewport)

	var env := Environment.new()
	env.background_mode       = Environment.BG_COLOR
	env.background_color      = Color("#0c0e13")  # T208: repair bay (design)
	env.ambient_light_source  = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color   = Color(0.5, 0.5, 0.6)
	env.ambient_light_energy  = 0.35
	var env_node := WorldEnvironment.new()
	env_node.environment = env
	_lineup_viewport.add_child(env_node)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	light.light_energy     = 0.8  # T208: the gantry downlights carry the scene now
	_lineup_viewport.add_child(light)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size       = 5.5
	cam.position   = Vector3(0.0, 3.5, 10.0)
	cam.look_at_from_position(cam.position, Vector3(0.0, 1.2, 0.0))
	_lineup_viewport.add_child(cam)

	# T208: the repair bay around the 5 mech positions (was a plain platform disc)
	_bay = load("res://scripts/HangarBay.gd").new()
	_bay.name = "HangarBay"
	_lineup_viewport.add_child(_bay)

	_refresh_lineup_mechs()

	# Transparent hit buttons overlaying each mech + name label below.
	# Compute screen-x centers from world positions (orthographic, size=5.5, display 640px wide).
	var spacing := 3.0
	var start_x := -(SQUAD_SIZE - 1) * spacing * 0.5
	var cam_size := 5.5
	var disp_w  := 640.0
	var disp_h  := 210.0
	var aspect  := disp_w / disp_h
	var world_w := cam_size * aspect  # world units visible horizontally

	var style_normal  := StyleBoxFlat.new()
	style_normal.bg_color = Color(0, 0, 0, 0)
	var style_hover   := StyleBoxFlat.new()
	style_hover.bg_color  = Color(1, 1, 1, 0.22)
	var style_pressed := StyleBoxFlat.new()
	style_pressed.bg_color = Color(1, 1, 1, 0.35)

	var btn_w := disp_w * spacing / world_w  # T748: one mech's spacing (disp_w / SQUAD_SIZE overlapped its neighbors 13 px)

	for i in SQUAD_SIZE:
		var world_cx := start_x + i * spacing
		var screen_cx := disp_w * (world_cx / world_w + 0.5)

		var btn := Button.new()
		btn.text = ""
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.offset_left   = screen_cx - btn_w * 0.5
		btn.offset_top    = 0.0
		btn.offset_right  = screen_cx + btn_w * 0.5
		btn.offset_bottom = 244.0
		btn.add_theme_stylebox_override("normal",  style_normal)
		btn.add_theme_stylebox_override("hover",   style_hover)
		btn.add_theme_stylebox_override("pressed", style_pressed)
		btn.pressed.connect(_on_slot_btn_pressed.bind(i))
		btn.name = "SlotBtn%d" % i  # T176: harness picks the squad by path
		mech_panel.add_child(btn)
		_slot_btns.append(btn)

		var lbl := Label.new()
		lbl.text = ""
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
		lbl.offset_left   = screen_cx - btn_w * 0.5
		lbl.offset_top    = 213.0
		lbl.offset_right  = screen_cx + btn_w * 0.5
		lbl.offset_bottom = 244.0
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mech_panel.add_child(lbl)
		_slot_labels.append(lbl)

	_refresh_slot_btn_labels()

func _refresh_lineup_mechs() -> void:
	for n in _squad_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_squad_nodes.clear()

	# Spacing: 3.0m between mechs, centered at x=0.
	var spacing := 3.0
	var start_x := -(SQUAD_SIZE - 1) * spacing * 0.5
	for i in SQUAD_SIZE:
		var md = _squad_mechs[i] if i < _squad_mechs.size() else null
		if md == null or md.scene == null:
			if _bay != null:
				_bay.set_bay_mech(i, "")  # an empty bay: gantry down, drones anywhere
			_squad_nodes.append(null)
			continue
		var m = md.scene.instantiate()
		m.scale = Vector3.ONE * md.body_scale
		MechVisuals.apply(m, md.display_name)
		m.position = Vector3(start_x + float(i) * spacing, 0.0, 0.0)
		# T220/T227: 3/4 view toward the camera (the design's repair bay); weapons visible
		m.rotation_degrees.y = LINEUP_YAW
		_lineup_viewport.add_child(m)
		m.set_physics_process(false)
		m.remove_from_group("mechs")  # T176: a display prop, not a combatant (sync log, AI scans)
		_arm_display(m, md, i)
		if _bay != null:  # T748: with its bounds (guns on), so the gantry and drones keep clear
			var b: AABB = _bay.mech_bounds(m, _bay)
			if b.end.y > LINEUP_MAX_H:  # Kanchenjunga's mountain, Eiger: shrunk to fit the camera (detail view: true size)
				m.scale *= LINEUP_MAX_H / b.end.y
				b = _bay.mech_bounds(m, _bay)
			_bay.set_bay_mech(i, String(md.display_name), b)
		_squad_nodes.append(m)

func _refresh_slot_btn_labels() -> void:
	for i in SQUAD_SIZE:
		if i >= _slot_labels.size():
			break
		var md = _squad_mechs[i] if i < _squad_mechs.size() else null
		var text: String = md.display_name.to_upper() if md != null else "EMPTY"
		_slot_labels[i].text = text

func _on_slot_btn_pressed(slot: int) -> void:
	SoundManager.play_sfx_2d("ui_click")
	_show_detail_screen(slot)

func _on_back_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	_show_squad_screen()

func _show_squad_screen() -> void:
	_detail_slot = -1
	_refresh_lineup_mechs()
	_refresh_slot_btn_labels()
	_lineup_container.visible = true
	for btn in _slot_btns:
		btn.visible = true
	_back_btn.visible = false
	$Content/MechPanel/RosterPanel.visible = false
	$Content/MechPanel/RosterDivider.visible = false
	mech_name_label.visible = false
	mech_stats_label.visible = false
	for lbl in _slot_labels:
		lbl.visible = true
	if _diorama_container != null:
		_diorama_container.visible = false
	var picker := mech_panel.get_node_or_null("WeaponPicker")
	if picker:
		picker.visible = false
	# Show bottom bar.
	$BottomDivider.visible = true
	$MatchmakingButton.visible = true
	$SettingsButton.visible = true
	$TitleButton.visible = true
	$PresetsButton.visible = true
	_back_btn.visible = false

func _show_detail_screen(slot: int) -> void:
	_detail_slot = slot
	# Sync mech_def to the selected slot's mech for weapon picker compatibility.
	var md = _squad_mechs[slot] if slot < _squad_mechs.size() else null
	if md != null:
		Game.loadout["mech_def"] = md
	_selected = _mechs.find(md)
	if _selected < 0:
		_selected = 0
	_init_weapon_overrides()
	_highlight_selected()
	_update_mech_panel()
	_refresh_diorama_mech()

	_lineup_container.visible = false
	for btn in _slot_btns:
		btn.visible = false
	for lbl in _slot_labels:
		lbl.visible = false
	# Hide bottom bar, show back button in its place.
	$BottomDivider.visible = false
	$MatchmakingButton.visible = false
	$SettingsButton.visible = false
	$TitleButton.visible = false
	$PresetsButton.visible = false
	_back_btn.visible = true
	$Content/MechPanel/RosterPanel.visible = true
	$Content/MechPanel/RosterDivider.visible = true
	mech_name_label.visible = true
	mech_stats_label.visible = true
	if _diorama_container != null:
		_diorama_container.visible = true

func _load_roster() -> void:
	_mechs.clear()
	for path in ROSTER:
		var md = load(path)
		if md != null:
			_mechs.append(md)
		else:
			push_error("[Hangar] Failed to load MechDef: " + path)

func _ensure_default_mech() -> void:
	var current = Game.loadout.get("mech_def")
	if current == null:
		_selected = 1 if _mechs.size() > 1 else 0
		if _mechs.size() > 0:
			Game.loadout.mech_def = _mechs[_selected]
	else:
		for i in _mechs.size():
			if _mechs[i] == current:
				_selected = i
				_init_weapon_overrides()
				return
		_selected = 0
		if _mechs.size() > 0:
			Game.loadout.mech_def = _mechs[0]
	_init_weapon_overrides()

func _hide_bot_picker() -> void:
	for name in ["RosterMidDivider", "BotHeader", "BotRosterScroll"]:
		var n = $Content/MechPanel/RosterPanel.get_node_or_null(name)
		if n:
			n.visible = false
	var scroll = $Content/MechPanel/RosterPanel.get_node_or_null("RosterScroll")
	if scroll:
		scroll.offset_bottom = 240.0

func _ensure_default_bot() -> void:
	var current = Game.loadout.get("bot_def")
	if current == null:
		_bot_selected = 0
		if _mechs.size() > 0:
			Game.loadout["bot_def"] = _mechs[0]
	else:
		for i in _mechs.size():
			if _mechs[i] == current:
				_bot_selected = i
				return
		_bot_selected = 0
		if _mechs.size() > 0:
			Game.loadout["bot_def"] = _mechs[0]

func _build_bot_roster_buttons() -> void:
	for child in bot_roster_list.get_children():
		child.queue_free()
	for i in _mechs.size():
		var md = _mechs[i]
		var btn := Button.new()
		btn.text = "%s\n%s" % [md.display_name.to_upper(), md.class_tag.to_upper()]
		btn.custom_minimum_size = Vector2(160, 44)
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(_on_bot_roster_selected.bind(i))
		bot_roster_list.add_child(btn)
	_highlight_bot_selected()

func _highlight_bot_selected() -> void:
	var buttons := bot_roster_list.get_children()
	for i in buttons.size():
		var btn: Button = buttons[i]
		if i == _bot_selected:
			btn.add_theme_color_override("font_color", Color(1.0, 0.5, 0.2))
		else:
			btn.remove_theme_color_override("font_color")

func _on_bot_roster_selected(idx: int) -> void:
	SoundManager.play_sfx_2d("ui_click")
	_bot_selected = idx
	Game.loadout["bot_def"] = _mechs[idx]
	Game.save_loadout()
	_highlight_bot_selected()

func _init_weapon_overrides() -> void:
	var md = Game.loadout.get("mech_def")
	if md == null:
		return
	var slots: Array = md.weapon_slots
	_weapon_indices.resize(slots.size())
	var saved: Array = Game.slot_weapons(_detail_slot) if _detail_slot >= 0 \
		else Game.loadout.get("mech_weapon_choices", {}).get(md.resource_path, [])  # T345: this slot's picks
	var overrides: Array = []
	for i in slots.size():
		var slot = slots[i]
		var s_size: int = int(slot.get("slot_size")) if "slot_size" in slot else 0
		var target_path: String = saved[i] if i < saved.size() else ""
		if target_path == "":
			target_path = slot.weapon_scene.resource_path if slot.weapon_scene != null else ""
		var found: int = -1
		for j in WEAPON_CATALOG.size():
			if WEAPON_CATALOG[j]["slot_size"] == s_size:
				if found < 0:
					found = j
				if WEAPON_CATALOG[j]["path"] == target_path:
					found = j
					break
		_weapon_indices[i] = found if found >= 0 else 0
		var scene: PackedScene = load(WEAPON_CATALOG[_weapon_indices[i]]["path"])
		overrides.append(scene)
	Game.loadout["weapon_overrides"] = overrides

func _build_roster_buttons() -> void:
	for child in roster_list.get_children():
		child.queue_free()
	for i in _mechs.size():
		var md = _mechs[i]
		var btn := Button.new()
		btn.text = "%s\n%s" % [md.display_name.to_upper(), md.class_tag.to_upper()]
		btn.custom_minimum_size = Vector2(160, 44)
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(_on_roster_selected.bind(i))
		btn.name = "Roster_" + md.resource_path.get_file().get_basename()  # T176: harness path
		roster_list.add_child(btn)
	_highlight_selected()

func _highlight_selected() -> void:
	var buttons := roster_list.get_children()
	for i in buttons.size():
		var btn: Button = buttons[i]
		if i == _selected:
			btn.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
		else:
			btn.remove_theme_color_override("font_color")

func _on_roster_selected(idx: int) -> void:
	SoundManager.play_sfx_2d("ui_click")
	_selected = idx
	Game.loadout.mech_def = _mechs[idx]
	# Update squad slot if in detail screen.
	if _detail_slot >= 0 and _detail_slot < SQUAD_SIZE:
		_squad_mechs[_detail_slot] = _mechs[idx]
		_squad_paths[_detail_slot] = _mechs[idx].resource_path
		Game.loadout["squad"] = _squad_paths
		Game.set_slot_weapons(_detail_slot, [])  # T345: a new mech here starts from its own last picks
		_refresh_slot_btn_labels()
	_init_weapon_overrides()
	Game.save_loadout()
	_highlight_selected()
	_update_mech_panel()
	_refresh_diorama_mech()

# T482 (HUMAN_FOUND 2026-11-18: "The weapon picker changing sizes while scrolling is annoying. Set the
# width to the maximum, and have there just be empty space for the short names."): every name cell is
# as wide as the longest name in the catalog, so the rows never resize.
func _weapon_name_w(lbl: Label) -> float:
	var f := lbl.get_theme_font("font")
	var fs := lbl.get_theme_font_size("font_size")
	var w := 0.0
	for e in WEAPON_CATALOG:
		w = maxf(w, f.get_string_size(String(e["long"]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	return ceilf(w) + 2.0

const NAME_FONT := 20      # T681: the mech page's name (Hangar.tscn MechName)
const NAME_FONT_MIN := 12

func _update_mech_panel() -> void:
	var md = Game.loadout.get("mech_def")
	if md == null:
		return
	mech_name_label.text = "MECH: %s" % md.display_name.to_upper()
	# T406: role, shield, ability and a line of lore, behind the T466 "i" just after the name
	var info: Button = mech_name_label.get_node_or_null("MechInfo")
	if info == null:
		info = _info_button(mech_name_label, "", "MechInfo")
	info.set_meta("info", md.description)
	var f := mech_name_label.get_theme_font("font")
	# T681 (user 2026-12-10: "make sure the long names fit ... kanchenjunga doesn't"): the name and its (i) stop short of
	# the preview (offset 420 in this panel) -- the font steps down from 20 until they do (names never shortened)
	var room := (_diorama_container.offset_left if _diorama_container != null else 420.0) - mech_name_label.offset_left - 34.0
	var fs := NAME_FONT
	while fs > NAME_FONT_MIN and f.get_string_size(mech_name_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		fs -= 1
	mech_name_label.add_theme_font_size_override("font_size", fs)
	info.position = Vector2(f.get_string_size(mech_name_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		mech_name_label.get_theme_font_size("font_size")).x + 8.0, 1.0)
	info.size = Vector2(22, 22)
	# T574 (user 2026-11-28: "hangar should show shield health and regen"): HP with the pilot's Shield
	# Capacity in (as Mech.apply_pilot_skills does), an energy shield's regen too
	var cap := 1.0 + Game.skill_effect_in(Game.profile.get("skills", {}), "shield_capacity")
	var shield_str: String
	if md.has_shields:
		shield_str = "%.0f HP (FRONT)" % (md.shield_max_hp * cap)
	elif md.has_energy_shield:
		shield_str = "%.0f HP, +%.0f/s after %.0f s" % [md.energy_shield_max_hp * cap, md.energy_shield_regen_rate,
			md.energy_shield_regen_delay]
	else:
		shield_str = "-"
	# T308: one stat per line under the weapon picker (one 16 px line ran into the preview)
	# T486 (HUMAN_FOUND 2026-11-18: "remove the \"shields: -\" line for mechs that don't have shields, and
	# instead give a short description ... abilities at least"): no shield -> its ability (and key) there
	var third := "SHIELDS: %s" % shield_str
	if not md.has_shields and not md.has_energy_shield:
		third = "ABILITY: -"
		for a in md.abilities:
			third = "ABILITY: %s%s" % [a.ability_name, " (SPACE)" if a.trigger == 0 else " (PASSIVE)"]
			break
	mech_stats_label.text = "SPEED: %.2f\nHEALTH: %.0f\n%s" % [md.walk_speed, md.max_health, third]
	_mech_stat_bars(md)
	_build_weapon_picker(md)

## T537: bars beside SPEED and HEALTH, against the slowest / fastest and weakest / toughest mech.
static var _mech_bounds := {}
func _mech_stat_bars(md) -> void:
	if _mech_bounds.is_empty():
		for f in DirAccess.get_files_at("res://resources/mechs"):
			if f.ends_with(".tres") and not f.begins_with("Debug"):
				var m: Resource = load("res://resources/mechs/" + f)
				for k in ["walk_speed", "max_health"]:
					var v := float(m.get(k))
					_mech_bounds[k] = [minf(_mech_bounds.get(k, [v, v])[0], v), maxf(_mech_bounds.get(k, [v, v])[1], v)]
	for c in mech_stats_label.get_children():
		if c is StatBar:
			c.queue_free()
	var line_h := 17.0
	for i in 2:
		var k: String = ["walk_speed", "max_health"][i]
		var v := float(md.get(k))
		var bar := StatBar.make(v, v, _mech_bounds[k][0], _mech_bounds[k][1])
		mech_stats_label.add_child(bar)
		bar.position = Vector2(118.0, roundf(line_h * i + (line_h - StatBar.H) * 0.5))

func _build_weapon_picker(md) -> void:
	var existing := mech_panel.get_node_or_null("WeaponPicker")
	if existing:
		# T173: detach first. queue_free alone kept the name taken until frame end, so the
		# rebuilt picker got an auto-name and _show_squad_screen never found it to hide.
		mech_panel.remove_child(existing)
		existing.queue_free()

	var slots: Array = md.weapon_slots
	var row_h := 24.0
	var picker_top := 44.0

	_weapon_name_labels.clear()

	var picker := VBoxContainer.new()
	picker.name = "WeaponPicker"
	picker.offset_left = 200.0
	picker.offset_top = picker_top
	picker.offset_right = 415.0
	picker.offset_bottom = picker_top + slots.size() * row_h
	picker.add_theme_constant_override("separation", 2)
	mech_panel.add_child(picker)

	for i in slots.size():
		var slot = slots[i]
		var s_size: int = int(slot.get("slot_size")) if "slot_size" in slot else 0
		var size_str: String = "HEAVY" if s_size == 1 else "LIGHT"

		var row := HBoxContainer.new()
		row.name = "Slot%d" % i  # T176: Slot<i>/Prev, Slot<i>/Weapon, Slot<i>/Next
		row.custom_minimum_size = Vector2(0, row_h - 2.0)
		row.add_theme_constant_override("separation", 4)
		picker.add_child(row)

		var slot_lbl := Label.new()
		slot_lbl.text = "%d%s" % [i + 1, "L" if s_size == 0 else "H"]
		slot_lbl.add_theme_font_size_override("font_size", 13)
		slot_lbl.custom_minimum_size = Vector2(24, 0)
		slot_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(slot_lbl)

		var prev_btn := Button.new()
		prev_btn.name = "Prev"
		prev_btn.text = "<"
		prev_btn.custom_minimum_size = Vector2(22, 0)
		prev_btn.add_theme_font_size_override("font_size", 13)
		prev_btn.pressed.connect(_on_weapon_cycle.bind(i, -1))
		row.add_child(prev_btn)

		var cat_idx: int = _weapon_indices[i] if i < _weapon_indices.size() else 0
		var wep_name: String = WEAPON_CATALOG[cat_idx]["long"] if cat_idx >= 0 else "NONE"

		var wep_lbl := Label.new()
		wep_lbl.name = "Weapon"
		wep_lbl.text = wep_name
		wep_lbl.add_theme_font_size_override("font_size", 13)
		wep_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wep_lbl.custom_minimum_size.x = _weapon_name_w(wep_lbl)  # T482
		wep_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wep_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(wep_lbl)
		_weapon_name_labels.append(wep_lbl)

		var next_btn := Button.new()
		next_btn.name = "Next"
		next_btn.text = ">"
		next_btn.custom_minimum_size = Vector2(22, 0)
		next_btn.add_theme_font_size_override("font_size", 13)
		next_btn.pressed.connect(_on_weapon_cycle.bind(i, 1))
		row.add_child(next_btn)
		_info_button(row, weapon_tip(cat_idx)).set_meta("weapon_idx", cat_idx)  # T283 numbers + T406 description, T466 "i"

	# T308: from the picker's real height (rows are 26 px, not row_h: 3-slot mechs overlapped)
	var stats_top: float = picker_top + maxf(slots.size() * row_h, picker.get_combined_minimum_size().y) + 8.0
	mech_stats_label.offset_top = stats_top
	mech_stats_label.offset_bottom = stats_top + 3.0 * 17.0 + 4.0
	mech_stats_label.offset_right = 415.0
	mech_stats_label.add_theme_font_size_override("font_size", 13)  # T308: the picker's size

# T283 (user 2026-11-05: range "in a drop-down mouseover menu", not in the name): a weapon's
# numbers, behind its picker row's "i" (T466; was a hover tooltip). Read once per weapon scene.
static var _tips := {}

# T406 (HUMAN_FOUND: "Improve mech descriptions ... add some lore ... Do a similar thing for the
# weapons."): what each weapon family does and a line of where it comes from, on its hangar tooltip.
const WEAPON_DESC := {
	"RIFLE": "Steady, accurate all-rounder. The gun every cadet learns on, and the one veterans never quite give up.",
	"SNIPER": "Slow, hard-hitting single shots at long range. Best from cover, by a pilot who can wait.",
	"MG": "Spins up while you hold the trigger -- the barrel glows red-hot at full speed. Factory-district gangs hose whole streets with it.",
	"SHOTGUN": "A spray of pellets: brutal up close, wasted at range. Arena brawlers' first choice.",
	"MISSILE": "A short-range salvo of small missiles with splash damage. Cheap, loud and everywhere.",
	"ROCKET": "Needs a lock (hold the box on a target), then fires a homing rocket that hits hard. Lock early, fire once.",
	"LASER": "A continuous beam: keep it on the target, nothing to lead -- a jinking target makes you re-track. Survey crews cut glacier ice with these before anyone pointed one at a mech.",
	"ARC": "Needs a lock, then throws lightning at the target -- no travel time, no miss once locked, and more damage the closer it is. Bred from a mining cutter.",
	"MORTAR": "Lobs a shell high over anything in the way onto where you aim -- a ring shows where it will land. Quick light shells you walk onto the target, a slow reload, and each one hits everything near the landing. Pass garrisons keep one ranged on every approach.",  # T458
	"INFERNO": "A cone of fire for close work: everything in front of it burns, and keeps burning for 2 s after. The tank refills while you're not firing. Foundry crews never put theirs down.",  # T457
	"RIME": "A freezing mist that finds the enemy nearest your aim: little damage, but frost builds in its joints the longer the spray holds, until it stands frozen solid, and thaws over 5 s after. DASH and AVALANCHE break out of the ice, and CHARGE is only half slowed. A fast light can't jink out of it; a raised shield keeps the frost off. The tank refills while you're not firing.",  # T664, T682
	"SWARM": "Needs a lock. A salvo of homing rockets; a rocket that misses loops back for another pass, and a hit sometimes splits into two that chase someone else nearby.",
	"ORBITAL": "Fire, then click a spot on the map -- anywhere. 10 s later a strike from orbit hits everything in the ring. Whoever walks out in time is safe.",  # T541 / T547: no lock
	"PATIENCE": "Charges by itself -- 12 s for the full hit, 300 m reach -- and a shot spends whatever has built up. Named for what it takes.",
}

## T537: a weapon's bar stats {range, dmg (Vector2 low..high per shot), rate (shots/s), mag}, cached.
static var _wstats := {}
static func weapon_stats(cat_idx: int) -> Dictionary:
	weapon_tip(cat_idx)
	return _wstats[WEAPON_CATALOG[cat_idx]["path"]]

## T537: per stat, [min, max] over the catalog weapons of `slot_size` (user: "compare each weapon only to
## its own slot size"). Damage spans every weapon's low..high.
static func weapon_bounds(slot_size: int) -> Dictionary:
	var b := {}
	for i in WEAPON_CATALOG.size():
		if int(WEAPON_CATALOG[i]["slot_size"]) != slot_size:
			continue
		var s := weapon_stats(i)
		for k in ["range", "rate", "mag"]:
			var v := float(s[k])
			if is_inf(v):
				continue  # T544: the orbital's map-wide range
			b[k] = [minf(b.get(k, [v, v])[0], v), maxf(b.get(k, [v, v])[1], v)]
		var d: Vector2 = s["dmg"]
		b["dmg"] = [minf(b.get("dmg", [d.x, d.y])[0], d.x), maxf(b.get("dmg", [d.x, d.y])[1], d.y)]
	return b

static func weapon_tip(cat_idx: int) -> String:
	if cat_idx < 0:
		return ""
	var path: String = WEAPON_CATALOG[cat_idx]["path"]
	if not _tips.has(path):
		var w: Node = (load(path) as PackedScene).instantiate()
		var rate_v: float = 1.0 / maxf(float(w.get("max_charge_time")), 0.01) if "max_charge_time" in w \
				else float(w.get("max_fire_rate")) if "max_fire_rate" in w else float(w.get("fire_rate"))
		_wstats[path] = {"range": INF if w is OrbitalStrike else float(w.get("range")), "dmg": w.call("damage_range"), "rate": rate_v,
			"mag": maxf(0.0, float(w.get("max_ammo"))), "lock": bool(w.get("requires_lock"))}
		var lines: Array = ["RANGE  anywhere on the map" if w is OrbitalStrike  # T544 (its bar reads full)
			else "RANGE  %d m" % roundi(float(w.get("range")))]
		lines.append("DAMAGE  %s" % w.call("damage_text"))  # T538: each weapon says how it hits
		if "max_charge_time" in w:
			lines.append("CHARGE  %.0f s" % float(w.get("max_charge_time")))
		else:
			if "base_fire_rate" in w:  # T538: the MG spins up
				lines.append("FIRE RATE  %.0f -> %.0f /s  (spins up)" % [float(w.get("base_fire_rate")), float(w.get("max_fire_rate"))])
			else:
				lines.append("FIRE RATE  %.1f /s" % float(w.get("fire_rate")))
		var mag: int = int(w.get("max_ammo"))
		lines.append("MAGAZINE  %s" % ("-" if mag < 0 else str(mag)))
		var desc: String = WEAPON_DESC.get(String(WEAPON_CATALOG[cat_idx]["name"]).get_slice(" ", 0), "")
		if desc != "":
			lines.append("")
			lines.append(desc)
		_tips[path] = "\n".join(lines)
		w.free()
	return _tips[path]

func _on_weapon_cycle(slot_idx: int, direction: int) -> void:
	SoundManager.play_sfx_2d("ui_click")
	var md = Game.loadout.get("mech_def")
	if md == null or slot_idx >= md.weapon_slots.size():
		return
	var slot = md.weapon_slots[slot_idx]
	var s_size: int = int(slot.get("slot_size")) if "slot_size" in slot else 0

	var compatible: Array = []
	for i in WEAPON_CATALOG.size():
		if WEAPON_CATALOG[i]["slot_size"] == s_size:
			compatible.append(i)
	if compatible.is_empty():
		return

	var cur: int = _weapon_indices[slot_idx] if slot_idx < _weapon_indices.size() else compatible[0]
	var pos: int = compatible.find(cur)
	if pos < 0:
		pos = 0
	pos = (pos + direction + compatible.size()) % compatible.size()
	_weapon_indices[slot_idx] = compatible[pos]

	var overrides: Array = Game.loadout.get("weapon_overrides", [])
	while overrides.size() <= slot_idx:
		overrides.append(null)
	overrides[slot_idx] = load(WEAPON_CATALOG[_weapon_indices[slot_idx]]["path"])
	Game.loadout["weapon_overrides"] = overrides

	if md != null:
		var choices: Dictionary = Game.loadout.get("mech_weapon_choices", {})
		var paths: Array = []
		for o in overrides:
			paths.append(o.resource_path if o != null else "")
		if _detail_slot >= 0:
			# T345: other slots of this mech that never had their own picks follow the mech's last
			# picks -- pin them to what they carry now, then change this slot only
			var sw: Array = Game.loadout.get("squad_weapons", [])
			for j in _squad_paths.size():
				if j != _detail_slot and _squad_paths[j] == md.resource_path \
						and (j >= sw.size() or (sw[j] as Array).is_empty()):
					var now: Array = Game.slot_weapons(j)
					if now.is_empty():
						now = md.weapon_slots.map(func(sl) -> String: return sl.weapon_scene.resource_path if sl.weapon_scene != null else "")
					Game.set_slot_weapons(j, now)
			Game.set_slot_weapons(_detail_slot, paths)
		choices[md.resource_path] = paths  # the mech's last picks: a new slot of it starts here
		Game.loadout["mech_weapon_choices"] = choices
		Game.save_loadout()

	if slot_idx < _weapon_name_labels.size() and is_instance_valid(_weapon_name_labels[slot_idx]):
		_weapon_name_labels[slot_idx].text = WEAPON_CATALOG[_weapon_indices[slot_idx]]["long"]
		_weapon_name_labels[slot_idx].get_parent().get_node("Info").set_meta("info", weapon_tip(_weapon_indices[slot_idx]))
		_weapon_name_labels[slot_idx].get_parent().get_node("Info").set_meta("weapon_idx", _weapon_indices[slot_idx])
	_refresh_diorama_mech()  # T188: the shown mech carries the new pick
	_refresh_lineup_mechs()

func _setup_diorama() -> void:
	_diorama_container = SubViewportContainer.new()
	_diorama_container.offset_left   = 420.0
	_diorama_container.offset_top    = 8.0
	_diorama_container.stretch = false  # T529: was stretch = true -- rendered at 214x236 UI units, smoothed up
	mech_panel.add_child(_diorama_container)

	_diorama_viewport = SubViewport.new()
	MechVisuals.fit_pixels(_diorama_container, _diorama_viewport, DIORAMA_UI)
	get_tree().root.size_changed.connect(_refit_previews)
	_diorama_viewport.own_world_3d      = true
	_diorama_viewport.transparent_bg    = false
	_diorama_viewport.handle_input_locally = false
	_diorama_container.add_child(_diorama_viewport)

	var sv_env := Environment.new()
	sv_env.background_mode    = Environment.BG_COLOR
	sv_env.background_color   = Color(0.05, 0.05, 0.07)
	sv_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sv_env.ambient_light_color  = Color(0.5, 0.5, 0.6)
	sv_env.ambient_light_energy = 0.4
	var sv_env_node := WorldEnvironment.new()
	sv_env_node.environment = sv_env
	_diorama_viewport.add_child(sv_env_node)

	var platform_body := StaticBody3D.new()
	var platform_mi   := MeshInstance3D.new()
	var platform_mesh := CylinderMesh.new()
	platform_mesh.top_radius    = 2.8
	platform_mesh.bottom_radius = 2.8
	platform_mesh.height        = 0.1
	platform_mi.mesh = platform_mesh
	var platform_mat := StandardMaterial3D.new()
	platform_mat.albedo_color = Color(0.2, 0.2, 0.25)
	platform_mat.roughness    = 0.6
	platform_mi.set_surface_override_material(0, platform_mat)
	platform_body.add_child(platform_mi)
	platform_body.position = Vector3(0.0, -0.05, 0.0)
	_diorama_viewport.add_child(platform_body)

	_diorama_spin = Node3D.new()
	_diorama_spin.rotation.y = deg_to_rad(LINEUP_YAW)  # T409: holds still at the lineup's 3/4 view
	_diorama_viewport.add_child(_diorama_spin)
	# T409 (HUMAN_FOUND: "Change mech preview in hangar to a drag-and-spin if that's easy. Arrow buttons
	# to rotate it 45 degrees would also be fine ... Stationary 3/4 default view."): both
	_diorama_container.gui_input.connect(_on_preview_input)
	for d in [[-1, "PreviewLeft", "<", 420.0], [1, "PreviewRight", ">", 604.0]]:
		var b := Button.new()
		b.name = d[1]
		b.text = d[2]
		b.position = Vector2(d[3], 248.0)
		b.size = Vector2(30.0, 22.0)
		b.add_theme_font_size_override("font_size", 14)
		b.pressed.connect(_turn_preview.bind(int(d[0])))
		mech_panel.add_child(b)
		# T432 (user 2026-11-16: "The new buttons to rotate a mech in the mech picker show in hangar
		# view"): they live on mech_panel, which the squad view keeps -- follow the preview instead
		b.visible = _diorama_container.visible
		_diorama_container.visibility_changed.connect(func() -> void: b.visible = _diorama_container.visible)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size       = 4.2   # vertical world-units visible; sized for Vesuvius to fill frame
	cam.position   = Vector3(0.0, 2.8, 10.0)
	cam.look_at_from_position(cam.position, Vector3(0.0, 1.5, 0.0))
	_diorama_viewport.add_child(cam)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	light.light_energy     = 1.2
	_diorama_viewport.add_child(light)

	_refresh_diorama_mech()

var _preview_tween: Tween = null

func _turn_preview(dir: int) -> void:
	SoundManager.play_sfx_2d("ui_click")
	var from := _diorama_spin.rotation.y
	if _preview_tween != null and _preview_tween.is_valid():
		from = float(_preview_tween.get_meta("to", from))  # a quick double press adds up
		_preview_tween.kill()
	var to := from + dir * PI / 4.0
	_preview_tween = create_tween()
	_preview_tween.set_meta("to", to)
	_preview_tween.tween_property(_diorama_spin, "rotation:y", to, 0.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _refit_previews() -> void:  # T529: a resized window keeps the previews at its real pixels
	if is_instance_valid(_lineup_viewport):
		MechVisuals.fit_pixels(_lineup_container, _lineup_viewport, LINEUP_UI)
	if is_instance_valid(_diorama_viewport):
		MechVisuals.fit_pixels(_diorama_container, _diorama_viewport, DIORAMA_UI)

func _on_preview_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and (ev as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		if _preview_tween != null and _preview_tween.is_valid():
			_preview_tween.kill()
		# T529: relative is in the (scaled-down) container's own pixels: back to UI units
		_diorama_spin.rotation.y += (ev as InputEventMouseMotion).relative.x * 0.01 * _diorama_container.scale.x

func _refresh_diorama_mech() -> void:
	if not is_instance_valid(_diorama_spin):
		return
	if is_instance_valid(_diorama_mech_node):
		_diorama_mech_node.queue_free()
		_diorama_mech_node = null
	var md = Game.loadout.get("mech_def")
	if md == null or md.scene == null:
		return
	var m = md.scene.instantiate()
	m.scale = Vector3.ONE * md.body_scale
	MechVisuals.apply(m, md.display_name)
	_diorama_spin.add_child(m)
	m.set_physics_process(false)
	m.remove_from_group("mechs")  # T176: a display prop, not a combatant
	_arm_display(m, md, _detail_slot)
	_diorama_mech_node = m

# T188: display mechs carry the weapons this mech will fight with (its saved choices,
# as Lobby._build_squad_data sends them; default slots otherwise). Props: the weapon
# nodes don't process (no reload / fire logic in the hangar).
func _arm_display(m: Node, md: Resource, slot := -1) -> void:
	MechVisuals.arm_display(m, md, Game.slot_weapons(slot) if slot >= 0 \
		else Game.loadout.get("mech_weapon_choices", {}).get(md.resource_path, []))  # T345: per slot

func _show_tab(idx: int) -> void:
	mech_panel.visible = idx == 0
	pilot_panel.visible = idx == 1
	$PresetsButton.visible = idx == 0  # T177: squad screen only (re-shown by _show_squad_screen)
	if idx == 0:
		_show_squad_screen()

func _on_mech_tab_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	_show_tab(0)

func _on_pilot_tab_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	_show_tab(1)

# T176: FIND MATCH comes after the squad is set up; then pick the kind of game.
func _on_matchmaking_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	_on_matchmaking_reset()
	$FindMatchPanel.visible = true

# T466 (user: "I didn't know mechs had tooltips. Make an info icon that's clickable instead of a
# mouseover tooltip." / "For both mechs and weapons."): an "i" button after the mech name and on
# every weapon row opens its text on the old tooltip's dark box under the mech name; the same "i"
# again, or a click anywhere else, closes it (a click on the box itself goes no further).
var _info_box: PanelContainer
var _info_from: Button

func _info_button(parent: Control, text: String, bname := "Info") -> Button:
	var b := Button.new()
	b.name = bname
	b.text = "i"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(18, 0)
	b.add_theme_font_size_override("font_size", 13)
	b.set_meta("info", text)
	b.pressed.connect(_on_info_pressed.bind(b))
	parent.add_child(b)
	return b

func _on_info_pressed(b: Button) -> void:
	SoundManager.play_sfx_2d("ui_click")
	var host: Control = pilot_panel if b.has_meta("skill") else mech_name_label  # T550: skills, on the pilot tab
	if _info_box == null:
		_info_box = PanelContainer.new()
		_info_box.name = "InfoBox"
		_info_box.z_index = 10  # over the picker and stats drawn after the name
		_info_box.add_theme_stylebox_override("panel", theme.get_stylebox("panel", "TooltipPanel"))
		_info_box.add_child(VBoxContainer.new())  # T537: stat rows (+ bars), then the text
		host.add_child(_info_box)  # hides with its screen
	elif _info_box.get_parent() != host:
		_info_box.reparent(host, false)
		_info_box.visible = false
	if _info_box.visible and _info_from == b:
		_info_box.visible = false
		return
	_info_from = b
	var body := _info_box.get_child(0) as VBoxContainer
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	var text := String(b.get_meta("info"))
	if b.has_meta("weapon_idx"):
		var parts := text.split("\n\n", true, 1)
		_weapon_stat_rows(body, int(b.get_meta("weapon_idx")), parts[0])
		text = parts[1] if parts.size() > 1 else ""
	if text != "":
		var l := Label.new()
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 418
		l.add_theme_font_size_override("font_size", 12)
		l.text = text
		body.add_child(l)
	# T582: TRY IT -- a short drill of this weapon / this mech on the tutorial director
	var drill := {}
	if b.has_meta("weapon_idx"):
		drill = _Tutorial.drill_weapon(WEAPON_CATALOG[int(b.get_meta("weapon_idx"))])
	elif b.name == "MechInfo" and Game.loadout.get("mech_def") != null:
		drill = _Tutorial.drill_mech(Game.loadout["mech_def"].resource_path)
	if not drill.is_empty():
		var t := Button.new()
		t.name = "TryIt"
		t.text = "TRY IT"
		t.focus_mode = Control.FOCUS_NONE
		t.size_flags_horizontal = Control.SIZE_SHRINK_END
		t.pressed.connect(func() -> void:
			Game.save_loadout()
			_Tutorial.start_drill(drill))
		body.add_child(t)
	_info_box.size = Vector2.ZERO  # shrink to the new text
	_info_box.global_position = Vector2(mech_name_label.global_position.x, b.get_global_rect().end.y + 4.0)
	_info_box.visible = true
	_place_skill_box()

## T550: a skill's box stays on screen -- under its node, or above it near the bottom. Again on every
## resize: the wrapped text's height settles a layout pass or two after it opens. T723 (user: "Rime's
## description runs over the edge of the screen."): every info box, not just skills' -- a weapon's opened
## under its row and ran off the bottom from the lower slots (it keeps its own x, the mech name's).
func _place_skill_box() -> void:
	if _info_box == null or not is_instance_valid(_info_from) or not _info_box.visible:
		return
	if not _info_box.resized.is_connected(_place_skill_box):
		_info_box.resized.connect(_place_skill_box)
	var vp := get_viewport_rect().size
	var r := (_info_from.get_parent() as Control).get_global_rect()
	var sz := _info_box.size
	var y := r.end.y + 2.0 if r.end.y + 2.0 + sz.y <= vp.y - 4.0 else maxf(4.0, r.position.y - sz.y - 2.0)
	var x := r.position.x if _info_from.has_meta("skill") else _info_box.global_position.x
	_info_box.global_position = Vector2(clampf(x, 4.0, vp.x - sz.x - 4.0), clampf(y, 4.0, vp.y - sz.y - 4.0))

## T537: the text the info box shows, as one string (the stat rows, a blank line, the description) --
## what weapon_tip / a mech's description reads (probes hangar_weapon_info, mech_descriptions).
func info_box_text() -> String:
	if _info_box == null:
		return ""
	var rows: Array = []
	var desc := ""
	for c in _info_box.get_child(0).get_children():
		if c is HBoxContainer:
			for l in c.get_children():
				if l is Label:
					rows.append((l as Label).text)
		elif c is Label:
			desc = (c as Label).text
	var out := "\n".join(rows)
	return desc if out == "" else (out + ("\n\n" + desc if desc != "" else ""))

## T537: the weapon's stat lines, each with its bar against the weapons of its own slot size, and an "i"
## that opens the full table of every weapon.
func _weapon_stat_rows(body: VBoxContainer, idx: int, stat_text: String) -> void:
	var s := weapon_stats(idx)
	var bounds := weapon_bounds(int(WEAPON_CATALOG[idx]["slot_size"]))
	var key_of := {"RANGE": "range", "DAMAGE": "dmg", "FIRE RATE": "rate", "CHARGE": "rate", "MAGAZINE": "mag"}
	for line in stat_text.split("\n"):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var key := ""
		for k in key_of:
			if line.begins_with(k + "  "):
				key = key_of[k]
		if key != "" and bounds.has(key):
			var v = s[key]
			var lo: float = (v as Vector2).x if v is Vector2 else float(v)
			var hi: float = (v as Vector2).y if v is Vector2 else float(v)
			row.add_child(StatBar.make(lo, hi, bounds[key][0], bounds[key][1]))
		else:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(StatBar.W, 0)
			row.add_child(gap)
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 12)
		l.text = line
		row.add_child(l)
		body.add_child(row)
	var all := Button.new()
	all.text = "i  ALL WEAPONS"
	all.focus_mode = Control.FOCUS_NONE
	all.add_theme_font_size_override("font_size", 12)
	all.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	all.pressed.connect(_open_weapon_table)
	body.add_child(all)

# ---- T537 (user 2026-11-20: "Have another \"i\" icon (in the more info menu) that brings up a full table of
# all weapons."): every catalog weapon, light then heavy, the tip's stats as columns. Esc / a click closes it.
var _weapon_table: PanelContainer

func _open_weapon_table() -> void:
	SoundManager.play_sfx_2d("ui_click")
	if _info_box != null:
		_info_box.visible = false
	if _weapon_table != null:
		_weapon_table.queue_free()
	_weapon_table = PanelContainer.new()
	_weapon_table.name = "WeaponTable"
	_weapon_table.z_index = 20
	_weapon_table.add_theme_stylebox_override("panel", theme.get_stylebox("panel", "TooltipPanel"))
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 1)
	# T686 (user 2026-12-10: "the \"all weapons\" list isn't scrollable."): taller than the 640 x 360 screen -- it
	# scrolls (wheel / bar), sized to fit
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_weapon_table.add_child(scroll)
	scroll.add_child(grid)
	var cell := func(t: String, dim := false) -> void:
		var l := Label.new()
		l.text = t
		l.add_theme_font_size_override("font_size", 10)
		if dim:
			l.modulate = Color(0.7, 0.75, 0.8)
		grid.add_child(l)
	for slot in [0, 1]:
		for h in ["LIGHT" if slot == 0 else "HEAVY", "RANGE", "DAMAGE", "RATE /S", "MAG", "LOCK"]:
			cell.call(h, true)
		for i in WEAPON_CATALOG.size():
			if int(WEAPON_CATALOG[i]["slot_size"]) != slot:
				continue
			var s := weapon_stats(i)
			var d: Vector2 = s["dmg"]
			cell.call(String(WEAPON_CATALOG[i]["name"]))
			cell.call("map" if is_inf(float(s["range"])) else "%d m" % roundi(float(s["range"])))
			cell.call(WeaponBase.num(d.x) if is_equal_approx(d.x, d.y) else "%s - %s" % [WeaponBase.num(d.x), WeaponBase.num(d.y)])
			cell.call(WeaponBase.num(float(s["rate"])) if float(s["rate"]) >= 1.0 else "%.2f" % float(s["rate"]))
			cell.call(str(int(s["mag"])))
			cell.call("yes" if s["lock"] else "")
	add_child(_weapon_table)
	var gs := grid.get_combined_minimum_size()
	scroll.custom_minimum_size = Vector2(gs.x + 14.0, minf(gs.y, get_viewport_rect().size.y - 24.0))
	_weapon_table.reset_size()
	_weapon_table.position = ((get_viewport_rect().size - _weapon_table.size) * 0.5).round()

func _input(e: InputEvent) -> void:
	if _weapon_table != null and is_instance_valid(_weapon_table) and _weapon_table.visible:
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and (mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
				MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT] \
				or (_weapon_table.get_node("Scroll") as ScrollContainer).get_v_scroll_bar().get_global_rect().has_point(mb.position)):
			return  # T686: the wheel and the scrollbar scroll it (any press closed it)
		if (mb != null and mb.pressed) or e.is_action_pressed("ui_cancel"):
			_weapon_table.queue_free()
			_weapon_table = null
			get_viewport().set_input_as_handled()
		return
	if _info_box == null or not _info_box.is_visible_in_tree():
		return
	if not (e is InputEventMouseButton and e.pressed):
		return
	var m: Vector2 = (e as InputEventMouseButton).position  # T618: the click's own spot (the probe's pushed clicks too)
	if _info_from != null and _info_from.get_global_rect().has_point(m):
		return  # its "i" toggles it
	if _info_box.get_global_rect().has_point(m):
		for b in _info_box.find_children("*", "BaseButton", true, false):
			if (b as Control).is_visible_in_tree() and (b as Control).get_global_rect().has_point(m):
				# T618 (user 2026-12-03): its own buttons (TRY IT, ALL WEAPONS) take the click -- this ate them.
				# T684 (user 2026-12-10: "the try it button works for weapons now, but not for mechs"): pressed here --
				# GUI picks by tree order, not z_index, and the mech box (under the name label) lies over the 3D
				# preview added after it, which took the click
				get_viewport().set_input_as_handled()
				(b as BaseButton).pressed.emit()
				return
		get_viewport().set_input_as_handled()
	_info_box.visible = false

# T336 (user on the T283 weapon tooltip: "Make the box background opaque so it's easier to
# read"): the hangar's tooltips sit on a solid dark box (the engine default is see-through).
func _opaque_tooltips() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.07, 0.08, 0.09, 1.0)
	box.border_color = Color(0.45, 0.5, 0.55, 1.0)
	box.set_border_width_all(1)
	box.set_content_margin_all(6)
	var t := Theme.new()
	t.set_stylebox("panel", "TooltipPanel", box)
	theme = t

# T228: SINGLE PLAYER -> pick the map (was buried in Settings) -> the match starts.
# T658: the ELITE GAUNTLET -- each named Elite on its own ground (_BotNames.GAUNTLET); a pilot selects,
# PLAY starts (as the map picker, T277); beaten ones read green.
var _gauntlet_pick := ""

# T662: QUICK MATCH -- a random map + mode, the SP picker's bot counts, straight in.
func _on_find_quick_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	Game.start_sp_match("", Game.quick_pick(rng))

func _on_find_gauntlet_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	$FindMatchPanel/Choices.visible = false
	var box: VBoxContainer = get_node_or_null("FindMatchPanel/GauntletChoices")
	if box == null:
		box = VBoxContainer.new()
		box.name = "GauntletChoices"
		box.position = Vector2(160, 60)
		box.custom_minimum_size.x = 320
		box.add_theme_constant_override("separation", 6)
		$FindMatchPanel.add_child(box)
		var head := Label.new()
		head.name = "Head"
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_theme_font_size_override("font_size", 20)
		box.add_child(head)
		var grid := GridContainer.new()
		grid.columns = 2
		box.add_child(grid)
		for pilot in _BotNames.GAUNTLET:
			var btn := Button.new()
			btn.name = "G_" + pilot
			btn.text = pilot.to_upper()
			btn.custom_minimum_size.y = 26
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.add_theme_font_size_override("font_size", 14)
			btn.pressed.connect(func() -> void:
				SoundManager.play_sfx_2d("ui_click")
				_gauntlet_pick = pilot
				_refresh_gauntlet(box))
			grid.add_child(btn)
		var info := Label.new()
		info.name = "Info"
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.custom_minimum_size = Vector2(320, 36)
		info.add_theme_font_size_override("font_size", 12)
		box.add_child(info)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		box.add_child(row)
		var back := Button.new()
		back.text = "BACK"
		back.custom_minimum_size.x = 70
		back.add_theme_font_size_override("font_size", 14)
		back.pressed.connect(func() -> void:
			box.visible = false
			$FindMatchPanel/Choices.visible = true)
		row.add_child(back)
		var play := Button.new()
		play.name = "GauntletPlay"
		play.text = "PLAY"
		play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play.add_theme_font_size_override("font_size", 14)
		play.pressed.connect(func() -> void:
			SoundManager.play_sfx_2d("ui_click")
			Game.start_sp_match(_gauntlet_pick))
		row.add_child(play)
	if _gauntlet_pick == "":  # the first one not yet beaten
		for pilot in _BotNames.GAUNTLET:
			if not (Game.profile.get("gauntlet", []) as Array).has(pilot):
				_gauntlet_pick = pilot
				break
		if _gauntlet_pick == "":
			_gauntlet_pick = _BotNames.GAUNTLET.keys()[0]
	_refresh_gauntlet(box)
	box.visible = true

func _refresh_gauntlet(box: Node) -> void:
	var beaten: Array = Game.profile.get("gauntlet", [])
	(box.get_node("Head") as Label).text = "ELITE GAUNTLET  %d / %d" % [
		_BotNames.GAUNTLET.keys().filter(func(p): return beaten.has(p)).size(), _BotNames.GAUNTLET.size()]
	for pilot in _BotNames.GAUNTLET:
		var btn: Button = box.find_child("G_" + pilot, true, false)
		btn.remove_theme_color_override("font_color")
		if pilot == _gauntlet_pick:
			btn.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
		elif beaten.has(pilot):
			btn.add_theme_color_override("font_color", Color(0.45, 0.85, 0.5))
	var g: Array = _BotNames.GAUNTLET[_gauntlet_pick]
	var mode_name := ""
	for m in _Lobby.MODES:
		if m[0] == g[1]:
			mode_name = m[1]
	(box.get_node("Info") as Label).text = "%s -- %s, %s: %s%s" % [_gauntlet_pick.to_upper(),
		String(load("res://resources/maps/%s.tres" % g[0]).map_name).to_upper(), String(mode_name).to_upper(), g[2],
		"  (BEATEN)" if beaten.has(_gauntlet_pick) else ""]

func _on_find_sp_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	$FindMatchPanel/Choices.visible = false
	var box: VBoxContainer = get_node_or_null("FindMatchPanel/MapChoices")
	if box == null:
		box = VBoxContainer.new()
		box.name = "MapChoices"
		box.position = Vector2(110, 80)  # T665: 3 columns, 420 wide, centered on the 640 px screen
		box.custom_minimum_size.x = 420
		box.add_theme_constant_override("separation", 6)
		$FindMatchPanel.add_child(box)
		var head := Label.new()
		head.text = "CHOOSE MAP"
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		head.add_theme_font_size_override("font_size", 20)
		box.add_child(head)
		var grid := GridContainer.new()  # T665: three columns -- 11 maps in two ran off the 360 px screen
		grid.columns = 3
		box.add_child(grid)
		for i in MAPS.size():
			var btn := Button.new()
			btn.name = "Map%d" % i
			btn.text = String(load(MAPS[i]).map_name).to_upper()
			btn.custom_minimum_size.y = 26
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.add_theme_font_size_override("font_size", 14)
			btn.pressed.connect(_on_sp_map_pressed.bind(i))
			grid.add_child(btn)
		# T251: bot fill is optional -- how many bots join each side (0 = none)
		var bots := HBoxContainer.new()
		bots.name = "BotRow"
		bots.add_theme_constant_override("separation", 6)
		for spec in [["AllyBots", "ALLY BOTS"], ["EnemyBots", "ENEMY BOTS"]]:
			var l := Label.new()
			l.text = spec[1]
			l.add_theme_font_size_override("font_size", 12)
			bots.add_child(l)
			var sb := SpinBox.new()
			sb.name = spec[0]
			sb.min_value = 0
			sb.max_value = 5
			sb.add_theme_font_size_override("font_size", 12)
			bots.add_child(sb)
		box.add_child(bots)
		# T277 (HUMAN_FOUND 2026-11-05: "Map picker in singleplayer should have a play button so
		# that picking a map doesn't immediately start it"): a map button selects; PLAY starts.
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		box.add_child(row)
		var back := Button.new()  # user: PLAY takes BACK's old place, BACK shifts left
		back.text = "BACK"
		back.custom_minimum_size.x = 70
		back.add_theme_font_size_override("font_size", 14)
		back.pressed.connect(func() -> void:
			box.visible = false
			$FindMatchPanel/Choices.visible = true)
		row.add_child(back)
		# T469 (HUMAN_FOUND 2026-11-18: "Remove mode checkbox, just have \"MODE:\" text in match
		# selector"): the menu says what it picks (the lobby's read as a checkbox: Bot Fill's sat by it)
		var mode_l := Label.new()
		mode_l.text = "MODE:"
		mode_l.add_theme_font_size_override("font_size", 12)
		row.add_child(mode_l)
		var mode := OptionButton.new()  # T434: the mode menu (was the T285 death match checkbox)
		mode.name = "SpMode"
		mode.add_theme_font_size_override("font_size", 12)
		for m in _Lobby.MODES:
			mode.add_item(m[1])
		row.add_child(mode)
		var play := Button.new()
		play.name = "SpPlay"
		play.text = "PLAY"
		play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play.add_theme_font_size_override("font_size", 14)
		play.pressed.connect(_on_sp_play_pressed)
		row.add_child(play)
	var ts: int = int(Game.loadout.get("team_size", 3))
	var counts = Game.loadout.get("sp_bots")
	if not (counts is Array and counts.size() == 2):
		counts = [maxi(0, ts - 1), ts]  # default: the old fill to team_size
	(box.find_child("AllyBots", true, false) as SpinBox).value = int(counts[0])
	(box.find_child("EnemyBots", true, false) as SpinBox).value = int(counts[1])
	(box.find_child("SpMode", true, false) as OptionButton).select(_Lobby.mode_index(Game.loadout.get("mode", "beacons")))
	if Game.loadout.has("sp_map_def"):  # T670: back from a gauntlet / quick match
		Game.loadout["map_def"] = Game.loadout["sp_map_def"]
		Game.loadout.erase("sp_map_def")
	var cur = Game.loadout.get("map_def")
	if cur == null or not MAPS.has(cur.resource_path):
		Game.loadout["map_def"] = load(MAPS[0])  # T277: PLAY always has a map
	_highlight_sp_map(box)
	box.visible = true

func _highlight_sp_map(box: Node) -> void:
	var cur = Game.loadout.get("map_def")
	for i in MAPS.size():  # the current pick is highlighted
		var btn: Button = box.find_child("Map%d" % i, true, false)
		if cur != null and cur.resource_path == MAPS[i]:
			btn.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
		else:
			btn.remove_theme_color_override("font_color")

func _on_sp_map_pressed(idx: int) -> void:
	SoundManager.play_sfx_2d("ui_click")
	Game.loadout["map_def"] = load(MAPS[idx])
	Game.save_loadout()
	_highlight_sp_map(get_node("FindMatchPanel/MapChoices"))

func _on_sp_play_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	var box := get_node("FindMatchPanel/MapChoices")
	Game.loadout["sp_bots"] = [int((box.find_child("AllyBots", true, false) as SpinBox).value),
		int((box.find_child("EnemyBots", true, false) as SpinBox).value)]  # T251
	Game.loadout["mode"] = _Lobby.MODES[(box.find_child("SpMode", true, false) as OptionButton).selected][0]
	Game.save_loadout()
	Game.start_sp_match()  # T184: a local MP match with bot fill

func _on_find_host_pressed() -> void:
	_open_mp_entry(0)

func _on_find_join_pressed() -> void:
	_open_mp_entry(1)

func _open_mp_entry(tab: int) -> void:
	SoundManager.play_sfx_2d("ui_click")
	Game.save_loadout()  # the lobby reads this squad (Lobby._build_squad_data)
	Game.mp_entry_tab = tab
	get_tree().change_scene_to_file("res://scenes/ui/MPEntry.tscn")

# ---- T177: squad presets (whole squad + its weapon choices, by name; Game.save_preset) ----

func _on_presets_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	_rebuild_preset_list()
	$PresetPanel.visible = true

func _on_preset_close_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	$PresetPanel.visible = false

func _on_preset_name_submitted(_text: String) -> void:
	_on_preset_save_pressed()

func _on_preset_save_pressed() -> void:
	var edit: LineEdit = $PresetPanel/Box/SaveRow/NameEdit
	var pname := edit.text.strip_edges()
	if pname.is_empty():
		return
	SoundManager.play_sfx_2d("ui_click")
	Game.save_preset(pname)
	edit.text = ""
	_rebuild_preset_list()

func _rebuild_preset_list() -> void:
	var list: VBoxContainer = $PresetPanel/Box/Scroll/List
	for c in list.get_children():
		list.remove_child(c)  # B72: free the row names now
		c.queue_free()
	var names: Array = Game.loadout.get("presets", {}).keys()
	names.sort()
	for i in names.size():
		var row := HBoxContainer.new()
		row.name = "Preset%d" % i
		var lbl := Label.new()
		lbl.name = "Name"
		lbl.text = names[i]
		lbl.clip_text = true
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 14)
		row.add_child(lbl)
		for b in [["Load", "LOAD", _on_preset_load], ["Delete", "DELETE", _on_preset_delete]]:
			var btn := Button.new()
			btn.name = b[0]
			btn.text = b[1]
			btn.add_theme_font_size_override("font_size", 12)
			btn.pressed.connect((b[2] as Callable).bind(names[i]))
			row.add_child(btn)
		list.add_child(row)
	$PresetPanel/Box/Empty.visible = names.is_empty()

func _on_preset_load(pname: String) -> void:
	SoundManager.play_sfx_2d("ui_click")
	if not Game.load_preset(pname):
		return
	_load_squad()
	_refresh_lineup_mechs()
	_refresh_slot_btn_labels()
	$PresetPanel.visible = false

func _on_preset_delete(pname: String) -> void:
	SoundManager.play_sfx_2d("ui_click")
	Game.delete_preset(pname)
	_rebuild_preset_list()

func _on_find_cancel_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	$FindMatchPanel.visible = false

func _on_matchmaking_reset() -> void:
	$FindMatchPanel/Choices.visible = true
	var box := get_node_or_null("FindMatchPanel/MapChoices")
	if box != null:
		box.visible = false

func _on_settings_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	get_tree().change_scene_to_file("res://scenes/ui/Settings.tscn")

# B-f: the hangar was a dead end -- multiplayer (Title -> MPEntry) was unreachable
# without restarting the game.
func _on_title_pressed() -> void:
	SoundManager.play_sfx_2d("ui_click")
	get_tree().change_scene_to_file("res://scenes/ui/TitleScreen.tscn")

func _init_map_selection() -> void:
	if Game.loadout.get("map_def") == null:
		Game.loadout["map_def"] = load(MAPS[0])

# ---- Pilot tab progression UI (T71-T74) ----

func _build_pilot_extras() -> void:
	_pilot_stats_label = Label.new()
	_pilot_stats_label.offset_left   = 16.0
	_pilot_stats_label.offset_top    = 72.0
	_pilot_stats_label.offset_right  = 630.0
	_pilot_stats_label.offset_bottom = 90.0
	_pilot_stats_label.add_theme_font_size_override("font_size", 13)
	pilot_panel.add_child(_pilot_stats_label)
	_refresh_pilot_stats()

	var hdr := Label.new()
	hdr.text = "SKILLS"
	hdr.offset_left   = 16.0
	hdr.offset_top    = 98.0
	hdr.offset_right  = 630.0
	hdr.offset_bottom = 114.0
	hdr.add_theme_font_size_override("font_size", 14)
	pilot_panel.add_child(hdr)
	# T661: CAREER -- the pilot's totals, in a box over the skill list
	var cb := Button.new()
	cb.name = "CareerBtn"
	cb.text = "CAREER"
	cb.offset_left = 540.0
	cb.offset_top = 94.0
	cb.offset_right = 630.0
	cb.offset_bottom = 116.0
	cb.add_theme_font_size_override("font_size", 12)
	cb.pressed.connect(_toggle_career)
	pilot_panel.add_child(cb)

	var scroll := ScrollContainer.new()
	scroll.offset_left   = 0.0
	scroll.offset_top    = 118.0
	scroll.offset_right  = 640.0
	scroll.offset_bottom = 244.0
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pilot_panel.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vbox)
	_prog_nodes_container = vbox
	_build_progression_nodes()

func _toggle_career() -> void:
	SoundManager.play_sfx_2d("ui_click")
	var box := pilot_panel.get_node_or_null("CareerBox") as Label
	if box != null:
		box.queue_free()
		return
	box = Label.new()
	box.name = "CareerBox"
	box.offset_left = 16.0
	box.offset_top = 118.0
	box.offset_right = 630.0
	box.offset_bottom = 244.0
	box.add_theme_font_size_override("font_size", 13)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.06, 0.08, 0.95)
	bg.content_margin_left = 10.0
	bg.content_margin_top = 8.0
	box.add_theme_stylebox_override("normal", bg)
	box.text = career_text(Game.profile)
	pilot_panel.add_child(box)

## T661: the CAREER box's lines (static: probe career_stats reads it without a hangar).
static func career_text(prof: Dictionary) -> String:
	var c: Dictionary = prof.get("career", {})
	var kills: int = int(c.get("kills", 0))
	var deaths: int = int(c.get("deaths", 0))
	var fav := ""
	var most := 0
	var lives: Dictionary = c.get("lives", {})
	for m in lives:
		if int(lives[m]) > most:
			most = int(lives[m])
			fav = String(m)
	var lines := [
		"CAREER",
		"MATCHES %d    WINS %d    LOSSES %d" % [int(c.get("matches", 0)), int(prof.get("wins", 0)), int(prof.get("losses", 0))],
		"KILLS %d    DEATHS %d    K/D %.2f" % [kills, deaths, float(kills) / float(maxi(1, deaths))],
		"DAMAGE %d    BEACONS %d    HEALED %d" % [roundi(float(c.get("dealt", 0.0))), int(c.get("captures", 0)), roundi(float(c.get("healed", 0.0)))],
		"BEST MATCH %d KILLS" % int(c.get("best_kills", 0)),
		"FAVORITE MECH %s" % ("%s (%d LIVES)" % [fav.to_upper(), most] if fav != "" else "-"),
	]
	return "\n".join(lines)

func _refresh_pilot_stats() -> void:
	if _pilot_stats_label == null:
		return
	var lv: int    = Game.profile.get("level", 1)
	var xp: int    = Game.profile.get("xp", 0)
	var elo: int   = Game.profile.get("elo", 1000)
	var coins: int = Game.profile.get("coins", 0)
	var sp: int    = Game.skill_points_available()
	var xp_left: int = Game.xp_to_next_level()
	if xp_left > 0:
		_pilot_stats_label.text = "LVL: %d  |  XP: %d (+%d to next)  |  ELO: %d  |  COINS: %d  |  SP: %d" % [
			lv, xp, xp_left, elo, coins, sp]
	else:
		_pilot_stats_label.text = "LVL: %d (MAX)  |  XP: %d  |  ELO: %d  |  COINS: %d  |  SP: %d" % [
			lv, xp, elo, coins, sp]

func _skill_depth(key: String) -> int:
	var def: Dictionary = Game.SKILL_TREE.get(key, {})
	var parents: Array = def.get("parents", [])
	if parents.is_empty():
		return 0
	var max_parent_depth: int = 0
	for p: String in parents:
		max_parent_depth = maxi(max_parent_depth, _skill_depth(p))
	return max_parent_depth + 1

# T347 (HUMAN_FOUND 2026-11-08: "skill tree visual: a real branching tree -- a root system with the
# lowest tiers at the top, like the Age of Empires II tech tree"): one node per skill, roots on top,
# a line from parent to child, lit once the parent is owned; clicking a node buys / upgrades; the
# tooltip says all.
# T375 (HUMAN_FOUND 2026-11-09: "cramped and messy ... only right angles in the connecting lines, no
# angled lines. Lines should only go to direct children/parents"): skills sit on a fixed 5-column grid
# (TREE_GRID) with room between rows; lines run at right angles through the gaps between rows and
# columns, never across a node, and only to a direct parent (a parent another parent already descends
# from -- Damage under Reload, via Ability Recharge -- still gates the skill but draws no line).
# States: a skill you can buy or upgrade is never grayed out; its price shows, in red when the SP or
# coins are short. Only locked (a parent missing) and maxed skills are disabled.
const TREE_NODE := Vector2(104.0, 40.0)
const TREE_COL := 128.0  # 5 columns over the 640 px panel
const TREE_ROW := 62.0   # node + a 22 px gap for the lines
const TREE_W := 640.0
const TREE_GRID := {  # skill -> [column, row]; a new skill needs a cell here (probe skill_tree)
	"damage": [1, 0], "health": [3, 0],
	"projectile_speed": [0, 1], "move_speed": [1, 1], "ability_recharge": [2, 1], "repair_rate": [3, 1], "shield_capacity": [4, 1],
	"spread_reduction": [0, 2], "beacon_capture": [1, 2], "reload_speed": [2, 2], "heal_power": [3, 2], "powerup_duration": [4, 2],
	"scope_zoom": [0, 3], "contested_hold": [1, 3], "coin_pickup": [2, 3], "xp_bonus": [3, 3],
	"lock_speed": [4, 3],  # T695: moved over so Heal Power sits straight under Repair Rate
	"tracer_rounds": [0, 4],  # T551: under Sniper Scope, its sibling (the line runs down the column gap)
}
const COST_SHORT := Color(1.0, 0.3, 0.25)

func _tree_cell(key: String) -> Array:
	return TREE_GRID.get(key, [0, _skill_depth(key)])

func _tree_pos(key: String) -> Vector2:
	var c: Array = _tree_cell(key)
	return Vector2(TREE_COL * (float(c[0]) + 0.5) - TREE_NODE.x * 0.5, 4.0 + TREE_ROW * float(c[1]))

## A skill's parents that get a line: not one another parent already descends from.
func _drawn_parents(key: String) -> Array:
	var ps: Array = Game.SKILL_TREE[key].get("parents", [])
	return ps.filter(func(p): return not ps.any(func(q): return q != p and _descends(q, p)))

func _descends(key: String, ancestor: String) -> bool:
	for p in Game.SKILL_TREE[key].get("parents", []):
		if p == ancestor or _descends(p, ancestor):
			return true
	return false

## Right-angle route from parent to child: down into the gap under the parent's row, across, and
## (a child more than one row down) down a lane between columns to the gap above the child's row.
func _edge_points(p: String, key: String) -> PackedVector2Array:
	var a := _tree_pos(p) + Vector2(TREE_NODE.x * 0.5, TREE_NODE.y)
	var b := _tree_pos(key) + Vector2(TREE_NODE.x * 0.5, 0.0)
	var gap := TREE_ROW - TREE_NODE.y
	var y1 := a.y + gap * (0.35 if int(_tree_cell(p)[0]) <= 2 else 0.65)  # two roots' lines don't share a y
	var pts := PackedVector2Array([a, Vector2(a.x, y1)])
	if int(_tree_cell(key)[1]) - int(_tree_cell(p)[1]) > 1:
		var lane := b.x - TREE_COL * 0.5 if b.x >= a.x else b.x + TREE_COL * 0.5
		var y2 := b.y - gap * 0.5
		pts.append_array([Vector2(lane, y1), Vector2(lane, y2), Vector2(b.x, y2)])
	else:
		pts.append(Vector2(b.x, y1))
	pts.append(b)
	return pts

func _build_progression_nodes() -> void:
	if _prog_nodes_container == null:
		return
	for child in _prog_nodes_container.get_children():
		_prog_nodes_container.remove_child(child)  # detached now: the new tree keeps its name
		child.queue_free()
	var rows := 0
	for key: String in Game.SKILL_TREE.keys():
		rows = maxi(rows, int(_tree_cell(key)[1]) + 1)
	var tree := Control.new()
	tree.name = "SkillTree"
	tree.custom_minimum_size = Vector2(TREE_W, 8.0 + TREE_ROW * float(rows))
	_prog_nodes_container.add_child(tree)
	for key: String in Game.SKILL_TREE.keys():  # the lines first: under the nodes
		for p: String in _drawn_parents(key):
			var line := Line2D.new()
			line.name = "Edge_%s_%s" % [p, key]
			line.width = 1.5
			line.joint_mode = Line2D.LINE_JOINT_SHARP
			line.default_color = Color(0.45, 0.85, 0.5) if Game.skill_level(p) > 0 else Color(0.35, 0.36, 0.4)
			line.points = _edge_points(p, key)
			tree.add_child(line)
	for key: String in Game.SKILL_TREE.keys():
		tree.add_child(_skill_node(key, _tree_pos(key)))

func _skill_node(key: String, at: Vector2) -> Button:
	var def: Dictionary = Game.SKILL_TREE[key]
	var lv: int = Game.skill_level(key)
	var label_str: String = def.get("label", key)
	var btn := Button.new()
	btn.name = "Skill_%s" % key
	btn.position = at
	btn.size = TREE_NODE
	btn.clip_contents = true
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", -1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(box)
	var lines: Array = []
	for n in ["Name", "Effect", "Cost"]:
		var l := Label.new()
		l.name = n
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.clip_text = true
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_size_override("font_size", 8 if n == "Name" and label_str.length() <= 14 else 7)
		box.add_child(l)
		lines.append(l)
	var name_l: Label = lines[0]
	var eff_l: Label = lines[1]
	var cost_l: Label = lines[2]
	name_l.text = label_str.to_upper()
	var short := false
	if lv == 0:
		var needs: Array = def.get("parents", []).filter(func(p): return Game.skill_level(p) == 0)
		eff_l.text = Game.skill_effect_text(key, 1) if Game.skill_max(key) == 1 else "%s / lv" % Game.skill_effect_text(key, 1)
		if needs.is_empty():  # available: buy with 1 SP
			short = Game.skill_points_available() < 1
			cost_l.text = "BUY  1 SP"
			name_l.add_theme_color_override("font_color", Color(1.0, 0.9, 0.2))
			btn.pressed.connect(_on_skill_unlock.bind(key))
		else:
			cost_l.text = "LOCKED"
			for l in lines:
				l.add_theme_color_override("font_color", Color(0.5, 0.5, 0.52))
			btn.disabled = true
	elif lv >= Game.skill_max(key):
		eff_l.text = "%d/%d  %s" % [lv, Game.skill_max(key), Game.skill_effect_text(key, lv)]
		cost_l.text = "MAX"
		name_l.add_theme_color_override("font_color", Color(0.5, 1.0, 0.5))
		btn.disabled = true
	else:
		var cost: int = Game._SKILL_COSTS[lv - 1]
		short = int(Game.profile.get("coins", 0)) < cost
		eff_l.text = "%d/12  %s>%s" % [lv, Game.skill_effect_text(key, lv), Game.skill_effect_text(key, lv + 1)]
		cost_l.text = "UPGRADE  %d c" % cost
		name_l.add_theme_color_override("font_color", Color(0.4, 0.9, 1.0))
		btn.pressed.connect(_on_skill_upgrade.bind(key))
	if short:
		cost_l.add_theme_color_override("font_color", COST_SHORT)
	# T550 (user 2026-11-21: "Info box on pilot skills with details."): an "i" in the corner opens the
	# details (was a hover tooltip); the node itself still buys / upgrades
	var info := _info_button(btn, skill_info_text(key))
	info.set_meta("skill", key)
	info.add_theme_font_size_override("font_size", 9)
	info.custom_minimum_size = Vector2(12, 12)
	info.size = Vector2(12, 12)
	info.position = Vector2(TREE_NODE.x - 13.0, 1.0)
	return btn

## T550: a skill's info box -- what it does, its numbers at every stage, what it costs, what it needs.
static func skill_info_text(key: String) -> String:
	var def: Dictionary = Game.SKILL_TREE[key]
	var lv: int = Game.skill_level(key)
	var mx: int = Game.skill_max(key)
	var lines: Array = ["%s   (level %d / %d)" % [String(def.get("label", key)).to_upper(), lv, mx], String(def.get("desc", ""))]
	lines.append("")
	if mx > 1:
		lines.append("PER LEVEL  %s      AT LEVEL %d  %s" % [Game.skill_effect_text(key, 1), mx, Game.skill_effect_text(key, mx)])
	if lv == 0:
		lines.append("NOW  none   ->   LEVEL 1  %s" % Game.skill_effect_text(key, 1))
		lines.append("COST  1 skill point to buy (you have %d)" % Game.skill_points_available())
		var ps: Array = def.get("parents", [])
		if not ps.is_empty():
			var names := ", ".join(ps.map(func(p): return String(Game.SKILL_TREE[p].get("label", p))))
			lines.append(("NEEDS ONE OF  %s" if def.get("any_parent", false) and ps.size() > 1 else "NEEDS  %s") % names)
	elif lv >= mx:
		lines.append("NOW  %s   (maxed)" % Game.skill_effect_text(key, lv))
	else:
		lines.append("NOW  %s   ->   LEVEL %d  %s" % [Game.skill_effect_text(key, lv), lv + 1, Game.skill_effect_text(key, lv + 1)])
		lines.append("COST  %d coins to upgrade (you have %d)" % [int(Game._SKILL_COSTS[lv - 1]), int(Game.profile.get("coins", 0))])
	return "\n".join(lines)

func _on_skill_unlock(key: String) -> void:
	SoundManager.play_sfx_2d("ui_click")
	var ok := Game.unlock_skill(key)
	if ok and is_inside_tree():
		_refresh_pilot_stats()
		_build_progression_nodes()

func _on_skill_upgrade(key: String) -> void:
	SoundManager.play_sfx_2d("ui_click")
	var ok := Game.upgrade_skill(key)
	if ok and is_inside_tree():
		_refresh_pilot_stats()
		_build_progression_nodes()

