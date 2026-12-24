extends CanvasLayer

@onready var health_bar_fg: ColorRect = $HealthBarFG
@onready var score_label: Label = $ScoreLabel
@onready var crosshair: Control = $Crosshair
@onready var damage_flash: ColorRect = $DamageFlash
@onready var result_label: Label = $ResultLabel
@onready var shield_bar_bg: ColorRect = $ShieldBarBG
@onready var shield_bar_fg: ColorRect = $ShieldBarFG
@onready var bot_health_bar: ColorRect = $BotHealthBar
@onready var weapon_hud: Control = $WeaponHUD
@onready var eligible_indicator: Control = $EligibleIndicator
@onready var ability_label: Label = $AbilityLabel

# T236 (HUMAN_FOUND_ISSUES 2026-11-04: bars "obstruct vision too much"): 32 x 6 -> 20 x 3 px
const BOT_BAR_FULL_WIDTH := 20.0
const BOT_BAR_HEIGHT     := 3.0
const BOT_BAR_HEAD_OFFSET := Vector3(0.0, 3.5, 0.0)

var _damage_alpha: float = 0.0

var _match: Node = null
var _player_mech: Node = null
var _player_team: int = 0
var _bot_mechs: Array = []
var _bot_health_bars: Array = []   # red foreground health rects
var _bot_bg_bars: Array = []       # black background rects (constant full width)
var _ally_mechs: Array = []
var _ally_health_bars: Array = []  # green foreground health rects
var _ally_bg_bars: Array = []      # black background rects
var _name_tags: Array = []         # T325: [bot tags..., ally tags...] parallel to the bars
var _feed: RichTextLabel = null    # T324: kill feed + chat stub under the ability marker
var _feed_lines: Array = []        # [bbcode, age s]
const FEED_LINES := 4
const FEED_LIFE_S := 6.0
var _spectate_label: Label = null
var _spectating := false

var _beacons: Array = []
var _beacon_dots: Array = []       # BeaconDot per beacon, top-center ownership circles
var _score_bars: Array = []        # [{bg, fg, max_w}] team 0 and 1 score bars
var _team_count_labels: Array = [] # [team0_label, team1_label] alive counters
var _clock_label: Label = null     # T285: death match countdown (top center, no score bars)

var _original_player_mech: Node = null  # keeps the original ref after spectate switch
var _squad_picker: Control = null

signal squad_slot_selected(slot_idx: int)

# T328: in a match the canvas follows the window's shape (Arena sets aspect EXPAND), so a resize
# or fullscreen toggle mid-match re-lays the pieces placed from the canvas size (the minimap is
# anchored and follows by itself).
func _on_view_resized() -> void:
	if not is_inside_tree():  # a HUD on its way out (its arena is being freed)
		return
	if is_instance_valid(_player_mech):
		weapon_hud.setup(_player_mech)
	if not _score_bars.is_empty():
		setup_beacon_bars(_beacons)

func setup(match_node: Node, player_mech: Node, player_team: int) -> void:
	if not get_viewport().size_changed.is_connected(_on_view_resized):
		get_viewport().size_changed.connect(_on_view_resized)
	_match = match_node
	_player_mech = player_mech
	_original_player_mech = player_mech
	_player_team = player_team
	weapon_hud.setup(player_mech)
	score_label.visible = false

const MINIMAP_PX := 100.0  # HUD base px (shown 2x at 1280x720); clears the top-center score bars
var minimap: Control = null  # T202

func setup_minimap(arena: Node, team: int, center: Vector2, half: float,
		outline: PackedVector2Array, beacons: Array) -> void:
	if minimap == null:
		minimap = load("res://scripts/Minimap.gd").new()
		minimap.name = "Minimap"
		minimap.process_mode = Node.PROCESS_MODE_ALWAYS  # the spawn picker runs while SP is paused
		add_child(minimap)
	_minimap_corner()
	minimap.arena = arena
	minimap.local_team = team
	minimap.center = center
	minimap.half = half
	minimap.outline = outline
	minimap.beacons = beacons
	minimap.set_features(arena.get("_map") if arena != null else null)  # T239 (after half: it sizes the filter)
	if arena != null and arena.has_method("spawn_points"):
		minimap.face_side(arena.call("spawn_points", team))  # T739: own side at the bottom

func _minimap_corner() -> void:
	minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	minimap.offset_left = -MINIMAP_PX - 16.0
	minimap.offset_right = -16.0
	minimap.offset_top = 16.0
	minimap.offset_bottom = 16.0 + MINIMAP_PX

# T203: the minimap, full size in the middle, with a numbered button on each of the
# team's spawn points (world positions). Emits spawn_selected(index).
signal spawn_selected(idx: int)
signal spawn_back  # T322: BACK from the spawn picker to the mech picker
var _squad_args: Array = []  # T322: the last squad picker's [squad, slot_used, heading]
const SPAWN_MAP_PX := 280.0
var _spawn_ui: Array = []
# T471 (HUMAN_FOUND 2026-11-18: "Too easy to double-click the spawnpoint and respawn immediately."):
# the picker opens under the click that chose the mech, so a double-click's second half landed on a
# spawn point. Its buttons ignore presses for SPAWN_ARM_MS after it opens.
const SPAWN_ARM_MS := 400
var _spawn_shown_ms := -100000

const STARFIELD := preload("res://shaders/starfield.gdshader")
const STARS_Z := 8  # over the world's name tags / kill feed, under the squad picker (10)

func show_spawn_picker(points: Array, rearm := true) -> void:
	hide_spawn_picker()
	if rearm:  # T677: a redraw while it's open keeps the first open's arm time
		_spawn_shown_ms = Time.get_ticks_msec()
	if minimap == null:
		return
	minimap.set_anchors_preset(Control.PRESET_CENTER)
	minimap.offset_left = -SPAWN_MAP_PX * 0.5
	minimap.offset_right = SPAWN_MAP_PX * 0.5
	minimap.offset_top = -SPAWN_MAP_PX * 0.5 + 20.0
	minimap.offset_bottom = SPAWN_MAP_PX * 0.5 + 20.0
	minimap.bg_alpha = 0.85
	# T751 (user 2026-12-14: "Before spawning, should not spectate a teammate who spawned first. Instead, have the
	# minimap be on a background of shifting stars."): a full-screen starfield over the world (and its name tags),
	# under the map and the banner
	var stars := ColorRect.new()
	stars.name = "SpawnStars"
	stars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stars.material = ShaderMaterial.new()
	(stars.material as ShaderMaterial).shader = STARFIELD
	stars.z_index = STARS_Z
	add_child(stars)
	_spawn_ui.append(stars)
	minimap.z_index = STARS_Z + 1
	# T410 (HUMAN_FOUND: "\"Select spawn point\" should be more visible, a different color, bigger
	# across the top when picking mechs in a match"): a banner across the top of the screen
	var head := Label.new()
	head.name = "SpawnBanner"
	head.text = "SELECT SPAWN POINT"
	head.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	head.offset_top = 34.0     # under the team bars / counts, above the map
	head.offset_bottom = 60.0
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_size_override("font_size", 20)
	head.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	head.add_theme_constant_override("outline_size", 4)
	head.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.z_index = STARS_Z + 1
	add_child(head)
	_spawn_ui.append(head)
	var sb := StyleBoxFlat.new()
	sb.bg_color = minimap.ALLY
	sb.set_border_width_all(2)
	sb.border_color = Color(1, 1, 1)
	sb.set_corner_radius_all(4)
	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = minimap.ALLY.lightened(0.35)
	# T322 (HUMAN_FOUND 2026-11-05: "During a match, the spawnpoint picker should have a back
	# button that goes back to the mech picker")
	if not _squad_args.is_empty():
		var back := Button.new()
		back.name = "SpawnBack"
		back.text = "< BACK"
		back.add_theme_font_size_override("font_size", 12)
		back.position = Vector2(6, SPAWN_MAP_PX - 30.0)
		back.pressed.connect(func() -> void:
			hide_spawn_picker()
			spawn_back.emit()
			show_squad_picker_mp(_squad_args[0], _squad_args[1], _squad_args[2]))
		minimap.add_child(back)
		_spawn_ui.append(back)
	for i in points.size():
		if points[i] == null:  # T434: a beacon not held (yet)
			continue
		var b := Button.new()
		b.name = "Spawn%d" % i
		b.text = str(i + 1)
		b.size = Vector2(26, 26)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb_hover)
		b.add_theme_stylebox_override("pressed", sb_hover)
		b.position = minimap.to_map(points[i]) - b.size * 0.5
		b.pressed.connect(func() -> void:
			if Time.get_ticks_msec() - _spawn_shown_ms >= SPAWN_ARM_MS:  # T471
				spawn_selected.emit(i))
		minimap.add_child(b)
		_spawn_ui.append(b)
	_pointer_screens_changed()  # T497

