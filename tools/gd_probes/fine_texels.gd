extends Node
# TEXTURE DETAIL probe: at CHUNKY every tile is the imported texture itself; at FINE / ULTRA it has 2x / 4x the
# texels, only colors the original has (nothing blended), and still draws nearest-filtered. Archived (T818): the game itself always plays CHUNKY,
# also for a save that holds ULTRA.
const FineTexels := preload("res://scripts/FineTexels.gd")
const TILES := {"res://assets/hardpoint/textures/eiger-armor.png": 12, "res://assets/hardpoint/textures/weapon-steel-armor.png": 22}

var _bad := 0
func _fail(msg: String) -> void:
	_bad += 1
	push_error("[probe] fine_texels: " + msg)

func _colors(img: Image) -> Dictionary:
	var out := {}
	for y in img.get_height():
		for x in img.get_width():
			out[img.get_pixel(x, y)] = true
	return out

func _ready() -> void:
	var was = Game.settings.get("texel_detail")
	if was != null or FineTexels.k() != 1:
		_fail("TEXTURE DETAIL is still a setting (%s)" % str(was))
	for path in TILES:
		var src := load(path) as Texture2D
		Game.settings["texel_detail"] = 1
		if FineTexels.tile(path) != src:
			_fail("CHUNKY doesn't use the imported tile (%s)" % path)
		var img := src.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGB8)
		var had := _colors(img)
		for n in [2, 4]:
			Game.settings["texel_detail"] = n
			var fine := FineTexels.tile(path).get_image()
			if fine.get_width() != int(TILES[path]) * n:
				_fail("%s at %dx is %d texels wide, not %d" % [path.get_file(), n, fine.get_width(), int(TILES[path]) * n])
			fine.clear_mipmaps()
			for c in _colors(fine):
				if not had.has(c):
					_fail("%s at %dx has a color the original lacks: %s" % [path.get_file(), n, str(c)])
					break
			var m: StandardMaterial3D = MechVisuals._mat_tex(path)
			if m.texture_filter != BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS:
				_fail("detail %d draws filtered" % n)
	Game.settings.erase("texel_detail")
	Game.save_settings()
	var cfg: ConfigFile = Game._open_cfg(Game._SETTINGS_PATH)  # a save from when it was a setting
	cfg.set_value("settings", "texel_detail", 4)
	Game._save_cfg(cfg, Game._SETTINGS_PATH)
	Game._load_settings()
	if FineTexels.k() != 1:
		_fail("an old save's ULTRA still plays")
	print("[probe] fine_texels: %s" % ("PASS" if _bad == 0 else "FAIL %d" % _bad))
	get_tree().quit(1 if _bad else 0)
