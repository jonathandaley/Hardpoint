extends Node
# T717 probe (handoff s7: a quiet rate-limited hit tick and a reload-complete clunk, each with a
# Settings toggle): HUD.register_hit plays the impact thump "hit_impact" (T727; was a "hit_tick") once for a burst inside HIT_TICK_GAP_MS and
# again after it; a FIXED-magazine weapon's reload end emits reload_done, which the HUD turns into
# "reload_done"; both stay silent with their setting OFF; the settings survive save / load; both
# sounds start on their first sample (no leading silence).

func _fail(msg: String) -> void:
	push_error("[probe] feedback_sounds: " + msg)

var _played := {}

func _count(key: String) -> int:
	return int(_played.get(key, 0))

## Counted as SoundManager adds them (a 30 ms sound is gone again before the next frame on the dummy driver).
func _on_node_added(n: Node) -> void:
	if n is AudioStreamPlayer:
		_on_player.call_deferred(n)

func _on_player(n: AudioStreamPlayer) -> void:
	if is_instance_valid(n) and n.stream != null:
		var key := n.stream.resource_path.get_file().get_basename()
		_played[key] = _count(key) + 1

func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	var hud: Node = load("res://scenes/ui/HUD.tscn").instantiate()
	add_child(hud)
	await get_tree().process_frame
	# hit tick: a burst blends into one, the next after the gap plays again
	Game.settings["hit_sound"] = true
	hud.register_hit()
	hud.register_hit()
	hud.register_hit()
	await get_tree().process_frame
	if FileAccess.file_exists("res://audio/sfx/ui/hit_tick.wav"):
		_fail("the T717 hit tick file is still there (T727: the thump replaced it)")
	if _count("hit_impact") != 1:
		_fail("a 3-hit burst played %d ticks (want 1)" % _count("hit_impact"))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(hud.HIT_TICK_GAP_MS) + 15:
		await get_tree().process_frame
	hud.register_hit()
	await get_tree().process_frame
	if _count("hit_impact") != 2:
		_fail("a hit after the gap didn't tick (%d)" % _count("hit_impact"))
	Game.settings["hit_sound"] = false
	await get_tree().create_timer(0.1).timeout
	var before := _count("hit_impact")
	hud.register_hit()
	await get_tree().process_frame
	if _count("hit_impact") != before:
		_fail("HIT SOUND OFF still ticked")
	# reload: the weapon's reload end -> the HUD's clunk
	var w: Node = (load("res://scenes/weapons/PatienceHeavy.tscn") as PackedScene).instantiate()  # FIXED magazine, 3.5 s reload
	add_child(w)
	w.reload_done.connect(hud.register_reload)
	for on in [true, false]:
		Game.settings["reload_sound"] = on
		var had := _count("reload_done")
		w.ammo = 0
		w.call("_start_reload")
		var n := 0
		while w.call("is_reloading") and n < 400:
			await get_tree().physics_frame
			n += 1
		await get_tree().process_frame
		var played := _count("reload_done") - had
		if on and played != 1:
			_fail("reload end played %d clunks with RELOAD SOUND ON (after %d ticks)" % [played, n])
		if not on and played != 0:
			_fail("RELOAD SOUND OFF still clunked")
	# settings survive save / load
	Game.settings["hit_sound"] = false
	Game.settings["reload_sound"] = false
	Game.save_settings()
	Game.settings["hit_sound"] = true
	Game.settings["reload_sound"] = true
	Game.call("_load_settings")
	if Game.settings["hit_sound"] or Game.settings["reload_sound"]:
		_fail("the toggles didn't survive save / load")
	# no leading silence
	for p in ["res://audio/sfx/mech/reload_done.wav"]:
		var s := load(p) as AudioStreamWAV
		var d := s.data
		if d.size() < 8 or (d.decode_s16(2) == 0 and d.decode_s16(4) == 0):
			_fail("%s starts silent" % p.get_file())
	print("[probe] feedback_sounds done (ticks %d, clunk via reload_done)" % _count("hit_impact"))
	get_tree().quit(0)