## T541: Orbital targeting -- the minimap at the spawn picker's size in the middle, with a banner.
var _orbital_banner: VBoxContainer = null  # two short lines on top of the map: one long one lay over the health bar
func orbital_targeting_shown(on: bool, left: int) -> void:
	if minimap == null:
		return
	if not on:
		if is_instance_valid(_orbital_banner):
			_orbital_banner.queue_free()
		_orbital_banner = null
		minimap.bg_alpha = 0.55
		minimap.z_index = 0
		_minimap_corner()
		return
	minimap.z_index = STARS_Z + 1  # over the name tags, bars and toasts, as the spawn picker's
	minimap.set_anchors_preset(Control.PRESET_CENTER)
	minimap.offset_left = -SPAWN_MAP_PX * 0.5
	minimap.offset_right = SPAWN_MAP_PX * 0.5
	minimap.offset_top = -SPAWN_MAP_PX * 0.5 + 20.0
	minimap.offset_bottom = SPAWN_MAP_PX * 0.5 + 20.0
	minimap.bg_alpha = 0.85
	if not is_instance_valid(_orbital_banner):
		_orbital_banner = VBoxContainer.new()
		_orbital_banner.set_anchors_preset(Control.PRESET_CENTER)
		_orbital_banner.offset_left = -SPAWN_MAP_PX * 0.5
		_orbital_banner.offset_right = SPAWN_MAP_PX * 0.5
		_orbital_banner.offset_bottom = minimap.offset_top + 2.0
		_orbital_banner.offset_top = _orbital_banner.offset_bottom - 26.0
		_orbital_banner.add_theme_constant_override("separation", -4)
		_orbital_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_orbital_banner.modulate = Color(0.55, 0.9, 1.0)
		_orbital_banner.z_index = STARS_Z + 1
		for t in [["", 12], ["ESC / RIGHT-CLICK CANCELS", 9]]:
			var line := Label.new()
			line.text = t[0]
			line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			line.add_theme_font_size_override("font_size", t[1])
			line.add_theme_constant_override("outline_size", 3)
			line.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
			_orbital_banner.add_child(line)
		add_child(_orbital_banner)
	(_orbital_banner.get_child(0) as Label).text = "ORBITAL STRIKE: CLICK A TARGET%s" % (
		"" if left <= 1 else " (%d LEFT)" % left)

## T551: "TRACERS ON / OFF" for a moment after T.
var _tracer_label: Label = null
var _tracer_tw: Tween = null
func tracer_notice(on: bool) -> void:
	if not is_instance_valid(_tracer_label):
		_tracer_label = Label.new()
		_tracer_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		_tracer_label.offset_top = -78.0
		_tracer_label.offset_bottom = -60.0
		_tracer_label.add_theme_font_size_override("font_size", 14)
		add_child(_tracer_label)
	_beside_mech(_tracer_label)
	_tracer_label.text = "TRACERS ON" if on else "TRACERS OFF"
	_tracer_label.modulate = Color(1.0, 0.85, 0.35, 1.0) if on else Color(0.7, 0.7, 0.7, 1.0)
	if _tracer_tw != null:
		_tracer_tw.kill()  # the last one's fade would take this one with it
	_tracer_tw = _tracer_label.create_tween()
	_tracer_tw.tween_interval(1.2)
	_tracer_tw.tween_property(_tracer_label, "modulate:a", 0.0, 0.4)

## A short message goes beside our own mech, not over it: right of it, or left of it when it stands on the right (the
## left shoulder's view).
const BESIDE_PX := 90.0  # from the middle of the screen
func _beside_mech(l: Label) -> void:
	var left := Game.shoulder == -1.0
	l.offset_left = -310.0 if left else BESIDE_PX
	l.offset_right = -BESIDE_PX if left else 310.0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if left else HORIZONTAL_ALIGNMENT_LEFT

func spawn_picker_open() -> bool:  # T677
	return not _spawn_ui.is_empty()

func hide_spawn_picker() -> void:
	for n in _spawn_ui:
		if is_instance_valid(n):
			n.queue_free()
	_spawn_ui.clear()
	_pointer_screens_changed()
	if minimap != null:
		minimap.z_index = 0
		minimap.bg_alpha = 0.55
		_minimap_corner()

func setup_bot_bars(mechs: Array) -> void:
	_clear_name_tags()
	# Free all dynamically created bars from a previous call.
	for bar in _bot_health_bars:
		if is_instance_valid(bar) and bar != bot_health_bar:
			bar.queue_free()
	for bar in _bot_bg_bars:
		if is_instance_valid(bar):
			bar.queue_free()
	_bot_health_bars.clear()
	_bot_bg_bars.clear()
	_bot_mechs = mechs
	for i in mechs.size():
		# Black background - z_index -1 ensures it always renders behind the fg.
		var bg := ColorRect.new()
		bg.color = Color(0.0, 0.0, 0.0, 0.85)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.z_index = -1
		bg.visible = false
		add_child(bg)
		_bot_bg_bars.append(bg)

		# Red foreground health bar.
		if i == 0:
			_bot_health_bars.append(bot_health_bar)
		else:
			var bar := ColorRect.new()
			bar.color = Color(1.0, 0.15, 0.1, 1)
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar.visible = false
			add_child(bar)
			_bot_health_bars.append(bar)

func setup_ally_bars(mechs: Array) -> void:
	_clear_name_tags()
	for bar in _ally_health_bars:
		if is_instance_valid(bar):
			bar.queue_free()
	for bar in _ally_bg_bars:
		if is_instance_valid(bar):
			bar.queue_free()
	_ally_health_bars.clear()
	_ally_bg_bars.clear()
	_ally_mechs = mechs
	for _i in mechs.size():
		var bg := ColorRect.new()
		bg.color = Color(0.0, 0.0, 0.0, 0.85)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.z_index = -1
		bg.visible = false
		add_child(bg)
		_ally_bg_bars.append(bg)
		var bar := ColorRect.new()
		bar.color = Color(0.2, 0.85, 0.2, 1.0)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.visible = false
		add_child(bar)
		_ally_health_bars.append(bar)

const _DOT_SIZE   := 18.0
const _DOT_GAP    := 4.0
const _BAR_W      := 120.0
const _BAR_H      := 14.0
const _BAR_Y      := 6.0
const _BAR_GAP    := 8.0   # gap between bar and dot strip
const _HEALTH_END := 178.0  # the health bar's right edge (HUD.tscn): the score bars stop _BAR_GAP short of it

