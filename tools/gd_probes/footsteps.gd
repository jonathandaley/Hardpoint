extends Node
# T712 probe (handoff s7: footsteps per weight class, 3 variations with a small random pitch, floor-material
# variants, a subtle shake on heavy steps): a walking Denali (Heavy) plants its feet left / right in turn
# (BipedLegs.stepped) and each plant plays a footstep_heavy_* sound near the camera at a pitch the floor
# table allows; standing still makes no steps; the local heavy's camera gets a small shake (well under a
# weapon recoil's); a stealthed mech walks silently; reconfigured Light, the sounds are footstep_light_*.
# T747: each plant also lays the floor's texture (step_<layer>_*, the layer Mech.FLOOR_STEP gives the floor
# under it) and each leg lift plays a servo_whir_*, between the plants; every floor has a layer that loads.

func _fail(msg: String) -> void:
	push_error("[probe] footsteps: " + msg)

var _sounds: Array = []   # [key, pitch]
var _layers: Array = []   # step_* keys
var _servos := 0
var _steps: Array = []

func _on_node_added(n: Node) -> void:
	if n is AudioStreamPlayer3D:
		_on_player.call_deferred(n)

func _on_player(n: AudioStreamPlayer3D) -> void:
	if is_instance_valid(n) and n.stream != null:
		var key := n.stream.resource_path.get_file().get_basename()
		if key.begins_with("footstep"):
			_sounds.append([key, n.pitch_scale])
		elif key.begins_with("step_"):
			_layers.append(key)
		elif key.begins_with("servo_whir"):
			_servos += 1

func _walk(secs: float) -> void:
	Input.action_press("move_forward")
	for i in int(secs * 60.0):
		await get_tree().physics_frame
	Input.action_release("move_forward")
	for i in 30:
		await get_tree().physics_frame

