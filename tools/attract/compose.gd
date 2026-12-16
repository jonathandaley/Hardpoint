extends Control
## T789 pass 2: the shots director.gd saved, one after another, each next one fading in over the last XFADE_S of
## the one before; run under Movie Maker (record.sh: --write-movie video/attract.ogv --fixed-fps 30), it quits on the
## last frame.

const Director := preload("res://tools/attract/director.gd")
const DIR := "res://build/attract/frames"

var _a: TextureRect
var _b: TextureRect
var _lens: Array[float] = []
var _f := 0

func _ready() -> void:
	for st in Director.STAGES:
		for sh in st["shots"]:
			_lens.append(float(sh["len"]))
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	for i in 2:
		var r := TextureRect.new()
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_SCALE
		add_child(r)
		if i == 0:
			_a = r
		else:
			_b = r

func _tex(shot: int, frame: int) -> Texture2D:
	var path := ProjectSettings.globalize_path("%s/s%02d/f%04d.jpg" % [DIR, shot, frame])
	var img := Image.load_from_file(path) if FileAccess.file_exists(path) else null
	return ImageTexture.create_from_image(img) if img != null else null

func _process(_delta: float) -> void:
	var total := 0.0
	for l in _lens:
		total += l
	var t := _f / Director.FPS
	var cap := float(OS.get_environment("ATTRACT_SECONDS")) if OS.get_environment("ATTRACT_SECONDS") != "" else total  # (a quick try)
	if t >= minf(total, cap):
		get_tree().quit(0)
		return
	var start := 0.0
	var i := 0
	while i < _lens.size() - 1 and t >= start + _lens[i]:
		start += _lens[i]
		i += 1
	# under: the shot before, still running out its tail; over: this one, fading in over XFADE_S
	var into := t - start
	var fading := i > 0 and into < Director.XFADE_S
	_b.texture = _tex(i, int(into * Director.FPS))
	_b.modulate.a = smoothstep(0.0, Director.XFADE_S, into) if fading else 1.0
	_a.visible = fading
	if fading:
		_a.texture = _tex(i - 1, int((_lens[i - 1] + into) * Director.FPS))
	_f += 1