func setup_beacon_bars(beacons: Array) -> void:
	for dot in _beacon_dots:
		if is_instance_valid(dot): dot.queue_free()
	_beacon_dots.clear()
	for entry in _score_bars:
		if is_instance_valid(entry.bg): entry.bg.queue_free()
		if is_instance_valid(entry.fg): entry.fg.queue_free()
	_score_bars.clear()
	# Sort beacons left-to-right by world X so dot positions match spatial layout.
	# Ties (same X column) broken by Z descending (upper map first).
	var sorted := beacons.duplicate()
	sorted.sort_custom(func(a, b):
		if absf(a.position.x - b.position.x) > 0.5:
			return a.position.x < b.position.x
		return a.position.z > b.position.z)
	_beacons = sorted

	var n := sorted.size()
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var strip_w: float = float(n) * _DOT_SIZE + float(max(0, n - 1)) * _DOT_GAP
	var strip_x: float = (vp.x - strip_w) * 0.5
	# at 640 wide (every window shape up to 16:9) a full-length bar lay over the end of the health bar
	var bar_w := minf(_BAR_W, strip_x - _BAR_GAP * 2.0 - _HEALTH_END)

	# Beacon dot circles
	var dot_script := load("res://scripts/BeaconDot.gd")
	for i in n:
		var dot: Control = dot_script.new()
		var dx: float = strip_x + float(i) * (_DOT_SIZE + _DOT_GAP)
		dot.offset_left   = dx
		dot.offset_right  = dx + _DOT_SIZE
		dot.offset_top    = _BAR_Y + (_BAR_H - _DOT_SIZE) * 0.5
		dot.offset_bottom = dot.offset_top + _DOT_SIZE
		add_child(dot)
		_beacon_dots.append(dot)

	# Team score bars flanking the dot strip. T628 (HUMAN_FOUND 2026-12-03: the enemy bar should "shrink from the left
	# toward the right, and the right edge should stay constant"): by the player's side -- slot 0 (left) is our team,
	# slot 1 (right) the enemy's, whichever team number we play (a team-1 player had the enemy on the left, shrinking
	# toward the middle, and our alive count under it)
	for s in 2:
		var t: int = _player_team if s == 0 else 1 - _player_team
		var bar_left: float
		var bar_right: float
		if s == 0:
			bar_right = strip_x - _BAR_GAP
			bar_left  = bar_right - bar_w
		else:
			bar_left  = strip_x + strip_w + _BAR_GAP
			bar_right = bar_left + bar_w
		var bg := ColorRect.new()
		bg.color = Color(0.08, 0.08, 0.08, 0.88)
		bg.offset_left   = bar_left
		bg.offset_right  = bar_right
		bg.offset_top    = _BAR_Y
		bg.offset_bottom = _BAR_Y + _BAR_H
		add_child(bg)
		var fg := ColorRect.new()
		fg.color = Game.team_color(t)  # T506: own side blue
		fg.offset_left   = bar_left
		fg.offset_right  = bar_right
		fg.offset_top    = _BAR_Y
		fg.offset_bottom = _BAR_Y + _BAR_H
		add_child(fg)
		_score_bars.append({"bg": bg, "fg": fg, "left": bar_left, "right": bar_right, "max_w": bar_w, "team": t})
		if _match != null and _match.get("deathmatch"):  # T285: no score at all
			bg.visible = false
			fg.visible = false
	if _match != null and _match.get("deathmatch") and _clock_label == null:
		_clock_label = Label.new()
		_clock_label.add_theme_font_size_override("font_size", 14)
		_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_clock_label)
	if _clock_label != null:  # (re)placed on every layout -- T328 resizes
		_clock_label.offset_left = strip_x - 40.0  # the hidden bars leave room for "10:00"
		_clock_label.offset_right = strip_x + 40.0
		_clock_label.offset_top = _BAR_Y - 4.0
		_clock_label.offset_bottom = _BAR_Y + _BAR_H + 4.0

	# Alive-count labels just below each score bar.
	for entry in _team_count_labels:
		if is_instance_valid(entry):
			entry.queue_free()
	_team_count_labels.clear()
	for s in 2:  # T628: under its own team's bar (slot 0 ours)
		var bar: Dictionary = _score_bars[s]
		var lbl := Label.new()
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", Game.team_color(int(bar["team"])).lightened(0.3))  # T506
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.offset_left   = bar["left"]
		lbl.offset_right  = bar["right"]
		lbl.offset_top    = _BAR_Y + _BAR_H + 2.0
		lbl.offset_bottom = _BAR_Y + _BAR_H + 16.0
		add_child(lbl)
		_team_count_labels.append(lbl)

# T195: an isolated hit (rifle, sniper, rocket) flashes; hits arriving within STREAM_GAP
# of each other (laser, MG) are one continuous stream that holds a steady tint instead
# (re-flashing every MG hit was a 0.45 -> 0.25 sawtooth flicker). Same-tick hits
# (shotgun pellets) are one hit. Frame time, not the wall clock (headless runs).
const FLASH_A := 0.45
const TINT_A := 0.22
const STREAM_GAP := 0.3
var _since_hit := INF
var _streaming := false
var _last_hit_tick := -1

func show_damage() -> void:
	var tick := Engine.get_physics_frames()
	if tick == _last_hit_tick:
		return
	_last_hit_tick = tick
	_streaming = _since_hit < STREAM_GAP
	_since_hit = 0.0
	if not _streaming:
		_damage_alpha = FLASH_A

# T743 (user on T727: "Bullets should play no sound for your hits on the enemy, unless you're close enough to hear
# the impact"): no hit sound on the player's side -- the 3D impact at the target (heard by distance) is the only one.
func register_hit() -> void:
	crosshair.register_hit()

## T717: the local player's magazine is full again.
func register_reload() -> void:
	if Game.settings.get("reload_sound", true):
		SoundManager.play_sfx_2d("reload_done", -6.0)

func _ready() -> void:
	squad_slot_selected.connect(func(i: int) -> void: _picked_slot = i)  # T765
	process_mode = Node.PROCESS_MODE_ALWAYS
	# T626 (HUMAN_FOUND 2026-12-03: "Name tags are currently pretty jittery. Make them move smoothly"): the HUD is
	# made before the mechs, so its _process ran first and placed the over-head bars and name tags from the camera
	# the mechs' _process then moved (shoulder ease, pitch, shake) -- a frame behind. Process after them.
	process_priority = 1000
	Game.moment_marked.connect(_on_moment_marked)  # T556

func _on_moment_marked() -> void:
	pickup_toast("MARKED -- that moment is in the recording", Color("#ffd24a"))

func start_spectating(mech: Node) -> void:
	_player_mech = mech
	crosshair.visible = false
	weapon_hud.visible = false
	if _spectate_label == null:
		_spectate_label = Label.new()
		_spectate_label.add_theme_font_size_override("font_size", 14)
		_spectate_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_spectate_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_spectate_label.offset_top = 62.0  # clear of the beacon dots, the alive counts and the ability line
		_spectate_label.offset_left  = -200.0
		_spectate_label.offset_right =  200.0
		_spectate_label.offset_bottom = 80.0
		add_child(_spectate_label)
	var mech_team: int = mech.get("team") if "team" in mech else -1
	var is_ally: bool = mech_team == _player_team
	var tag: String = "ALLY" if is_ally else "ENEMY"
	var col: Color = Color(0.45, 0.80, 1.0) if is_ally else Color(1.0, 0.45, 0.35)
	_spectate_label.text = "SPECTATING %s: %s" % [tag, _pilot_name(mech)]
	_spectate_label.add_theme_color_override("font_color", col)
	_spectating = true
	_spectate_label.visible = false  # _process shows it, after the ride

## The callsign of `mech`'s pilot, else what it flies.
func _pilot_name(mech: Node) -> String:
	var roster: Array = Game.mp_active_match["roster"]
	var ri := int(mech.get("roster_idx"))
	var callsign := str(roster[ri].get("name", "")) if ri >= 0 and ri < roster.size() else ""
	if callsign != "":
		return callsign
	var sp = mech.get_meta("spawn", [""])  # [mech_def path, ...] (T206)
	return String(sp[0]).get_file().get_basename()

func stop_spectating() -> void:
	_spectating = false
	if _spectate_label != null:
		_spectate_label.visible = false
	crosshair.visible = true
	weapon_hud.visible = true

func show_result_mp(winner_team: int, stats: Array) -> void:
	_results_up = true  # T497 / T498: the pointer stays free until the scene changes
	_pointer_screens_changed()
	result_label.visible = false
	crosshair.visible = false
	_build_stats_panel_mp(winner_team, stats)

const RESULT_ROWS_H := 170.0  # ~7 rows visible; the rest scroll (T215)
# T382 (HUMAN_FOUND 2026-11-09: the numbers shifted with name length): fixed column widths
# (px), the same for the header and every row; a long name is cut with "...".
const RESULT_COLS := [190, 90, 50, 60, 60, 40]

func _result_cell(text: String, col: int, font: int) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font)
	lbl.custom_minimum_size.x = RESULT_COLS[col]
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return lbl

