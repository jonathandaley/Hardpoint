extends CanvasLayer
## T752 (user 2026-12-14: "There's currently no smooth transition from lobby to match, so anything that takes a bit
## should have a loading bar."): a full-screen starfield with a bar, on top of everything, from the lobby / hangar
## until the match is ready to look at. Game.load_arena drives the first part (threaded loads of the arena, map and
## squads' scenes, then the arena build); the arena hands over the rest (hold_until: the bots' nav bake), and the
## screen goes after two drawn frames (shader compiles land behind it). Blocks the mouse and the keys while up.

var _bar: ProgressBar
var _step: Label
var _until: Callable
var _until_t := 0.0
var _frames_left := -1
const HOLD_MAX_S := 15.0  # never stuck behind a bake that doesn't finish
const LIFE_MAX_S := 60.0  # nor behind a load whose arena never arrived (a match aborted mid-load)
var _life := 0.0
var _holding := false
var _stars: Control
var _box: Control
var _frigate: Node = null
var outro := DisplayServer.get_name() != "headless"  # T788: the zoom + door (tests skip the extra second; a probe sets it)
var _outro_t := -1.0

func _init() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	name = "LoadingScreen"

func _ready() -> void:
	var stars := ColorRect.new()
	stars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stars.material = ShaderMaterial.new()
	(stars.material as ShaderMaterial).shader = preload("res://shaders/starfield.gdshader")
	stars.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(stars)
	get_viewport().gui_release_focus()
	_stars = stars
	if bool(Game.settings.get("cinematics", true)):  # T753: the frigate cruising past, behind the bar
		_frigate = load("res://scripts/FrigateView.gd").new("fly")
		stars.add_child(_frigate)
	var box := VBoxContainer.new()
	_box = box
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	box.offset_left = -150.0
	box.offset_right = 150.0
	box.offset_top = -80.0
	box.offset_bottom = -20.0
	box.add_theme_constant_override("separation", 6)
	stars.add_child(box)
	var title := Label.new()
	title.text = "LOADING"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	box.add_child(title)
	_bar = ProgressBar.new()
	_bar.name = "Bar"
	_bar.custom_minimum_size = Vector2(300, 12)
	_bar.max_value = 1.0
	_bar.step = 0.0
	_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.85, 0.2)  # the spawn banner's yellow
	_bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.12, 0.12, 0.18)
	_bar.add_theme_stylebox_override("background", bg)
	box.add_child(_bar)
	_step = Label.new()
	_step.name = "Step"
	_step.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_step.add_theme_font_size_override("font_size", 11)
	_step.modulate = Color(0.7, 0.75, 0.85)
	box.add_child(_step)

## The pressed PLAY kept the keyboard's focus behind this screen: ENTER or SPACE pressed it again and the load started over.
func _input(event: InputEvent) -> void:
	if not event is InputEventMouse and _stars.mouse_filter == Control.MOUSE_FILTER_STOP:
		get_viewport().set_input_as_handled()

func set_step(frac: float, text: String) -> void:
	_bar.value = maxf(_bar.value, clampf(frac, 0.0, 1.0))  # never runs backward
	_step.text = text

func progress() -> float:
	return _bar.value

## The arena is in: stay up until `until` is true (or HOLD_MAX_S), then two more drawn frames, then go.
func hold_until(until: Callable, text: String) -> void:
	_holding = true
	_until = until
	_until_t = 0.0
	set_step(0.8, text)

func _process(delta: float) -> void:
	_life += delta
	if _life > LIFE_MAX_S:
		queue_free()
		return
	if _outro_t >= 0.0:  # T788: zooming on the bay door; the screen fades out as it opens, onto the picker
		_outro_t += delta
		const FV := preload("res://scripts/FrigateView.gd")
		_stars.modulate.a = 1.0 - smoothstep(FV.ZOOM_S + FV.OPEN_S * 0.25, FV.ZOOM_S + FV.OPEN_S + 0.1, _outro_t)
		if _stars.modulate.a < 0.5:
			_stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if _stars.modulate.a <= 0.0:
			queue_free()
		return
	if _frames_left > 0:
		_frames_left -= 1
		if _frames_left == 0:
			queue_free()
		return
	if not _holding:
		return
	_until_t += delta
	set_step(minf(0.8 + _until_t * 0.05, 0.97), _step.text)
	if not _until.is_valid() or _until.call() or _until_t > HOLD_MAX_S:  # an invalid one: its arena is gone
		_holding = false
		_until = Callable()
		set_step(1.0, "")
		if _frigate != null and is_instance_valid(_frigate) and outro:
			_outro_t = 0.0
			_box.visible = false
			_frigate.call("zoom_in")
		else:
			_frames_left = 2
