extends RefCounted
# ARCHIVED (T818, user 2026-12-30: "the finer textures can be archived, but disable that setting"): nothing sets
# Game.settings.texel_detail any more, so k() is 1 and every texture is as designed. To bring it back: a choice row in
# Settings + the key in Progression's defaults / load / save.
# Was GRAPHICS > TEXTURE DETAIL: the same chunky pixel textures with texels 2x / 4x smaller (Game.settings.texel_detail,
# 1 = as designed). User 2026-12-24: "not blurry is the goal, so just smaller sharp pixels instead of smoothing."
# Each small texel takes the color of a block near it in the original, so the palette and the large pattern stay
# and nothing is ever blended. Costs a few KB a texture and no draw calls; at 1 nothing here runs.

const SPREAD := 0.45  # how far (in original blocks, std dev) a small texel may borrow its color from

static var _tex := {}  # "path|k" -> ImageTexture

static func k() -> int:
	return int(Game.settings.get("texel_detail", 1))

## `img` (one pixel per block, tiling) at k() x the pixels. No mipmaps: the caller makes them.
static func refine(img: Image, seed: int = 1224) -> Image:
	var n := k()
	if n <= 1:
		return img
	var rng := RandomNumberGenerator.new()  # its own: the maps' layout streams stay untouched
	rng.seed = seed
	var w := img.get_width()
	var h := img.get_height()
	var out := Image.create(w * n, h * n, false, img.get_format())
	for y in h * n:
		for x in w * n:
			var sx := floori((x + 0.5) / n + rng.randfn(0.0, SPREAD))
			var sy := floori((y + 0.5) / n + rng.randfn(0.0, SPREAD))
			out.set_pixel(x, y, img.get_pixel(posmod(sx, w), posmod(sy, h)))
	return out

## `img` for drawings with lines in them (panels, windows, bricks), where refine() would fray the lines: same
## edges, and each flat area gets a fine three-step grain.
static func grain(img: Image, seed: int = 1224) -> Image:
	var n := k()
	if n <= 1:
		return img
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out := Image.create(img.get_width() * n, img.get_height() * n, false, img.get_format())
	for y in out.get_height():
		for x in out.get_width():
			var c := img.get_pixel(x / n, y / n)
			var s: float = [0.92, 1.0, 1.0, 1.06][rng.randi() % 4]
			out.set_pixel(x, y, Color(minf(c.r * s, 1.0), minf(c.g * s, 1.0), minf(c.b * s, 1.0)))
	return out

## A mech / weapon tile (a PNG of flat square blocks), refined. At 1 the imported texture itself.
static func tile(path: String) -> Texture2D:
	var src := load(path) as Texture2D
	if k() <= 1:
		return src
	var key := "%s|%d" % [path, k()]
	if not _tex.has(key):
		var img := src.get_image()
		if img.is_compressed():
			img.decompress()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGB8)
		var px := _block_px(img)
		img.resize(img.get_width() / px, img.get_height() / px, Image.INTERPOLATE_NEAREST)
		img = refine(img, path.hash())
		img.generate_mipmaps()
		_tex[key] = ImageTexture.create_from_image(img)
	return _tex[key]

## Side of the flat blocks the tile is painted in (mech plates 11 px, weapon steel 6): its commonest run of one color.
static func _block_px(img: Image) -> int:
	var runs := {}
	for y in range(0, img.get_height(), 5):
		var run := 1
		for x in range(1, img.get_width()):
			if img.get_pixel(x, y) == img.get_pixel(x - 1, y):
				run += 1
			else:
				runs[run] = int(runs.get(run, 0)) + 1
				run = 1
	var best := 1
	for r in runs:
		if int(runs[r]) > int(runs.get(best, 0)) and img.get_width() % int(r) == 0:
			best = r
	return best