func _build_stats_panel_mp(winner_team: int, stats: Array) -> void:
	var backdrop := ColorRect.new()
	backdrop.process_mode = Node.PROCESS_MODE_ALWAYS
	backdrop.color = Color(0, 0, 0, 1)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.process_mode = Node.PROCESS_MODE_ALWAYS
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)
	center.add_child(panel)

	var header := Label.new()
	header.text = "DRAW" if winner_team < 0 else "YOU WIN" if winner_team == _player_team else "YOU LOSE"  # T285
	header.add_theme_font_size_override("font_size", 28)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.modulate = Color(0.9, 0.9, 0.5) if winner_team < 0 else Color(0.2, 1.0, 0.2) if winner_team == _player_team else Color(1.0, 0.3, 0.3)
	vbox.add_child(header)
	vbox.add_child(HSeparator.new())

	var col_hdr := HBoxContainer.new()
	col_hdr.name = "ResultCols"
	var cols := ["PLAYER", "ELO", "KILLS", "DEALT", "TAKEN", "CAPS"]  # T364: KILLS
	for i in cols.size():
		col_hdr.add_child(_result_cell(cols[i], i, 13))
	vbox.add_child(col_hdr)
	vbox.add_child(HSeparator.new())
	# T215: the player rows scroll; title, columns and button stay put. A 5v5 table pushed
	# the button below the 360 px screen -- the match looked frozen (SP for good, MP
	# until the 30 s auto-return).
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, RESULT_ROWS_H)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	vbox.add_child(scroll)

	for entry: Dictionary in stats:
		var peer_id: int = entry.get("peer_id", 0)
		var pilot_name: String
		var elo_str: String
		if peer_id == 0:
			pilot_name = "[BOT] " + str(entry.get("name", "")) if str(entry.get("name", "")) != "" else "[BOT]"  # T325
			elo_str = "-"
		else:
			var pdata: Dictionary = Game.mp_lobby["peers"].get(peer_id, {})
			pilot_name = pdata.get("pilot_name", "Peer %d" % peer_id)
			# T168: new rating + change, same math as Game._update_mp_profile.
			var pre: int = entry.get("pre_elo", 0)
			var t: int = entry.get("team", -1)
			var d := Game.mp_elo_delta(pre, Game.mp_opp_elos(t, stats), Game.match_result(t, winner_team))
			elo_str = "%d (%+d)" % [pre + d, d] if pre > 0 else "-"
		if entry.get("disconnected", false):
			pilot_name = "[DC] " + pilot_name
		var row := HBoxContainer.new()
		var cells := [
			pilot_name,
			elo_str,
			"%d" % int(entry.get("kills", 0)),
			"%.0f" % entry.get("dealt", 0.0),
			"%.0f" % entry.get("taken", 0.0),
			"%d" % entry.get("captures", 0),
		]
		for i in cells.size():
			row.add_child(_result_cell(cells[i], i, 14))
		rows.add_child(row)

	vbox.add_child(HSeparator.new())
	# T364: what this match pays you (Game._apply_match does the same sum, then the coin skill)
	for entry: Dictionary in stats:
		if int(entry.get("peer_id", -1)) == multiplayer.get_unique_id() and int(entry.get("peer_id", -1)) > 0:
			var won := winner_team >= 0 and winner_team == int(entry.get("team", -1))
			var coins := Label.new()
			coins.name = "CoinBreakdown"
			coins.text = "COINS  %s %d  +  KILLS %d  +  PICKUPS %d" % ["WIN" if won else "MATCH", 75 if won else 20,
				int(entry.get("kill_coins", 0)), int(entry.get("coins", 0))]
			coins.add_theme_font_size_override("font_size", 13)
			coins.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			coins.modulate = Color(1.0, 0.85, 0.3)
			vbox.add_child(coins)
			# T536: and the XP -- the result, plus what you did (before the XP Bonus skill)
			var xp := Label.new()
			xp.name = "XpBreakdown"
			var my_elo: int = int(entry.get("pre_elo", 0)) if int(entry.get("pre_elo", 0)) > 0 else int(Game.profile.get("elo", 1000))
			var opp: Array = Game.mp_opp_elos(int(entry.get("team", -1)), stats)
			var avg := 0
			for e in opp:
				avg += int(e)
			avg /= maxi(1, opp.size())
			xp.text = "XP  %s %d  +  MATCH %d  (kills, captures, damage, healing)" % ["WIN" if won else "RESULT",
				Game.result_xp(won, avg, my_elo), Game.match_xp(entry)]
			xp.add_theme_font_size_override("font_size", 13)
			xp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			xp.modulate = Color(0.6, 0.85, 1.0)
			vbox.add_child(xp)

	var btn := Button.new()
	btn.name = "BackToLobbyBtn"
	btn.text = "BACK TO LOBBY"
	btn.add_theme_font_size_override("font_size", 15)
	if Game.multiplayer.multiplayer_peer is OfflineMultiplayerPeer:  # T184: SP -> hangar
		btn.text = "RETURN TO HANGAR"
		btn.pressed.connect(func():
			Game._clear_mp_session()
			get_tree().change_scene_to_file("res://scenes/ui/Hangar.tscn"))
	elif Game.multiplayer.is_server():
		btn.pressed.connect(func(): Game._confirm_ready_for_next_local())
	else:
		btn.pressed.connect(func(): Game._rpc_ready_for_next.rpc_id(1))
	if not (Game.multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		# T729: back at once (T498's wait for the others is gone); disabled so a second press sends nothing
		btn.pressed.connect(func(): btn.disabled = true)
	vbox.add_child(btn)
	btn.grab_focus.call_deferred()

# T497 / T498: which pointer screens are up -> Game.ui_needs_pointer (and the mouse freed)
var _results_up := false

func _pointer_screens_changed() -> void:
	var picker: bool = _squad_picker != null and is_instance_valid(_squad_picker) and not _squad_picker.is_queued_for_deletion()
	Game.ui_needs_pointer = _results_up or picker or not _spawn_ui.is_empty()
	if Game.ui_needs_pointer:
		Game.set_mouse_captured(false)

func _exit_tree() -> void:
	Game.ui_needs_pointer = false

var _hangar_shown := false  # T753: the bay door opens once a match
var _picked_slot := -1  # T765: the squad slot last picked (DropPod launches that bay)

func show_squad_picker_mp(squad: Array, slot_used: Array, heading := "SELECT NEXT MECH") -> void:
	hide_squad_picker_mp()
	_squad_args = [squad, slot_used, heading]  # T322: BACK from the spawn picker reopens this
	Game.set_mouse_captured(false)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.0, 0.85)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.z_index = 10  # T323: over the name tags / kill feed made after it
	add_child(backdrop)
	_squad_picker = backdrop
	# T753 (user 2026-12-14: "the hangar door opening, and the mech selector being the visual (basically just
	# changing the background in the mech picker)"): the frigate's hangar bay behind the cards -- the bay door opens
	# on the match's first picker, stands open on the rest -- under a light dim; CINEMATICS off: the black as before
	# T765 (user 2026-12-15: "Instead of the mech picker overlaying a single bay, make the bay have all five ... The
	# picker should look like the hangar, just not a repair bay and instead in the side of the frigate."): the squad
	# stands in the frigate's launch bay (LaunchBay: the hangar lineup, the window's shutter rising on the match's
	# first picker); the cards are its five columns -- click a mech or its name
	if bool(Game.settings.get("cinematics", true)):
		backdrop.color = Color(0.01, 0.012, 0.035)
		var stars := ColorRect.new()
		stars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stars.material = ShaderMaterial.new()
		(stars.material as ShaderMaterial).shader = STARFIELD
		backdrop.add_child(stars)
		var bay := LaunchBay.new(squad, slot_used, not _hangar_shown)
		stars.add_child(bay)
		_hangar_shown = true
		_pointer_screens_changed()  # T497
		_bay_columns(backdrop, bay, squad, slot_used, heading)
		return
	_pointer_screens_changed()  # T497
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	center.add_child(vbox)
	var title := Label.new()
	title.text = heading
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	# T323 (HUMAN_FOUND 2026-11-05 late): a miniature hangar lineup -- each mech with the weapons
	# it carries, so two of the same mech can be told apart; no bay dressing (no cones, drones)
	var row := HBoxContainer.new()
	row.name = "MechCards"
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(row)
	for i in range(squad.size()):
		var sq: Dictionary = squad[i]
		var mech_path: String = sq.get("mech", "")
		if mech_path == "":
			continue
		if i < slot_used.size() and slot_used[i]:
			continue
		var md = ResourceLoader.load(mech_path)
		var label_text: String = md.display_name if md != null and "display_name" in md else mech_path.get_file()
		var card := VBoxContainer.new()
		card.name = "Card%d" % i
		card.add_theme_constant_override("separation", 2)
		row.add_child(card)
		var guns: Array = []
		var idx := i
		if md != null and md.get("scene") != null:
			guns = _mini_bay(card, md, sq.get("weapons", []))
			# T344 (HUMAN_FOUND 2026-11-08): the picture picks the mech too, not just its name
			var pic := card.get_child(card.get_child_count() - 1) as Control
			pic.mouse_filter = Control.MOUSE_FILTER_STOP
			pic.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			pic.gui_input.connect(func(ev: InputEvent) -> void:
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					squad_slot_selected.emit(idx))
		var btn := Button.new()
		btn.text = label_text.to_upper()
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func(): squad_slot_selected.emit(idx))
		card.add_child(btn)
		var wl := Label.new()  # the loadout in words too: two of a mech differ here at a glance
		wl.text = " / ".join(guns)
		wl.add_theme_font_size_override("font_size", 8)
		wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wl.custom_minimum_size.x = CARD_PX.x
		card.add_child(wl)

