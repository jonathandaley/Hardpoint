extends Node3D
# T799 art review (user 2026-12-22: "Arc, laser, rime, are too similar visually. Make them more distinct." -- the
# mounted guns): the three heavy beam guns side by side, three-quarter view, close (laser, arc, rime left to right).
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --audio-driver Dummy --resolution 1280x720 res://tools/art/beam_guns.tscn -- <out.png>
const WeaponVisuals := preload("res://scripts/WeaponVisuals.gd")

func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.58, 0.64)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	add_child(sun)
	var fams := ["LaserCannon", "ArcWeapon", "FrostBeam"]
	for i in fams.size():
		var w: Node3D = load("res://scenes/weapons/%sHeavy.tscn" % fams[i]).instantiate()
		WeaponVisuals.apply(w)
		w.position = Vector3(i * 1.6 - 1.6, 0.0, 0.0)
		w.rotation_degrees.y = -130.0  # muzzle toward the camera's right, three-quarter
		add_child(w)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.4, 3.4)
	cam.fov = 45
	add_child(cam)
	cam.look_at(Vector3(0, 0.0, 0.0))
	cam.current = true
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	get_tree().quit(0)
