extends Node
# T717 probe (handoff s7: a reload-complete clunk with a Settings toggle): a FIXED-magazine weapon's reload end
# emits reload_done, which the HUD turns into "reload_done"; silent with RELOAD SOUND OFF; the setting survives
# save / load; the sound starts on its first sample. T743 (user: "Bullets should play no sound for your hits on the
# enemy, unless you're close enough to hear the impact"): HUD.register_hit plays nothing, and HIT SOUND is gone.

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
	# T743: a hit plays nothing on the player's side (the impact at the target is 3D, heard by distance)
	var before := _played.duplicate()
	hud.register_hit()
	hud.register_hit()
	await get_tree().process_frame
	if FileAccess.file_exists("res://audio/sfx/ui/hit_tick.wav"):
		_fail("the T717 hit tick file is still there (T727: the thump replaced it)")
	if _played != before:
		_fail("a hit played %s on the player's side (T743: no hit sound)" % str(_played))
	if "hit_sound" in Game.settings:
		_fail("the dead HIT SOUND setting is still there")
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
	Game.settings["reload_sound"] = false
	Game.save_settings()
	Game.settings["reload_sound"] = true
	Game.call("_load_settings")
	if Game.settings["reload_sound"]:
		_fail("the toggles didn't survive save / load")
	# no leading silence
	for p in ["res://audio/sfx/mech/reload_done.wav"]:
		var s := load(p) as AudioStreamWAV
		var d := s.data
		if d.size() < 8 or (d.decode_s16(2) == 0 and d.decode_s16(4) == 0):
			_fail("%s starts silent" % p.get_file())
	print("[probe] feedback_sounds done (no hit sound, clunk via reload_done)")
	get_tree().quit(0)
