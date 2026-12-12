extends Node
# T719 probe (user 2026-12-12: Titans Unleashed "crossfade in while firing or nearby shots. Make sure it's
# gradual enough that it isn't jarring"; Symphony the match loop; Countdown deathmatch's last minute;
# Steel Legion Rising from its loud entry; Ascendant the hangar loop): SoundManager's music, stepped by
# hand (its _process with a fixed dt):
#  - the five tracks exist, loops loop, the countdown doesn't, the theme starts loud (no 24 s intro);
#  - a match runs the match loop with the combat loop silent; a shot sound near the camera brings the
#    combat loop in -- but only from the DANGER_SHOTS-th shot inside DANGER_WINDOW_S (one or two do nothing) -- over COMBAT_IN_S (equal power: never a dip or a bump in total level), it holds
#    COMBAT_HOLD_S after the last shot, then gives way over COMBAT_OUT_S; a far shot does nothing;
#  - no step of the mix is bigger than a 60 Hz frame's share (gradual, not a cut);
#  - a new context track (countdown) fades the match pair out; the same track twice doesn't restart.

const DT := 1.0 / 60.0

func _fail(msg: String) -> void:
	push_error("[probe] music_layers: " + msg)

func _step(seconds: float) -> float:
	var worst := 0.0
	for i in int(round(seconds / DT)):
		var before: float = SoundManager.combat_mix
		SoundManager._process(DT)
		worst = maxf(worst, absf(SoundManager.combat_mix - before))
	return worst

func _lin(p: AudioStreamPlayer) -> float:
	return db_to_linear(p.volume_db - SoundManager.MUSIC_DB)