const CARD_PX := Vector2i(108, 140)  # HUD px; the 3D renders at 2x (the window's pixels)
const LaunchBay := preload("res://scripts/LaunchBay.gd")

## T765: the picker over the launch bay -- the heading on top, then a column per bay (LaunchBay.COLUMN of the width,
## from LaunchBay.MARGIN) holding a see-through button over the mech and its name + loadout under it; a spent or
## empty bay's column stays empty. Same node names as the cards (MechCards / Card<i>) for the harness and probes.
func _bay_columns(backdrop: Control, bay: Node, squad: Array, slot_used: Array, heading: String) -> void:
	var title := Label.new()
	title.text = heading
	title.add_theme_font_size_override("font_size", 24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 24.0
	title.offset_bottom = 60.0
	backdrop.add_child(title)
	var row := HBoxContainer.new()
	row.name = "MechCards"
	row.add_theme_constant_override("separation", 0)
	row.anchor_left = LaunchBay.MARGIN
	row.anchor_right = 1.0 - LaunchBay.MARGIN
	row.anchor_top = 0.2
	row.anchor_bottom = 0.97
	backdrop.add_child(row)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 1, 1, 0.08)
	hover.border_color = Color(1.0, 0.78, 0.28, 0.9)
	hover.set_border_width_all(2)
	var clear := StyleBoxEmpty.new()
	for i in 5:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		row.add_child(col)
		var m: Node = bay.call("mech_at", i)
		if m == null:
			continue
		col.name = "Card%d" % i
		var idx := i
		var pick := Button.new()  # over the mech
		pick.name = "Pick"
		pick.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pick.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		pick.focus_mode = Control.FOCUS_NONE
		for st in ["normal", "pressed", "focus", "disabled"]:
			pick.add_theme_stylebox_override(st, clear)
		pick.add_theme_stylebox_override("hover", hover)
		pick.pressed.connect(func(): squad_slot_selected.emit(idx))
		col.add_child(pick)
		var md = load(String(squad[i].get("mech", "")))
		var btn := Button.new()
		btn.text = String(md.display_name).to_upper() if md != null else "?"
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func(): squad_slot_selected.emit(idx))
		col.add_child(btn)
		var wl := Label.new()
		wl.text = " / ".join(_gun_names(m))
		wl.add_theme_font_size_override("font_size", 8)
		wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		wl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		wl.custom_minimum_size.y = 28.0  # two lines for every mech: a wrapped loadout lifted its name above the others
		col.add_child(wl)

## The short names of the weapons a display mech carries (the catalog's).
func _gun_names(m: Node) -> Array:
	var names: Array = []
	for w in m.get_weapons():
		var p := String(w.scene_file_path)
		var nm := p.get_file().get_basename()
		for e in _Lobby.WEAPON_CATALOG:
			if e["path"] == p:
				nm = e["name"]
		names.append(nm)
	return names

const _Lobby := preload("res://scripts/Lobby.gd")

## A card's 3D view; returns the short names of the weapons the mech carries.
func _mini_bay(card: Node, md: Resource, weapon_paths: Array) -> Array:
	# T529: rendered at the window's real pixels (was a fixed 2x: smoothed up past a 1280x720 window), shown
	# by a nearest-filtered TextureRect (a VBoxContainer card ignores a container's scale)
	var box := TextureRect.new()
	box.custom_minimum_size = Vector2(CARD_PX)
	box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	box.stretch_mode = TextureRect.STRETCH_SCALE
	box.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	box.add_child(vp)
	card.add_child(box)  # in the tree first: the mech's _ready (torso, hardpoints) runs on add
	vp.size = Vector2i((Vector2(CARD_PX) * MechVisuals.ui_px_scale(box)).round())
	box.texture = vp.get_texture()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#1c212b")  # a touch lighter than the hangar: dark guns read
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.65)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45.0, 30.0, 0.0)
	vp.add_child(sun)
	var m: Node3D = md.scene.instantiate()
	m.scale = Vector3.ONE * md.body_scale
	MechVisuals.apply(m, md.display_name)
	m.rotation_degrees.y = 215.0  # the hangar lineup's 3/4 view (Hangar.LINEUP_YAW)
	# T641: disabled before it enters the card's own world, the prop never joins physics (CollisionObject3D
	# DISABLE_MODE_REMOVE) -- Jolt builds a ~34 MB physics system for any world a body joins: +138 MB for 5 cards
	m.process_mode = Node.PROCESS_MODE_DISABLED
	vp.add_child(m)
	m.set_physics_process(false)
	m.remove_from_group("mechs")  # a display prop, not a combatant
	MechVisuals.arm_display(m, md, weapon_paths)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 4.2 * maxf(1.0, md.body_scale)
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 2.6, 8.0) * maxf(1.0, md.body_scale), Vector3(0.0, 1.5 * md.body_scale, 0.0))
	cam.current = true  # not the mech's own chase camera
	return _gun_names(m)

# T773 (user 2026-12-15: "Frozen should get a blue hud overlay at high levels of freeze." + "Like the damaged tint,
# but blue."): DamageFlash's twin in ice blue, from FROST_OVERLAY_FROM up to the damage tint's TINT_A frozen solid
const FROST_OVERLAY_FROM := 0.5
var _frost_tint: ColorRect

func _frost_overlay(lv: float) -> void:
	var k := clampf((lv - FROST_OVERLAY_FROM) / (1.0 - FROST_OVERLAY_FROM), 0.0, 1.0)
	if _frost_tint == null:
		if k <= 0.0:
			return
		_frost_tint = damage_flash.duplicate() as ColorRect
		_frost_tint.name = "FrostTint"
		_frost_tint.color = Color(0.35, 0.7, 1.0)
		damage_flash.add_sibling(_frost_tint)
	_frost_tint.modulate.a = k * TINT_A

func hide_squad_picker_mp() -> void:
	if _squad_picker != null and is_instance_valid(_squad_picker):
		_squad_picker.queue_free()
	_squad_picker = null
	_pointer_screens_changed()

func switch_player_mech(new_mech: Node) -> void:
	_player_mech = new_mech
	_original_player_mech = new_mech
	weapon_hud.setup(new_mech)

func _process(delta: float) -> void:
	_since_hit += delta
	if _streaming and _since_hit < STREAM_GAP:
		_damage_alpha = move_toward(_damage_alpha, TINT_A, delta * 2.0)  # ease into the steady tint
	elif _damage_alpha > 0.0:
		_damage_alpha = move_toward(_damage_alpha, 0.0, delta * 2.0)
	damage_flash.modulate.a = _damage_alpha
	if is_instance_valid(_player_mech):
		var lp: float = _player_mech.get("lock_progress") if "lock_progress" in _player_mech else 0.0
		crosshair.set_lock_progress(lp)
		_update_eligible_indicator()
		var pct: float = _player_mech.health / _player_mech.max_health
		health_bar_fg.offset_right = health_bar_fg.offset_left + 162.0 * pct
		var es: Node = _player_mech.get_node_or_null("EnergyShield")
		if es != null and es.get("_active"):
			var spct: float = es.shield_hp / es.max_shield_hp
			shield_bar_fg.offset_right = shield_bar_fg.offset_left + 162.0 * spct
			shield_bar_bg.visible = true
			shield_bar_fg.visible = true
		else:
			shield_bar_bg.visible = false
			shield_bar_fg.visible = false

	if _spectate_label != null:  # our own death's ride up with the canister comes first
		_spectate_label.visible = _spectating and (arena == null or float(arena.get("_ride_left")) <= 0.0)
	if _clock_label != null and _match != null:
		var left := ceili(maxf(0.0, float(_match.get("time_limit")) - float(_match.get("elapsed"))))
		_clock_label.text = "%d:%02d" % [left / 60, left % 60]
	if _match != null:
		var scores: Array = _match.get("scores")
		var s_limit: int = _match.get("score_limit") if "score_limit" in _match else 1000
		for s in _score_bars.size():
			var entry: Dictionary = _score_bars[s]
			var pct: float = clampf(float(scores[int(entry["team"])]) / float(s_limit), 0.0, 1.0)
			var fg: ColorRect = entry.fg
			if s == 0:  # ours: the left edge stays; the enemy's (T628): the right edge stays
				fg.offset_left  = entry.left
				fg.offset_right = entry.left + entry.max_w * pct
			else:
				fg.offset_right = entry.right
				fg.offset_left  = entry.right - entry.max_w * pct

	for l in [_toast, _tracer_label]:  # not half under the orbital strike's map
		if is_instance_valid(l):
			l.visible = not is_instance_valid(_orbital_banner)
	_update_ability_label()
	_update_bog_status()
	_update_boost_status()
	_update_bot_bar()
	_update_beacon_bars()
	_update_team_counts()

