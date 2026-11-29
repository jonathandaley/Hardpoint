extends Node
# T175 probe: the title screen shows the logo lockup (design kit mark + Black Ops One
# wordmark). Guards the imports: a missing/stale .import leaves a blank texture (cf. B54).
# T192: icon + HARDPOINT only (no tagline). T588 (user 2026-11-28: "Change 'Play as guest' to 'Play': it is now
# the only game mode."): PLAY is the only way in, saved profile or not; no account buttons or note. T581: + TUTORIAL.

func _fail(msg: String) -> void:
	push_error("[probe] title_logo: " + msg)

func _ready() -> void:
	var t: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
	add_child(t)
	await get_tree().process_frame
	var mark := t.get_node_or_null("Logo/Mark") as TextureRect
	if mark == null or mark.texture == null:
		_fail("logo mark missing")
	elif mark.texture.get_size() != Vector2(64, 64):
		_fail("logo mark is %s, want 64x64 (svg/scale 0.5 of the 128 px kit SVG)" % mark.texture.get_size())
	for n in ["Logo/Wordmark/Name/Hard", "Logo/Wordmark/Name/Point"]:
		var lbl := t.get_node_or_null(n) as Label
		var f: Font = lbl.get_theme_font("font") if lbl != null else null
		var base: Font = f.base_font if f is FontVariation else f
		if base == null or not base.resource_path.ends_with("BlackOpsOne-Regular.ttf"):
			_fail("%s not in Black Ops One (%s)" % [n, base.resource_path if base != null else "none"])
	if t.find_child("Tagline", true, false) != null:
		_fail("tagline still on the title")
	for known in [false, true]:
		Game.has_profile = known
		var s: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
		add_child(s)
		await get_tree().process_frame
		var play := s.get_node_or_null("PlayButton") as Button
		if play == null or play.text != "PLAY":
			_fail("profile=%s: the play button reads '%s', want PLAY" % [known, play.text if play != null else "(none)"])
		var buttons := s.find_children("*", "Button", true, false)
		if buttons.size() != 2 or s.get_node_or_null("TutorialButton") == null:  # T581: + TUTORIAL
			_fail("profile=%s: %d buttons on the title, want PLAY + TUTORIAL" % [known, buttons.size()])
		for n in ["LoginButton", "SignupButton", "AccountsNote"]:
			if s.get_node_or_null(n) != null:
				_fail("%s is still on the title (accounts archived, T588)" % n)
		s.queue_free()
	print("[probe] title_logo done")
	get_tree().quit(0)