func _ready() -> void:
	SoundManager.set_process(false)  # this probe drives the clock
	await get_tree().process_frame  # (the root is busy setting up while _ready runs)
	var cam := Camera3D.new()
	var world := Node3D.new()
	add_child(world)
	world.add_child(cam)
	cam.current = true
	# tracks
	for k in ["theme", "hangar", "match", "combat", "countdown"]:
		var s := SoundManager._music_stream(k, k in ["theme", "hangar", "match", "combat"])
		if s == null:
			_fail("no %s track" % k)
	var theme := SoundManager._music_stream("theme", true) as AudioStreamOggVorbis
	if theme != null and theme.get_length() > 95.0:
		_fail("the theme is %.0f s: still has its quiet intro" % theme.get_length())
	# a match: match loop on, combat loop silent
	SoundManager.play_music("match", true, "combat")
	_step(3.0)
	var main: AudioStreamPlayer = SoundManager._music_main
	var combat: AudioStreamPlayer = SoundManager._music_combat
	if main == null or combat == null:
		_fail("a match didn't start both loops")
		get_tree().quit(0)
		return
	if _lin(main) < 0.99 or _lin(combat) > 0.01:
		_fail("before any shot: match %.2f, combat %.2f (want 1, 0)" % [_lin(main), _lin(combat)])
	# a far shot does nothing
	SoundManager.play_sfx("rifle_fire", Vector3(0, 0, -60))
	_step(1.0)
	if SoundManager.combat_mix > 0.0:
		_fail("a shot 60 m away started the combat loop")
	# one near shot, then a second: still nothing (user: "more than one shot ... 3?")
	SoundManager.play_sfx("rifle_fire", Vector3(0, 0, -8))
	_step(0.5)
	SoundManager.play_sfx("rifle_fire", Vector3(0, 0, -8))
	SoundManager.play_sfx("rifle_fire", Vector3(0, 0, -8))  # same instant: one shot, not two
	_step(1.0)
	if SoundManager.combat_mix > 0.0:
		_fail("two shots started the combat loop (want %d)" % SoundManager.DANGER_SHOTS)
	# the third inside the window: in over COMBAT_IN_S, equal power on the way
	SoundManager.play_sfx("rifle_fire", Vector3(0, 0, -8))
	var worst := _step(SoundManager.COMBAT_IN_S * 0.5)
	var half: float = SoundManager.combat_mix
	var power := _lin(main) * _lin(main) + _lin(combat) * _lin(combat)
	if absf(half - 0.5) > 0.03:
		_fail("halfway in, the mix is %.2f (want ~0.5 after %.1f s)" % [half, SoundManager.COMBAT_IN_S * 0.5])
	if absf(power - 1.0) > 0.02:
		_fail("mid-crossfade total power %.2f (want 1: no dip, no bump)" % power)
	worst = maxf(worst, _step(SoundManager.COMBAT_IN_S * 0.5 + 0.1))
	if SoundManager.combat_mix < 0.999:
		_fail("after COMBAT_IN_S the combat loop isn't full (%.2f)" % SoundManager.combat_mix)
	# hold, then out
	_step(SoundManager.COMBAT_HOLD_S - SoundManager.COMBAT_IN_S - 0.5)
	if SoundManager.combat_mix < 0.999:
		_fail("let go before COMBAT_HOLD_S (%.2f)" % SoundManager.combat_mix)
	worst = maxf(worst, _step(1.0 + SoundManager.COMBAT_OUT_S * 0.5))
	if SoundManager.combat_mix > 0.6 or SoundManager.combat_mix < 0.4:
		_fail("halfway out, the mix is %.2f" % SoundManager.combat_mix)
	worst = maxf(worst, _step(SoundManager.COMBAT_OUT_S * 0.5 + 0.2))
	if SoundManager.combat_mix > 0.0:
		_fail("the combat loop never left (%.2f)" % SoundManager.combat_mix)
	if worst > DT / SoundManager.COMBAT_IN_S + 0.0001:
		_fail("a %.3f jump in one frame (want <= %.3f)" % [worst, DT / SoundManager.COMBAT_IN_S])
	# 3 spread-out shots (> DANGER_WINDOW_S apart) don't start it either
	for k in 3:
		SoundManager.play_sfx("hit_impact", Vector3(3, 0, -3))
		_step(SoundManager.DANGER_WINDOW_S * 0.6)
	if SoundManager.combat_mix > 0.0:
		_fail("3 shots over %.0f s started the combat loop" % (SoundManager.DANGER_WINDOW_S * 1.8))
	# in again, then one shot keeps it from leaving
	for k in 3:
		SoundManager.play_sfx("hit_impact", Vector3(3, 0, -3))
		_step(0.3)
	_step(SoundManager.COMBAT_IN_S + 1.0)
	SoundManager.play_sfx("hit_impact", Vector3(3, 0, -3))
	_step(SoundManager.COMBAT_HOLD_S - 1.0)
	if SoundManager.combat_mix < 0.999:
		_fail("a second shot didn't extend the hold")
	# the countdown takes over; the pair fades out
	SoundManager.play_music("countdown", false)
	if SoundManager._music_fading.size() != 2:
		_fail("the countdown left %d players fading (want the match pair)" % SoundManager._music_fading.size())
	_step(SoundManager.MUSIC_XFADE_S + 0.2)
	if not SoundManager._music_fading.is_empty() or SoundManager.current_music() != "countdown":
		_fail("after the crossfade: %d fading, now %s" % [SoundManager._music_fading.size(), SoundManager.current_music()])
	# the same track again doesn't restart
	SoundManager.play_music("hangar")
	var hp: AudioStreamPlayer = SoundManager._music_main
	SoundManager.play_music("hangar")
	if SoundManager._music_main != hp:
		_fail("asking for the playing track again restarted it")
	# T735 (HUMAN_FOUND: "Deathmatch countdown music stopped 1-2 seconds before the finish."): Arena starts it
	# music_length("countdown") before the buzzer -- the whole track, which plays from its first sample
	var cl: float = SoundManager.music_length("countdown")
	if absf(cl - 60.0) > 0.5:
		_fail("the countdown track is %.1f s (want ~60)" % cl)
	var arena_src: String = (load("res://scenes/arena/Arena.gd") as GDScript).source_code
	if not arena_src.contains("music_length(\"countdown\")"):
		_fail("Arena doesn't time the countdown by the track's own length")
	print("[probe] music_layers done (in %.1f s, hold %.0f s, out %.1f s, max step %.4f / frame)" % [
		SoundManager.COMBAT_IN_S, SoundManager.COMBAT_HOLD_S, SoundManager.COMBAT_OUT_S, worst])
	get_tree().quit(0)