# T256 + T274 (user 2026-11-05: "make the only rangefinder be always-active, and only show
# distance to an enemy that's in the targeting reticle. So no range shown looking at a wall,
# unless there's an enemy behind it"): distance from our mech to the locked / lock-eligible
# enemy (the soft-lock box: the crosshair ray or the acquisition cone, no line of sight
# needed), beside the reticle; hidden when there is none. No raycast of its own any more
# (B108's _physics_process placement kept anyway).
var rangefinder: Label = null

func _physics_process(_delta: float) -> void:
	_update_rangefinder()

func _update_rangefinder() -> void:
	if rangefinder == null:
		rangefinder = Label.new()
		rangefinder.name = "Rangefinder"
		rangefinder.add_theme_font_size_override("font_size", 9)
		rangefinder.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0, 0.85))
		rangefinder.add_theme_constant_override("outline_size", 2)
		rangefinder.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		rangefinder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(rangefinder)
	var target: Node3D = null
	if is_instance_valid(_player_mech) and crosshair.visible and not _player_mech.get("is_dead"):
		var locked = _player_mech.get("locked_target")
		target = locked if is_instance_valid(locked) else _player_mech.get("lock_eligible_target")
	if not is_instance_valid(target):
		rangefinder.visible = false
		return
	rangefinder.text = "%d m" % roundi(target.global_position.distance_to((_player_mech as Node3D).global_position))
	rangefinder.position = get_viewport().get_visible_rect().size * 0.5 + Vector2(10, 5)
	rangefinder.visible = true

# T284 (HUMAN_FOUND 2026-11-05: "Bogged down status effect should have a HUD icon and
# slowdown % listed. This should go under the minimap"): while terrain slows our mech (swamp
# wading, Mech.terrain_speed < 1) a small water icon + "BOGGED -N%" sits under the minimap.
var bog_status: Control = null

class BogIcon extends Control:  # three wavy water lines
	func _draw() -> void:
		for k in 3:
			var pts := PackedVector2Array()
			for x in 9:
				pts.append(Vector2(x * 1.25, 2.5 + k * 3.0 + sin(x * 1.6) * 0.9))
			draw_polyline(pts, Color(0.55, 0.75, 0.45, 0.95), 1.0, true)

func _update_bog_status() -> void:
	if bog_status == null:
		bog_status = HBoxContainer.new()
		bog_status.name = "BogStatus"
		bog_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bog_status.add_theme_constant_override("separation", 3)
		var icon := BogIcon.new()
		icon.name = "BogIcon"
		icon.custom_minimum_size = Vector2(11, 10)
		bog_status.add_child(icon)
		var lbl := Label.new()
		lbl.name = "BogLabel"
		lbl.add_theme_font_size_override("font_size", 9)
		lbl.add_theme_color_override("font_color", Color(0.75, 0.9, 0.6))
		lbl.add_theme_constant_override("outline_size", 2)
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		bog_status.add_child(lbl)
		add_child(bog_status)
	var slow := 0.0
	if is_instance_valid(_player_mech) and not _player_mech.get("is_dead"):
		slow = 1.0 - float(_player_mech.get("terrain_speed"))
	var pct := roundi(slow * 100.0)
	if pct <= 0 or minimap == null or not minimap.visible:
		bog_status.visible = false
		return
	(bog_status.get_node("BogLabel") as Label).text = "BOGGED -%d%%" % pct
	var r := minimap.get_global_rect()
	bog_status.position = Vector2(r.position.x, r.end.y + 3.0)
	bog_status.visible = true

# T371 (HUMAN_FOUND 2026-11-09: "powerups with an ongoing effect get a HUD indicator like bogged
# down"): each running boost (T264 pickups) gets a line under the minimap -- under BOGGED when
# that shows -- in the pickup's color, with its effect and the seconds left.
const _PickupScript := preload("res://scripts/Pickup.gd")
var boost_status: VBoxContainer = null

func _update_boost_status() -> void:
	if boost_status == null:
		boost_status = VBoxContainer.new()
		boost_status.name = "BoostStatus"
		boost_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
		boost_status.add_theme_constant_override("separation", 0)
		for kind in ["damage", "speed"]:
			var lbl := Label.new()
			lbl.name = "Boost_" + kind
			lbl.add_theme_font_size_override("font_size", 9)
			lbl.add_theme_color_override("font_color", _PickupScript.COLORS[kind])
			lbl.add_theme_constant_override("outline_size", 2)
			lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
			boost_status.add_child(lbl)
		var st := Label.new()  # T478: slowed and weakened while slow_s runs (T680: AVALANCHE, says FROZEN)
		st.name = "Stomped"
		st.add_theme_font_size_override("font_size", 9)
		st.add_theme_color_override("font_color", Color(1.0, 0.55, 0.15))
		st.add_theme_constant_override("outline_size", 2)
		st.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		boost_status.add_child(st)
		var fr := Label.new()  # T664: a frost beam's slow, while frost_s runs
		fr.name = "Frosted"
		fr.add_theme_font_size_override("font_size", 9)
		fr.add_theme_color_override("font_color", VFX.FROST_FLECK_COLOR)
		fr.add_theme_constant_override("outline_size", 2)
		fr.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		boost_status.add_child(fr)
		add_child(boost_status)
	var alive: bool = is_instance_valid(_player_mech) and not _player_mech.get("is_dead")
	var any := false
	for kind in ["damage", "speed"]:
		var secs: float = float(_player_mech.get(kind + "_boost_s")) if alive else 0.0
		var lbl := boost_status.get_node("Boost_" + kind) as Label
		lbl.visible = secs > 0.0
		lbl.text = "%s  %ds" % [_PickupScript.LABELS[kind], ceili(secs)]
		any = any or lbl.visible
	var stomped: float = float(_player_mech.get("slow_s")) if alive and "slow_s" in _player_mech else 0.0
	var st := boost_status.get_node("Stomped") as Label
	st.visible = stomped > 0.0
	st.text = "FROZEN -%d%% DMG %ds" % [roundi((1.0 - Mech.STOMP_WEAKEN_K) * 100.0), ceili(stomped)]  # fits the minimap's width
	any = any or st.visible
	var fr := boost_status.get_node("Frosted") as Label
	fr.visible = alive and "frost_lv" in _player_mech and float(_player_mech.get("frost_lv")) > 0.0
	if fr.visible:  # T682: as deep as the frost is
		fr.text = "FROSTED -%d%% SPEED" % maxi(1, roundi((1.0 - Mech.FROST_SLOW_K) * float(_player_mech.get("frost_lv")) * 100.0))
	any = any or fr.visible
	_frost_overlay(float(_player_mech.get("frost_lv")) if fr.visible else 0.0)
	if not any or minimap == null or not minimap.visible:
		boost_status.visible = false
		return
	var r := minimap.get_global_rect()
	var y := r.end.y + 3.0
	if bog_status != null and bog_status.visible:
		y = bog_status.get_global_rect().end.y + 1.0
	boost_status.position = Vector2(r.position.x, y)
	boost_status.reset_size()
	boost_status.visible = true

const ELIGIBLE_HALF := 9.5
const _Elig := preload("res://scripts/EligibleIndicator.gd")  # T408: its colors

func _update_eligible_indicator() -> void:
	var target: Node3D = _player_mech.get("lock_eligible_target") if "lock_eligible_target" in _player_mech else null
	if target == null or not is_instance_valid(target):
		eligible_indicator.visible = false
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null or not camera.is_position_in_frustum(target.global_position):
		eligible_indicator.visible = false
		return
	var aim: Vector3 = target.call("center_mass") if target.has_method("center_mass") else target.global_position + BOT_BAR_HEAD_OFFSET * 0.20
	var screen_pos := camera.unproject_position(aim)  # T319: center mass, not a fixed height
	eligible_indicator.position = screen_pos - Vector2(ELIGIBLE_HALF, ELIGIBLE_HALF)
	eligible_indicator.size = Vector2(ELIGIBLE_HALF * 2.0, ELIGIBLE_HALF * 2.0)
	# T408: gray when the target is beyond every equipped weapon's reach
	var reach: float = float(_player_mech.call("weapon_range")) if _player_mech.has_method("weapon_range") else INF
	var in_range: bool = _player_mech.global_position.distance_to(target.global_position) <= reach
	eligible_indicator.set("color", _Elig.SQ_COLOR if in_range else _Elig.OUT_OF_RANGE)
	eligible_indicator.visible = true
	eligible_indicator.queue_redraw()