func _ready() -> void:
	var den: Resource = load("res://resources/mechs/Denali.tres")
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = [den.resource_path]
	Game.loadout["team_size"] = 1
	Game.settings["camera_shake"] = true
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 90:
		await get_tree().physics_frame
	var m: CharacterBody3D = arena.get("player_mech")
	m.invincible = true
	var legs: Node = m.get_node("Legs")
	var fs: Dictionary = m.get("FLOOR_STEP")
	var fams := {}
	for fl in MapScene.FLOORS:
		var e: Array = fs.get(fl, [])
		if e.size() < 3 or not ResourceLoader.exists("res://audio/sfx/mech/step_%s_0.wav" % e[2]):
			_fail("floor %s has no surface layer that loads (%s)" % [fl, str(e)])
		else:
			fams[e[2]] = true
	if fams.size() < 5:
		_fail("only %d distinct floor layers" % fams.size())
	# T763 (user 2026-12-15: "The floor-specific noises on metal are too high-pitched."): metal's thud and layer low
	var me: Array = fs.get("metal", [])
	if me.size() < 4 or float(me[0]) > 1.0 or float(me[3]) > 0.8:
		_fail("metal steps pitched high (thud %s, layer %s; want <= 1.0, <= 0.8)" % [me[0] if me.size() > 0 else "?", me[3] if me.size() > 3 else "1.0"])
	var mapn: Node = get_tree().get_first_node_in_group("map_scene")
	var ex: Array[RID] = []
	ex.assign(m.get_exclude_rids())
	var want: String = fs.get(mapn.floor_at(m.global_position, 2.0, ex), [0, 0, "?"])[2] if mapn != null else "?"
	if not legs.has_signal("stepped"):
		_fail("BipedLegs has no stepped signal")
		get_tree().quit(0)
		return
	legs.connect("stepped", func(side: int) -> void: _steps.append(side))
	get_tree().node_added.connect(_on_node_added)
	# standing still: nothing
	for i in 60:
		await get_tree().physics_frame
	if not _steps.is_empty() or not _sounds.is_empty():
		_fail("standing still: %d steps, %d sounds" % [_steps.size(), _sounds.size()])
	# walking: alternating plants, one heavy footstep each, a small shake
	var max_shake := 0.0
	Input.action_press("move_forward")
	for i in 420:  # Denali walks 0.85 m/s: a plant every ~1.6 s
		await get_tree().physics_frame
		max_shake = maxf(max_shake, float(m.get("_shake_intensity")))
	Input.action_release("move_forward")
	for i in 30:
		await get_tree().physics_frame
	var n := _steps.size()
	if n < 3:
		_fail("7 s of walking planted %d feet" % n)
	for i in range(1, n):
		if _steps[i] == _steps[i - 1]:
			_fail("the same foot planted twice in a row (%s)" % str(_steps))
			break
	if _sounds.size() != n:
		_fail("%d plants but %d footstep sounds" % [n, _sounds.size()])
	if _layers.size() != n or _layers.any(func(k): return not String(k).begins_with("step_%s_" % want)):
		_fail("%d plants on %s but floor layers %s" % [n, want, str(_layers)])
	if _servos < n - 1 or _servos > n + 1:
		_fail("%d plants but %d servo whirs (want one per lift)" % [n, _servos])
	var walked_servos := _servos
	var variants := {}
	for s in _sounds:
		variants[s[0]] = true
		if not String(s[0]).begins_with("footstep_heavy_"):
			_fail("a Denali played %s" % s[0])
		if s[1] < 0.7 or s[1] > 1.3:
			_fail("footstep pitch %.2f is outside the floor table" % s[1])
	if max_shake <= 0.0 or max_shake > 0.01:
		_fail("a heavy step's own shake %.4f rad (want > 0, <= 0.01: subtler than recoil)" % max_shake)
	# stealthed: steps but no sound
	_steps.clear(); _sounds.clear(); _layers.clear(); _servos = 0
	m.is_stealthy = true
	await _walk(4.0)
	m.is_stealthy = false
	if _steps.is_empty() or not _sounds.is_empty() or not _layers.is_empty() or _servos > 0:
		_fail("stealthed: %d steps, %d sounds, %d layers, %d whirs (want some, 0, 0, 0)" % [_steps.size(), _sounds.size(), _layers.size(), _servos])
	# a light
	_steps.clear(); _sounds.clear()
	m.configure_legs(0.22, 0.06, 1.0, "Light")
	await _walk(3.0)
	if _sounds.is_empty() or not String(_sounds[0][0]).begins_with("footstep_light_"):
		_fail("as a Light: %s" % str(_sounds.slice(0, 2)))
	# T776 (user 2026-12-16: "Floor-specifics are ok, increase the variation."): five takes per floor, never the same
	# one twice running, all of them used
	for fam in ["metal", "grit", "dirt", "soft", "ice", "wet", "splash"]:
		for k in Mech.STEP_LAYER_TAKES:
			if not SoundManager._SFX_PATHS.has("step_%s_%d" % [fam, k]):
				_fail("no step_%s_%d take" % [fam, k])
	if Mech.FLOOR_STEP["water"][2] != "splash" or Mech.FLOOR_STEP["mud"][2] != "wet":  # T812: water splashes, mud squelches
		_fail("water and mud share a footstep")
	var takes := {}
	var prev := -1
	for i in 60:
		var t: int = m.call("next_layer_take")
		if t == prev:
			_fail("the same floor take played twice running")
			break
		prev = t
		takes[t] = true
	if Mech.STEP_LAYER_TAKES < 5 or takes.size() < Mech.STEP_LAYER_TAKES:
		_fail("only %d floor takes in use (want 5)" % takes.size())
	print("[probe] footsteps done (%d plants in 7 s, %d variants, layer %s, %d whirs, shake %.4f)" % [n, variants.size(), want, walked_servos, max_shake])
	get_tree().quit(0)
