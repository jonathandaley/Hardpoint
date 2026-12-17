extends Control

# T192: a saved local profile counts as signed in: returning pilots go straight to the hangar;
# a first run asks for a callsign (SignIn) first.
# T588 (user 2026-11-28: "Disable and archive the online server and everything related to it. Change
# 'Play as guest' to 'Play': it is now the only game mode."): PLAY is the only entry -- accounts
# (LOG IN / SIGN UP, T207 / T552 / T576) are archived at the tag online-archive.

# T789 (user 2026-12-16: "the title screen should have a video that plays if you leave it open for 7s, with the
# buttons still overlayed ... The video length should last as long as the title screen soundtrack." + picked: plays
# to the end, fades back to the still title, again after another 7 s; input doesn't stop it once playing): the
# elites' attract reel behind the logo and buttons, the theme restarted with it. T792: played live from recorded
# state (AttractReel, res://attract/*.reel -- tools/attract/record.sh), not a 66 MB video. GRAPHICS > CINEMATICS
# off: never.
const AttractReel := preload("res://scripts/attract/AttractReel.gd")
const IDLE_S := 7.0
const PREBUILD_AT_S := 2.0  # the first map builds while the title waits
const FADE_S := 1.0
const DIM := 0.36           # the reel a little darker: the white wordmark reads over snow
var _reel: AttractReel = null
var _dim: ColorRect
var _idle := 0.0
var _shown := -1.0          # s since the reel's first shot came up (-1: not on screen)

func _ready() -> void:
	Game.set_mouse_captured(false)
	SoundManager.play_music("theme")  # T719
	if bool(Game.settings.get("cinematics", true)) and AttractReel.available():
		_reel = AttractReel.new()
		_reel.name = "AttractReel"
		_reel.home = self
		add_child(_reel)
		_dim = ColorRect.new()
		_dim.name = "ReelDim"
		_dim.color = Color(0, 0, 0, 0)
		_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_dim)
		move_child(_dim, $Background.get_index() + 1)  # over the reel, under the logo and buttons
		var fr := TextureRect.new()
		fr.name = "ReelFreeze"  # a shot's last frame, fading off the next (one scene drawn at a time)
		fr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fr.stretch_mode = TextureRect.STRETCH_SCALE
		fr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fr.visible = false
		add_child(fr)
		_reel.freeze = fr
		_reel.started.connect(func() -> void: _shown = 0.0)
		_reel.ended.connect(_reel_done)

func _input(event: InputEvent) -> void:
	if _reel != null and not _reel.playing and (event is InputEventMouseMotion or event is InputEventKey or event is InputEventMouseButton):
		_idle = 0.0

func _process(delta: float) -> void:
	if _reel == null:
		return
	if not _reel.playing:
		_idle += delta
		if _idle >= PREBUILD_AT_S:
			_reel.prebuild_first()
		if _idle >= IDLE_S:
			_shown = -1.0
			_reel.play()
		return
	var a := 0.0
	if _shown >= 0.0:
		_shown += delta
		a = minf(clampf(_shown / FADE_S, 0.0, 1.0), clampf(_reel.remaining_s() / FADE_S, 0.0, 1.0))
		if _shown < delta * 1.5:
			SoundManager.restart_music()
	$Background.modulate.a = 1.0 - a
	_dim.color.a = DIM * a

func _reel_done() -> void:
	$Background.modulate.a = 1.0
	_dim.color.a = 0.0
	_shown = -1.0
	_idle = 0.0

func _leave() -> void:  # a button: the reel's arena goes first (it is the current scene while it plays)
	if _reel != null:
		_reel.stop()

func _on_play_pressed() -> void:
	_leave()
	# T581: a first run is offered the tutorial (its index has SKIP -> the callsign)
	get_tree().change_scene_to_file("res://scenes/ui/Hangar.tscn" if Game.has_profile else "res://scenes/ui/TutorialIndex.tscn")

func _on_tutorial_pressed() -> void:
	_leave()
	get_tree().change_scene_to_file("res://scenes/ui/TutorialIndex.tscn")