func _update_ability_label() -> void:
	if _player_mech == null:
		ability_label.visible = false
		return
	var cooldowns: Dictionary = _player_mech.get("_ability_cooldowns") if "_ability_cooldowns" in _player_mech else {}
	var active_timers: Dictionary = _player_mech.get("_ability_active_timers") if "_ability_active_timers" in _player_mech else {}
	var abilities: Array = _player_mech.get("_abilities") if "_abilities" in _player_mech else []
	var actives: Array = abilities.filter(func(a): return a.trigger == 0)
	if actives.is_empty():
		ability_label.visible = false
		return
	var ability = actives[0]
	var key: String = ability.effect_key
	var remaining_active: float = active_timers.get(key, 0.0)
	var cd: float = cooldowns.get(key, 0.0)
	var charges: Array = (_player_mech.get("_ability_charges") as Dictionary).get(key, []) if "_ability_charges" in _player_mech else []
	if key == "charge":  # T473: a toggle with no recharge -- on or ready
		ability_label.text = "SPACE: %s  %s" % [ability.ability_name, "ON" if _player_mech.call("charging") else "READY"]
	elif key == "anchor":  # T703: a toggle -- planted / freeing in n s / locked for n s after a press / ready
		var st := "READY"
		if remaining_active > 0.0:
			st = "FREEING %.1fs" % remaining_active
		elif bool(_player_mech.get("anchored")):
			st = "ON" + ("  LOCKED %.1fs" % cd if cd > 0.0 else "")
		elif cd > 0.0:
			st = "LOCKED %.1fs" % cd
		ability_label.text = "SPACE: %s  %s" % [ability.ability_name, st]
	elif not charges.is_empty() and cd <= 0.0:  # T454: how many of its charges are ready
		ability_label.text = "SPACE: %s  READY %d/%d" % [ability.ability_name, int(charges[0]), int(charges[2])]
		if int(charges[0]) < int(charges[2]) and float(charges[1]) > 0.0:  # T689 (user): the spent one's recharge
			ability_label.text += "  +1 IN %.1fs" % float(charges[1])
	elif remaining_active > 0.0:
		ability_label.text = "SPACE: %s  %.1fs" % [ability.ability_name, remaining_active]
	elif cd > 0.0:
		ability_label.text = "SPACE: %s  RECHARGING %.1fs" % [ability.ability_name, cd]
	else:
		ability_label.text = "SPACE: %s  READY" % ability.ability_name
	ability_label.visible = true

func _update_beacon_bars() -> void:
	for i in _beacons.size():
		if i >= _beacon_dots.size():
			break
		var beacon: Node = _beacons[i]
		var dot: Control = _beacon_dots[i]
		if not is_instance_valid(beacon) or not is_instance_valid(dot):
			continue
		dot.set("state",    beacon.get("state")             if "state"             in beacon else 0)
		dot.set("progress", beacon.get("_capture_progress") if "_capture_progress" in beacon else 0.0)
		dot.set("cap_team", beacon.get("_capturing_team")   if "_capturing_team"   in beacon else -1)
		dot.queue_redraw()

# T325: the callsign (roster "name") over each health bar, shown with it.
func _clear_name_tags() -> void:
	for t in _name_tags:
		if is_instance_valid(t):
			t.queue_free()
	_name_tags.clear()

func _update_name_tags() -> void:
	var mechs: Array = _bot_mechs + _ally_mechs
	var bgs: Array = _bot_bg_bars + _ally_bg_bars
	while _name_tags.size() < mechs.size():
		var tag := Label.new()
		tag.add_theme_font_size_override("font_size", 7)
		tag.add_theme_constant_override("outline_size", 2)
		tag.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.visible = false
		add_child(tag)
		_name_tags.append(tag)
	var roster: Array = Game.mp_active_match["roster"]
	var was: Array = _name_tags.map(func(t: Label) -> bool: return t.visible)
	for i in mechs.size():
		var tag: Label = _name_tags[i]
		var bg: ColorRect = bgs[i]
		tag.visible = bg.visible
		if not tag.visible:
			continue
		if tag.text == "":
			var ri: int = int(mechs[i].get("roster_idx"))
			tag.text = str(roster[ri].get("name", "")) if ri >= 0 and ri < roster.size() else ""
		tag.offset_left = bg.offset_left - 50.0
		tag.offset_right = bg.offset_right + 50.0
		tag.offset_top = bg.offset_top - 11.0
		tag.offset_bottom = bg.offset_top - 1.0
	_thin_name_tags(mechs, was)

## Bunched-up mechs' names printed over each other: the one aimed at, then the nearest, keeps its name; one that would
## touch a name already up is left out (its bar stays). `was`: up last frame -- those come a little before the rest and
## need less room, so names don't blink as mechs shift about.
const TAG_KEEP := 0.8  # its distance counts this much
const TAG_ROOM := 4.0  # px a name needs beside it to come back

func _thin_name_tags(mechs: Array, was: Array) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var aimed = null
	if is_instance_valid(_player_mech):
		aimed = _player_mech.get("locked_target")
		if not is_instance_valid(aimed):
			aimed = _player_mech.get("lock_eligible_target")
	var order: Array = []  # [distance, index]
	for i in mechs.size():
		if _name_tags[i].visible:
			var d := 0.0 if mechs[i] == aimed else cam.global_position.distance_to(mechs[i].global_position)
			order.append([d * (TAG_KEEP if was[i] else 1.0), i])
	order.sort_custom(func(a, b): return a[0] < b[0])
	var up: Array[Rect2] = []
	for o in order:
		var tag: Label = _name_tags[o[1]]
		var w := tag.get_minimum_size().x
		var r := Rect2((tag.offset_left + tag.offset_right - w) * 0.5, tag.offset_top, w, tag.offset_bottom - tag.offset_top)
		var room := r if was[o[1]] else r.grow_individual(TAG_ROOM, 0.0, TAG_ROOM, 0.0)
		tag.visible = not up.any(func(u: Rect2) -> bool: return u.intersects(room))
		if tag.visible:
			up.append(r)

# T373 (HUMAN_FOUND 2026-11-09: "energy shield health visible to every peer: a blue bar under the
# health bar"): a mech with an energy shield gets a thin blue bar right under its over-head health
# bar, as long as the shield's pool (empty = just the dark track). Clients have the pool from
# Mech._sync_shield; the regen runs on every peer.
const SHIELD_BAR_H := 2.0
const SHIELD_COLOR := Color(0.3, 0.7, 1.0)
var _shield_bars: Array = []  # [track, fill] per mech, parallel to _bot_mechs + _ally_mechs

func _update_shield_bars() -> void:
	var mechs: Array = _bot_mechs + _ally_mechs
	var bgs: Array = _bot_bg_bars + _ally_bg_bars
	while _shield_bars.size() < mechs.size():
		var pair: Array = []
		for c in [Color(0.0, 0.0, 0.0, 0.85), SHIELD_COLOR]:
			var r := ColorRect.new()
			r.name = "ShieldBar" if c == SHIELD_COLOR else "ShieldTrack"
			r.color = c
			r.mouse_filter = Control.MOUSE_FILTER_IGNORE
			r.visible = false
			add_child(r)
			pair.append(r)
		_shield_bars.append(pair)
	for i in _shield_bars.size():
		var track: ColorRect = _shield_bars[i][0]
		var fill: ColorRect = _shield_bars[i][1]
		var m: Node = mechs[i] if i < mechs.size() else null
		var es: Node = m.get_node_or_null("EnergyShield") if m != null and is_instance_valid(m) else null
		var bg: ColorRect = bgs[i] if i < bgs.size() else null
		var on: bool = es != null and bool(es.get("_active")) and bg != null and bg.visible
		track.visible = on
		fill.visible = on and float(es.shield_hp) > 0.0
		if not on:
			continue
		track.offset_left = bg.offset_left
		track.offset_right = bg.offset_right
		track.offset_top = bg.offset_bottom
		track.offset_bottom = bg.offset_bottom + SHIELD_BAR_H
		fill.offset_left = bg.offset_left
		fill.offset_right = bg.offset_left + (bg.offset_right - bg.offset_left) * clampf(float(es.shield_hp) / float(es.max_shield_hp), 0.0, 1.0)
		fill.offset_top = track.offset_top
		fill.offset_bottom = track.offset_bottom

