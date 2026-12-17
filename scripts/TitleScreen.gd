extends Control

# T192: a saved local profile counts as signed in: returning pilots go straight to the hangar;
# a first run asks for a callsign (SignIn) first.
# T588 (user 2026-11-28: "Disable and archive the online server and everything related to it. Change
# 'Play as guest' to 'Play': it is now the only game mode."): PLAY is the only entry -- accounts
# (LOG IN / SIGN UP, T207 / T552 / T576) are archived at the tag online-archive.

# T789 (user 2026-12-16: "the title screen should have a video that plays if you leave it open for 7s, with the
# buttons still overlayed ... The video length should last as long as the title screen soundtrack." + picked: plays
# to the end, fades back to the still title, again after another 7 s; input doesn't stop it once playing): the
# elites' attract reel (video/attract.ogv, recorded by tools/attract/record.sh) behind the logo and buttons, the theme
# restarted with it. GRAPHICS > CINEMATICS off: never.
const VIDEO := "res://video/attract.ogv"
const IDLE_S := 7.0
const FADE_S := 1.0
var _video: VideoStreamPlayer = null
var _idle := 0.0

func _ready() -> void:
	Game.set_mouse_captured(false)
	SoundManager.play_music("theme")  # T719
	if bool(Game.settings.get("cinematics", true)) and ResourceLoader.exists(VIDEO):
		_video = VideoStreamPlayer.new()
		_video.name = "AttractVideo"
		_video.stream = load(VIDEO)
		_video.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_video.expand = true
		_video.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST  # T791: sharp on screens past 720p, not smeared
		_video.volume = 0.0  # the theme is the sound
		_video.self_modulate = Color(0.62, 0.62, 0.68)  # dimmed a little: the white wordmark reads over snow
		_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_video.visible = false
		_video.finished.connect(_video_done)
		add_child(_video)
		move_child(_video, $Background.get_index() + 1)  # over the backdrop, under the logo and buttons

func _input(event: InputEvent) -> void:
	if _video != null and not _video.is_playing() and (event is InputEventMouseMotion or event is InputEventKey or event is InputEventMouseButton):
		_idle = 0.0

func _process(delta: float) -> void:
	if _video == null:
		return
	if not _video.is_playing():
		_idle += delta
		if _idle >= IDLE_S:
			_video.visible = true
			_video.modulate.a = 0.0
			_video.play()
			SoundManager.restart_music()
		return
	var len := _video.get_stream_length()
	var t := _video.stream_position
	_video.modulate.a = minf(clampf(t / FADE_S, 0.0, 1.0), clampf((len - t) / FADE_S, 0.0, 1.0) if len > 0.0 else 1.0)

func _video_done() -> void:
	_video.visible = false
	_idle = 0.0

func _on_play_pressed() -> void:
	# T581: a first run is offered the tutorial (its index has SKIP -> the callsign)
	get_tree().change_scene_to_file("res://scenes/ui/Hangar.tscn" if Game.has_profile else "res://scenes/ui/TutorialIndex.tscn")

func _on_tutorial_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/TutorialIndex.tscn")
