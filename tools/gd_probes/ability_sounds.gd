extends Node
# T713 probe (handoff s7: "every ability gets a sound recognizable by ear; sustained ones activation + loop +
# end"): on the player's mech near the camera, each ability state edge plays its sound (stealth on / off,
# anchor lock / release, field repair on, charge start, dash), the repair drone and the charge hum while they
# run and stop after, the avalanche windup / landing and a wall rising / sinking sound, and a stealthed mech is
# silent but for its cloak. T716: a death plays the wreck's boom and the eject pod's pop and whoosh. Edges are driven by setting the state the ability sets (every peer reads the same).

func _fail(msg: String) -> void:
	push_error("[probe] ability_sounds: " + msg)

var _heard: Array = []

func _on_node_added(n: Node) -> void:
	if n is AudioStreamPlayer3D:
		_on_player.call_deferred(n)

func _on_player(n: AudioStreamPlayer3D) -> void:
	if is_instance_valid(n) and n.stream != null:
		var key := n.stream.resource_path.get_file().get_basename()
		if key == "":  # a duplicated (looping) stream keeps no path: name it by its parent's loop key
			key = String(n.get_parent().get("_ab_loop_key"))
		_heard.append(key)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _expect(what: String, keys: Array) -> void:
	await _frames(3)
	for k in keys:
		if not k in _heard:
			_fail("%s: no %s sound (heard %s)" % [what, k, _heard])
	_heard.clear()

func _ready() -> void:
	Game.mp_active_match["roster"] = []
	Game.loadout["squad"] = ["res://resources/mechs/Hippogriff.tres"]
	Game.loadout["team_size"] = 1
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	await _frames(2)
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	for i in 60:
		await get_tree().physics_frame
	var m: CharacterBody3D = arena.get("player_mech")
	m.invincible = true
	get_tree().node_added.connect(_on_node_added)
	await _frames(5)
	_heard.clear()
	m.anchored = true
	await _expect("anchor on", ["anchor_lock", "anchor_loop"])
	# T780 (user: "Anchor should have a piston squat/unsquat sound, an ongoing low hum, a subtle emissive brown halo"):
	# the hum loops while planted; the brown halo eases in with the crouch (headless: the pose drives it, no mesh)
	var hum = m.get("_ab_loop")
	if hum == null or not (hum as AudioStreamPlayer3D).playing or m.get("_ab_loop_key") != "anchor_loop":
		_fail("anchored: no low hum while planted")
	for i in 40:
		await get_tree().physics_frame
	if float(m.get("_anchor_pose")) < 0.5 or m.get("ANCHOR_HALO_TINT") == null:
		_fail("anchored: no crouch / halo")
	m.anchored = false
	await _expect("anchor off", ["anchor_release"])
	await _frames(3)
	if m.get("_ab_loop") != null:
		_fail("anchor off: the hum goes on")
	m.field_repair = true
	await _expect("field repair on", ["repair_on", "repair_loop"])
	var loop = m.get("_ab_loop")
	if loop == null or not (loop as AudioStreamPlayer3D).playing or not (loop as AudioStreamPlayer3D).stream.loop_mode == AudioStreamWAV.LOOP_FORWARD:
		_fail("field repair: no looping hum while it runs")
	m.field_repair = false
	await _frames(3)
	if m.get("_ab_loop") != null:
		_fail("field repair off: the hum goes on")
	m.set("_charge", true)  # a charge under way: the lunge clock short of its end
	m.set("_charge_end_t", INF)
	m.lunging = true
	await _expect("charge on", ["charge_start", "charge_loop"])
	m.lunging = false
	m.set("_charge", false)
	await _frames(3)
	if m.get("_ab_loop") != null:
		_fail("charge over: the hum goes on")
	_heard.clear()
	m.set("_dash", true)
	m.lunging = true
	await _expect("dash", ["dash"])
	m.lunging = false
	m.set("_dash", false)
	await _frames(3)
	_heard.clear()
	m.call("_aval_begin")
	await _expect("avalanche windup", ["aval_windup"])
	m.call("_rpc_aval_land")
	await _expect("avalanche landing", ["aval_land"])
	m.call("_rpc_wall", m.global_position + Vector3(0, 1.5, 6), 0.0, 3.5, 8.0)
	await _expect("wall up", ["wall_raise"])
	var w: Node = (m.get("walls") as Array)[0]
	w.call("sink")
	await _expect("wall down", ["wall_sink"])
	m.is_stealthy = true
	await _expect("stealth on", ["cloak_on"])
	m.anchored = true
	await _frames(3)
	if "anchor_lock" in _heard:
		_fail("stealthed: the anchor still clanks")
	m.anchored = false
	_heard.clear()
	m.is_stealthy = false
	await _expect("stealth off", ["cloak_off"])
	arena.call("_stage", m, true)  # its drop pod hides it as if stealthed: that's no cloak, going in or coming out
	await _frames(5)
	arena.call("_stage", m, false)
	await _frames(5)
	if "cloak_on" in _heard or "cloak_off" in _heard:
		_fail("a pod landing plays the cloak's sound (heard %s)" % [_heard])
	m.field_repair = true  # it dies with a loop running: the hum used to drone on at the wreck till the match ended
	await _frames(3)
	loop = m.get("_ab_loop")
	if loop == null or not (loop as AudioStreamPlayer3D).playing:
		_fail("setup: no repair hum before the death")
	_heard.clear()
	m.invincible = false
	m.call("_die")  # T716: the wreck's boom and the pod's rocket whoosh (T776: no eject pop)
	await _expect("death", ["death_boom", "eject_whoosh"])
	if "eject_pop" in _heard or SoundManager._SFX_PATHS.has("eject_pop"):
		_fail("the eject pop still plays (user: \"Remove the eject-pop sound entirely.\")")
	await _frames(5)
	if is_instance_valid(loop) and (loop as AudioStreamPlayer3D).playing:
		_fail("the repair hum plays on after its mech died")
	print("[probe] ability_sounds done")
	get_tree().quit(0)