func _update_bot_bar() -> void:
	_update_bot_bar_impl()
	_update_name_tags()
	_update_shield_bars()
	_update_feed(get_process_delta_time())

# T324 (HUMAN_FOUND 2026-11-05 late: "Top left of HUD, under the ability marker, should have a
# readout, small text, listing kills and chat. Chat as a stub; kills very simple. Should take up
# very little space and not be distracting"): FEED_LINES newest lines, each gone after FEED_LIFE_S.
const _ALLY_HEX := "7fb8ff"
const _ENEMY_HEX := "ff7f6e"

func add_kill(killer: String, killer_ally: bool, victim: String, victim_ally: bool) -> void:
	var v := "[color=#%s]%s[/color]" % [_ALLY_HEX if victim_ally else _ENEMY_HEX, _bb(victim)]
	if killer == "":
		_feed_add("%s [color=#aaaaaa]destroyed[/color]" % v)
	else:
		_feed_add("[color=#%s]%s[/color] [color=#aaaaaa]>[/color] %s" % [
			_ALLY_HEX if killer_ally else _ENEMY_HEX, _bb(killer), v])

# player names and chat are other players' text: no bbcode tags from them
static func _bb(t: String) -> String:
	return t.replace("[", "[lb]")

## T351 (HUMAN_FOUND 2026-11-08: "Some kind of indicator when picking up drops, including their
## effect"): a short line above the weapon panel, in the pickup's color, fading out.
const TOAST_S := 2.2
var _toast: Label = null
var _toast_tw: Tween = null

func pickup_toast(text: String, color: Color) -> void:
	if _toast == null or not is_instance_valid(_toast):
		_toast = Label.new()
		_toast.name = "PickupToast"
		_toast.add_theme_font_size_override("font_size", 16)
		_toast.add_theme_constant_override("outline_size", 4)
		_toast.add_theme_color_override("font_outline_color", Color.BLACK)
		_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_toast.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_toast.offset_top = -120.0
		_toast.offset_bottom = -96.0
		_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_toast)
	_beside_mech(_toast)
	_toast.text = text
	_toast.offset_top = -120.0  # a longer one before it grew it upward
	_toast.add_theme_color_override("font_color", color.lightened(0.35) if color.get_luminance() < 0.5 else color)  # DAMAGE's red
	_toast.modulate.a = 1.0
	if _toast_tw != null:
		_toast_tw.kill()  # the last one's fade would take this one with it
	_toast_tw = _toast.create_tween()
	_toast_tw.tween_interval(TOAST_S * 0.6)
	_toast_tw.tween_property(_toast, "modulate:a", 0.0, TOAST_S * 0.4)

func _feed_add(line: String) -> void:
	_feed_lines.append([line, 0.0])
	while _feed_lines.size() > FEED_LINES:
		_feed_lines.pop_front()
	_redraw_feed()

func _update_feed(delta: float) -> void:
	if _feed_lines.is_empty():
		return
	for e in _feed_lines:
		e[1] += delta
	var n := _feed_lines.size()
	_feed_lines = _feed_lines.filter(func(e): return e[1] < FEED_LIFE_S)
	if _feed_lines.size() != n:
		_redraw_feed()

func _redraw_feed() -> void:
	if _feed == null:
		_feed = RichTextLabel.new()
		_feed.name = "KillFeed"
		_feed.bbcode_enabled = true
		_feed.scroll_active = false
		_feed.fit_content = true
		_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_feed.add_theme_font_size_override("normal_font_size", 9)
		_feed.position = Vector2(16, 64)  # under the ability marker (AbilityLabel 44..62)
		_feed.size = Vector2(230, 0)
		add_child(_feed)
	_feed.text = "\n".join(_feed_lines.map(func(e): return e[0]))
	_feed.visible = not _feed_lines.is_empty()

# T370 (HUMAN_FOUND 2026-11-09: health bars and name tags "crunched into" the targeting reticle):
# the bar rides BOT_BAR_HEAD_OFFSET over the feet, which at range projects inside the reticle box
# (ELIGIBLE_HALF around center mass). Keep it RETICLE_GAP px above that box; the tag sits above it.
const RETICLE_GAP := 2.0

func _bar_top(m: Node, camera: Camera3D, head: Vector2) -> float:
	var top := head.y - BOT_BAR_HEIGHT * 0.5
	if m.has_method("center_mass"):
		var cm := camera.unproject_position(m.call("center_mass"))
		top = minf(top, cm.y - ELIGIBLE_HALF - RETICLE_GAP - BOT_BAR_HEIGHT)
	return top

func _update_bot_bar_impl() -> void:
	var camera := get_viewport().get_camera_3d()
	for i in _bot_mechs.size():
		var m: Node = _bot_mechs[i]
		var fg: ColorRect = _bot_health_bars[i]
		var bg: ColorRect = _bot_bg_bars[i]
		if m == null or not is_instance_valid(m) or not m.visible:
			fg.visible = false
			bg.visible = false
			continue
		if m.get("is_stealthy"):
			fg.visible = false
			bg.visible = false
			continue
		if camera == null:
			fg.visible = false
			bg.visible = false
			continue
		var world_pos: Vector3 = m.global_position + BOT_BAR_HEAD_OFFSET
		if not camera.is_position_in_frustum(world_pos):
			fg.visible = false
			bg.visible = false
			continue
		var screen_pos: Vector2 = camera.unproject_position(world_pos)
		var pct: float = m.health / m.max_health
		var left: float = screen_pos.x - BOT_BAR_FULL_WIDTH * 0.5
		var top: float  = _bar_top(m, camera, screen_pos)
		# Background always spans the full width.
		bg.offset_left   = left
		bg.offset_top    = top
		bg.offset_right  = left + BOT_BAR_FULL_WIDTH
		bg.offset_bottom = top + BOT_BAR_HEIGHT
		bg.visible = true
		# Foreground shrinks with health.
		fg.offset_left   = left
		fg.offset_top    = top
		fg.offset_right  = left + BOT_BAR_FULL_WIDTH * pct
		fg.offset_bottom = top + BOT_BAR_HEIGHT
		fg.visible = pct > 0.0
	for i in _ally_mechs.size():
		var m: Node = _ally_mechs[i]
		var fg: ColorRect = _ally_health_bars[i]
		var bg: ColorRect = _ally_bg_bars[i]
		if m == null or not is_instance_valid(m) or not m.visible:
			fg.visible = false
			bg.visible = false
			continue
		if camera == null:
			fg.visible = false
			bg.visible = false
			continue
		var world_pos: Vector3 = m.global_position + BOT_BAR_HEAD_OFFSET
		if not camera.is_position_in_frustum(world_pos):
			fg.visible = false
			bg.visible = false
			continue
		var screen_pos: Vector2 = camera.unproject_position(world_pos)
		var pct: float = m.health / m.max_health
		var left: float = screen_pos.x - BOT_BAR_FULL_WIDTH * 0.5
		var top: float  = _bar_top(m, camera, screen_pos)
		bg.offset_left   = left
		bg.offset_top    = top
		bg.offset_right  = left + BOT_BAR_FULL_WIDTH
		bg.offset_bottom = top + BOT_BAR_HEIGHT
		bg.visible = true
		fg.offset_left   = left
		fg.offset_top    = top
		fg.offset_right  = left + BOT_BAR_FULL_WIDTH * pct
		fg.offset_bottom = top + BOT_BAR_HEIGHT
		fg.visible = pct > 0.0

# T217: players, not mech objects -- the old count summed every mech a team had spawned
# (each respawn, and the first mech swapped out at the start pick, added one).
var arena: Node = null  # set by Arena._setup_hud

func _update_team_counts() -> void:
	if _team_count_labels.size() < 2 or arena == null:
		return
	var own: Vector2i = arena.team_counts(_player_team)
	var opp: Vector2i = arena.team_counts(1 - _player_team)
	_team_count_labels[0].text = "%d / %d" % [own.x, own.y]
	_team_count_labels[1].text = "%d / %d" % [opp.x, opp.y]
