extends Node
# T681 art review: hangar screens with the longest names in (Kanchenjunga, its AVALANCHE) -- every squad slot set
# to the mech, then the main squad page and a slot's detail page.
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --resolution 1280x720 res://tools/art/long_names.tscn -- <out_prefix> [mech]
func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var mech := "res://resources/mechs/%s.tres" % (args[1] if args.size() > 1 else "Kanchenjunga")
	var md: Resource = load(mech)
	Game.loadout["mech_def"] = md
	Game.loadout["squad"] = [mech, mech, mech, mech, mech]
	var h: Node = load("res://scenes/ui/Hangar.tscn").instantiate()
	add_child(h)
	for i in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(args[0] + "_squad.png")
	h.call("_show_detail_screen", 0)
	Game.loadout["mech_def"] = md
	h.call("_update_mech_panel")
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(args[0] + "_detail.png")
	# the mech list scrolled to this mech's row
	for b in h.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with(String(md.display_name).to_upper()) and (b as Button).is_visible_in_tree():
			var sc := b.get_parent()
			while sc != null and not (sc is ScrollContainer):
				sc = sc.get_parent()
			if sc != null:
				(sc as ScrollContainer).ensure_control_visible(b)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(args[0] + "_list.png")
	get_tree().quit(0)
