extends Node
# HUMAN_FOUND 2026-12-23 ("The background starfield is partially cutoff sometimes, it looks like it keeps its position so
# is starts more shifted every match."): stars everywhere on the screen, as many as designed, however long the game has
# run -- also on a card whose sin() drops the whole turns first (AMD: x / 2 pi, then the fraction, in 32-bit floats),
# which is written into the shader here since the test machine's own sin() is exact. TIME is a uniform instead.

const W := 640
const H := 360
const COLS := 8
const ROWS := 6

func _ready() -> void:
	var code := (load("res://shaders/starfield.gdshader") as Shader).code
	code = code.replace("TIME", "probe_time").replace("sin(", "amd_sin(")
	code = code.replace("shader_type canvas_item;", "shader_type canvas_item;\nuniform float probe_time;\n"
			+ "float amd_sin(float x) { return sin(6.2831853 * fract(x * 0.15915494)); }\n")
	var sh := Shader.new()
	sh.code = code
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var vp := SubViewport.new()
	vp.size = Vector2i(W, H)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var r := ColorRect.new()
	r.size = Vector2(W, H)
	r.material = mat
	vp.add_child(r)
	# three layers: 0.39 % + 0.45 % + 0.51 % of the pixels (as the first starfield drew on a card with an exact sin)
	var want := W * H * 0.0135
	var bad: Array = []
	for t: float in [0.0, 60.0, 300.0, 1800.0, 3599.0, 40000.0]:  # (the engine starts TIME over at 3600 s)
		mat.set_shader_parameter("probe_time", t)
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := vp.get_texture().get_image()
		if OS.has_environment("STARS_OUT"):
			img.save_png("%s_%d.png" % [OS.get_environment("STARS_OUT"), int(t)])
		var tiles := PackedInt32Array()
		tiles.resize(COLS * ROWS)
		var n := 0
		for y in H:
			for x in W:
				if img.get_pixel(x, y).g > 0.1:  # the sky itself stays under 0.02
					n += 1
					tiles[y * ROWS / H * COLS + x * COLS / W] += 1
		var lo: int = Array(tiles).min()
		var hi: int = Array(tiles).max()
		print("[probe] at %d s: %d stars (want ~%d), %d-%d a screen tile" % [int(t), n, roundi(want), lo, hi])
		if absf(n - want) > want * 0.15 or lo < want / tiles.size() * 0.5 or hi > want / tiles.size() * 1.6:
			bad.append("%d s: %d stars, %d-%d a tile (want ~%d, ~%d a tile)" % [int(t), n, lo, hi, roundi(want), roundi(want / tiles.size())])
	if not bad.is_empty():
		push_error("[probe] render_starfield FAIL: " + "; ".join(bad))
	print("[probe] render_starfield done")
	get_tree().quit(1 if not bad.is_empty() else 0)
