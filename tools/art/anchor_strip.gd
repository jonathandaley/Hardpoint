extends Node3D
# T703 art review: Denali's toggle anchor as a frame strip, side on -- walking, the press (planted that tick), the
# crouch easing in (Mech's _anchor_pose at 4 / s to ANCHOR_CROUCH), held, then after the off press's 3 s wear-off
# rising again.
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --resolution 1280x720 \
#     res://tools/art/anchor_strip.tscn -- <out.png>
const TIMES := [-0.1, 0.05, 0.1, 0.15, 2.0, 5.0, 5.15]  # press at 0; off at 2, freed at 2 + ANCHOR_WEAR_S
const OFF_T := 2.0
func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.35, 0.38, 0.45)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 20)
	ground.mesh = pm
	add_child(ground)
	var md: Resource = load("res://resources/mechs/Denali.tres")
	var dt := 1.0 / 60.0
	for i in TIMES.size():
		var m: Node3D = md.scene.instantiate()
		m.scale = Vector3.ONE * md.body_scale
		MechVisuals.apply(m, md.display_name)
		m.position = Vector3((i - (TIMES.size() - 1) * 0.5) * 3.4, 0, 0)
		m.rotation_degrees.y = 270.0
		add_child(m)
		m.set_physics_process(false)
		m.configure_weapons(md.weapon_slots)
		var legs: Node = m.get("legs")
		var dir: Vector3 = -m.global_transform.basis.z
		var ap := 0.0
		var t := -0.8  # walking in
		var ti := float(TIMES[i])
		while t < ti - 0.0001:
			t += dt
			var planted := t >= 0.0 and t < OFF_T + Mech.ANCHOR_WEAR_S
			ap = move_toward(ap, Mech.ANCHOR_CROUCH if planted else 0.0, 4.0 * dt)
			var v: Vector3 = Vector3.ZERO if t >= 0.0 else dir * float(md.walk_speed) * 3.75
			legs.call("update_gait", v, m.global_transform.basis, 15.0, md.walk_speed, dt, false, Vector3(ap, 0, 0) if ap > 0.0 else Vector3.ZERO)
		var lbl := Label3D.new()
		lbl.text = "%.2f s  crouch %.2f" % [ti, ap]
		lbl.font_size = 64
		lbl.pixel_size = 0.005
		lbl.position = Vector3(m.position.x, 3.4, 0)
		add_child(lbl)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.6, 30.0)
	cam.fov = 40
	add_child(cam)
	cam.look_at(Vector3(0, 1.3, 0))
	cam.current = true
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	get_tree().quit(0)
