extends Node

# SFX key → res:// path. One-shots are WAV (T166/B53: starting an Ogg Vorbis playback
# costs ~0.9 ms of decoder setup per play -- ~1 ms per shot/hit on every peer);
# only the rarely-started loops stay .ogg (their scripts set AudioStreamOggVorbis.loop).
const _SFX_PATHS: Dictionary = {
	"rifle_fire":      "res://audio/sfx/weapons/rifle_fire.wav",
	"shotgun_fire":    "res://audio/sfx/weapons/shotgun_fire.wav",
	"machinegun_fire": "res://audio/sfx/weapons/machinegun_fire.wav",
	"sniper_fire":     "res://audio/sfx/weapons/sniper_fire.wav",
	"missile_launch":  "res://audio/sfx/weapons/missile_launch.wav",
	"rocket_launch":   "res://audio/sfx/weapons/rocket_launch.wav",
	"aerial_strike":   "res://audio/sfx/weapons/aerial_strike.wav",
	"orbital_ping":    "res://audio/sfx/weapons/orbital_ping.wav",  # T540: a transponder chirp (synthesised)
	"patience_shot":   "res://audio/sfx/weapons/patience_shot.wav",
	"laser_loop":      "res://audio/sfx/weapons/laser_loop.ogg",
	"arc_loop":        "res://audio/sfx/weapons/arc_loop.ogg",
	"mortar_fire":     "res://audio/sfx/weapons/mortar_fire.ogg",  # T458: synthesized (a deep thump)
	"flamer_loop":     "res://audio/sfx/weapons/flamer_loop.ogg",  # T457: synthesized (noise roar + crackle)
	"rime_loop":       "res://audio/sfx/weapons/rime_loop.ogg",  # T682: synthesized breathy hiss (tools/audio/rime_hiss.py)
	"hit_impact":      "res://audio/sfx/weapons/hit_impact.wav",
	# T351 hook: "pickup" plays when a pickup is taken -- add it here once the user sends the file
	# (a missing path logs an error, an unknown key is silent)
	"missile_explosion": "res://audio/sfx/weapons/missile_explosion.ogg",  # T331
	"mech_death":      "res://audio/sfx/abilities/death_boom.wav",  # T716: a deep boom + metal debris (Kenney, CC0)
	"damage_hit":      "res://audio/sfx/mech/damage_hit.wav",
	# T712: stand-ins from tools/audio/footstep_sounds.py (3 per weight class)
	"footstep_light_0": "res://audio/sfx/mech/footstep_light_0.wav",
	"footstep_light_1": "res://audio/sfx/mech/footstep_light_1.wav",
	"footstep_light_2": "res://audio/sfx/mech/footstep_light_2.wav",
	"footstep_medium_0": "res://audio/sfx/mech/footstep_medium_0.wav",
	"footstep_medium_1": "res://audio/sfx/mech/footstep_medium_1.wav",
	"footstep_medium_2": "res://audio/sfx/mech/footstep_medium_2.wav",
	"footstep_heavy_0": "res://audio/sfx/mech/footstep_heavy_0.wav",
	"footstep_heavy_1": "res://audio/sfx/mech/footstep_heavy_1.wav",
	"footstep_heavy_2": "res://audio/sfx/mech/footstep_heavy_2.wav",
	# T747: floor texture layers + the leg servo (same generator)
	# T776: five takes each (was 2)
	"step_metal_0": "res://audio/sfx/mech/step_metal_0.wav", "step_metal_1": "res://audio/sfx/mech/step_metal_1.wav", "step_metal_2": "res://audio/sfx/mech/step_metal_2.wav", "step_metal_3": "res://audio/sfx/mech/step_metal_3.wav", "step_metal_4": "res://audio/sfx/mech/step_metal_4.wav",
	"step_grit_0": "res://audio/sfx/mech/step_grit_0.wav", "step_grit_1": "res://audio/sfx/mech/step_grit_1.wav", "step_grit_2": "res://audio/sfx/mech/step_grit_2.wav", "step_grit_3": "res://audio/sfx/mech/step_grit_3.wav", "step_grit_4": "res://audio/sfx/mech/step_grit_4.wav",
	"step_dirt_0": "res://audio/sfx/mech/step_dirt_0.wav", "step_dirt_1": "res://audio/sfx/mech/step_dirt_1.wav", "step_dirt_2": "res://audio/sfx/mech/step_dirt_2.wav", "step_dirt_3": "res://audio/sfx/mech/step_dirt_3.wav", "step_dirt_4": "res://audio/sfx/mech/step_dirt_4.wav",
	"step_soft_0": "res://audio/sfx/mech/step_soft_0.wav", "step_soft_1": "res://audio/sfx/mech/step_soft_1.wav", "step_soft_2": "res://audio/sfx/mech/step_soft_2.wav", "step_soft_3": "res://audio/sfx/mech/step_soft_3.wav", "step_soft_4": "res://audio/sfx/mech/step_soft_4.wav",
	"step_ice_0": "res://audio/sfx/mech/step_ice_0.wav", "step_ice_1": "res://audio/sfx/mech/step_ice_1.wav", "step_ice_2": "res://audio/sfx/mech/step_ice_2.wav", "step_ice_3": "res://audio/sfx/mech/step_ice_3.wav", "step_ice_4": "res://audio/sfx/mech/step_ice_4.wav",
	"step_wet_0": "res://audio/sfx/mech/step_wet_0.wav", "step_wet_1": "res://audio/sfx/mech/step_wet_1.wav", "step_wet_2": "res://audio/sfx/mech/step_wet_2.wav", "step_wet_3": "res://audio/sfx/mech/step_wet_3.wav", "step_wet_4": "res://audio/sfx/mech/step_wet_4.wav",
	"step_splash_0": "res://audio/sfx/mech/step_splash_0.wav", "step_splash_1": "res://audio/sfx/mech/step_splash_1.wav", "step_splash_2": "res://audio/sfx/mech/step_splash_2.wav", "step_splash_3": "res://audio/sfx/mech/step_splash_3.wav", "step_splash_4": "res://audio/sfx/mech/step_splash_4.wav",
	"servo_whir_0": "res://audio/sfx/mech/servo_whir_0.wav", "servo_whir_1": "res://audio/sfx/mech/servo_whir_1.wav",
	"ui_click":        "res://audio/sfx/ui/click.wav",
	"reload_done":     "res://audio/sfx/mech/reload_done.wav",  # T717: synthesized
	# T713: ability sounds, cut from the Kenney Sci-fi Sounds pack (CC0) by tools/audio/ability_sounds.py
	"dash": "res://audio/sfx/abilities/dash.wav",
	"charge_start": "res://audio/sfx/abilities/charge_start.wav",
	"charge_loop": "res://audio/sfx/abilities/charge_loop.wav",
	"jump_heal": "res://audio/sfx/abilities/jump_heal.wav",
	"cloak_on": "res://audio/sfx/abilities/cloak_on.wav",
	"cloak_off": "res://audio/sfx/abilities/cloak_off.wav",
	"anchor_lock": "res://audio/sfx/abilities/anchor_lock.wav",
	"anchor_release": "res://audio/sfx/abilities/anchor_release.wav",
	"repair_on": "res://audio/sfx/abilities/repair_on.wav",
	"repair_loop": "res://audio/sfx/abilities/repair_loop.wav",
	"anchor_loop": "res://audio/sfx/abilities/anchor_loop.wav",  # T780
	"aval_windup": "res://audio/sfx/abilities/aval_windup.wav",
	"aval_land": "res://audio/sfx/abilities/aval_land.wav",  # T776: + the snow blast
	"pod_land": "res://audio/sfx/abilities/pod_land.wav",  # T776: the drop pod's impact (the old avalanche landing)
	"wall_raise": "res://audio/sfx/abilities/wall_raise.wav",
	"wall_sink": "res://audio/sfx/abilities/wall_sink.wav",
	"eject_whoosh": "res://audio/sfx/abilities/eject_whoosh.wav",  # T716: the canister's rocket (EjectPod)
}

const _MUSIC_PATHS: Dictionary = {  # T719: tools/audio/music_prep.py makes them
	"theme": "res://audio/music/theme.ogg",
	"hangar": "res://audio/music/hangar_loop.ogg",
	"match": "res://audio/music/match_loop.ogg",
	"combat": "res://audio/music/combat_loop.ogg",
	"countdown": "res://audio/music/countdown.ogg",
}

var _streams: Dictionary = {}

# Buses (Master / UI / SFX / Ambience / Music, T762: SFX's groups): Game.apply_volumes (T433) makes and sets them.

## T762: the mixer group a key plays on (Game.VOLUME_BUSES); anything unlisted plays on SFX itself.
const GROUP_KEYS := {
	"Guns": ["rifle_fire", "shotgun_fire", "machinegun_fire", "sniper_fire", "patience_shot"],
	"Launchers": ["missile_launch", "rocket_launch", "aerial_strike", "orbital_ping", "mortar_fire"],
	"Beams": ["laser_loop", "arc_loop", "flamer_loop", "rime_loop"],
	"Impacts": ["hit_impact", "damage_hit", "missile_explosion", "mech_death", "eject_whoosh", "pod_land"],
	"Abilities": ["dash", "charge_start", "charge_loop", "jump_heal", "cloak_on", "cloak_off", "anchor_lock",
		"anchor_release", "anchor_loop", "repair_on", "repair_loop", "aval_windup", "aval_land", "wall_raise", "wall_sink"],
}
## T764 (user 2026-12-15: "Rifle is too loud compared to the other weapons."): a key's level against its sample
## (the rifle's sample peaks at -1.4 dB over 100 ms and it fires several times a second; the MG sits at -16).
# T777 (user 2026-12-16: "work on the mix ... all the sound levels should make sense with no modification"): each
# key's trim to its role's level, generated by tools/audio/mix.py (T764's rifle -8 dB is in there now)
const _Mix := preload("res://audio/mix_trims.gd")

func trim(key: String) -> float:
	var t = _Mix.TRIMS.get(key)
	return float(t[0]) if t != null else 0.0

static func bus_for(key: String) -> StringName:
	if key.begins_with("ui_"):
		return &"UI"
	if key.begins_with("footstep_") or key.begins_with("step_"):
		return &"Footsteps"
	if key.begins_with("servo_"):
		return &"Servos"
	for g in GROUP_KEYS:
		if key in GROUP_KEYS[g]:
			return StringName(g)
	return &"SFX"

const SFX_MAX_M := 80.0


# 3D positional SFX - attenuates with distance from pos
func play_sfx(key: String, pos: Vector3 = Vector3.ZERO, broadcast: bool = false, pitch := 1.0, volume_db := 0.0) -> void:
	if broadcast and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_play_sfx.rpc(key, pos)
	var stream := _load_sfx(key)
	if stream == null:
		return
	# T425: nobody can hear it -> no node at all (a dedicated server, or the listener is past
	# max_distance). Every live player costs a volume update per physics tick, and a browser
	# pays ~1 ms to start one.
	var cam := get_viewport().get_camera_3d()
	if Game.dedicated or (cam != null and cam.global_position.distance_to(pos) > SFX_MAX_M):
		return
	if _music_combat != null and cam != null and key in DANGER_KEYS and cam.global_position.distance_to(pos) <= DANGER_NEAR_M:
		music_danger()  # T719
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = bus_for(key)
	player.position = pos
	player.pitch_scale = pitch
	player.volume_db = volume_db + trim(key)
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.unit_size = 10.0
	player.max_distance = SFX_MAX_M
	get_tree().root.add_child(player)
	player.play()
	player.finished.connect(player.queue_free)
	# T425: a browser whose audio is still suspended (no click yet, sound blocked) never says
	# "finished": the players piled up by the hundred and the tick time grew without end
	get_tree().create_timer(maxf(stream.get_length(), 1.0) + 1.0, false).timeout.connect(player.queue_free)

@rpc("authority", "unreliable")
func _rpc_play_sfx(key: String, pos: Vector3) -> void:
	if multiplayer.is_server():
		return
	play_sfx(key, pos)

# 2D non-positional SFX - UI hits, crosshair flashes, etc.
func play_sfx_2d(key: String, volume_db: float = 0.0, broadcast: bool = false) -> void:
	if broadcast and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_play_sfx_2d.rpc(key, volume_db)
	if key == "ui_click":  # T759: the button hook and a handler's own click in one frame: one click
		if _click_frame == Engine.get_process_frames():
			return
		_click_frame = Engine.get_process_frames()
	var stream := _load_sfx(key)
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = bus_for(key)  # T433, T762
	player.volume_db = volume_db + trim(key)
	get_tree().root.add_child(player)
	player.play()
	player.finished.connect(player.queue_free)

@rpc("authority", "unreliable")
func _rpc_play_sfx_2d(key: String, volume_db: float) -> void:
	if multiplayer.is_server():
		return
	play_sfx_2d(key, volume_db)

# T719 (user 2026-12-12, Eleven Music tracks, non-commercial: audio/music/LICENSE-MUSIC): one context
# track at a time (title theme, hangar loop, match loop, deathmatch countdown), cross-faded over
# MUSIC_XFADE_S when the context changes. In a match the combat loop runs alongside the match loop,
# silent until there's danger near the listener -- a shot or impact sound within DANGER_NEAR_M, or the
# player holding a fire button -- then it takes over (equal-power crossfade) over COMBAT_IN_S, holds
# COMBAT_HOLD_S after the last danger and gives way again over COMBAT_OUT_S (user: "Make sure it's
# gradual enough that it isn't jarring"). All client-local: no network traffic.
const MUSIC_DB := -6.0          # under the SFX: footsteps and gunfire stay audible (the Music slider scales it)
const MUSIC_XFADE_S := 1.5
const COMBAT_IN_S := 5.0
const COMBAT_HOLD_S := 12.0
const COMBAT_OUT_S := 8.0
const DANGER_NEAR_M := 25.0      # from the camera (~6 m behind the mech)
const DANGER_SHOTS := 3          # user 2026-12-12: "it should take more than one shot to start the combat loop, 3?"
const DANGER_WINDOW_S := 5.0     # ... within this long; once it's in, any one shot holds it
const DANGER_GAP_S := 0.25       # pings closer than this are one shot (held fire, a shotgun's pellets)
const DANGER_KEYS := ["rifle_fire", "shotgun_fire", "machinegun_fire", "sniper_fire", "missile_launch",
	"rocket_launch", "aerial_strike", "patience_shot", "mortar_fire", "hit_impact", "missile_explosion",
	"damage_hit", "mech_death"]

var _music_main: AudioStreamPlayer = null
var _music_gain := 0.0           # the main track's own fade-in, 0..1
var _music_combat: AudioStreamPlayer = null
var combat_mix := 0.0            # 0 = match loop only .. 1 = combat loop only
var _music_t := 0.0             # seconds of _process since start (a clock a probe can step)
var _last_danger_t := -1000.0
var _last_ping_t := -1000.0
var _pings: Array = []           # recent danger pings (seconds of _music_t)
var _music_fading: Array = []    # [player, linear gain] fading out

func play_music(key: String, loop: bool = true, combat_key := "") -> void:
	var stream := _music_stream(key, loop)
	if stream == null:
		return
	if _music_main != null and _music_main.stream == stream and _music_main.playing:
		return
	_fade_out_music()
	_music_main = _music_player_for(stream)
	_music_gain = 0.0
	if combat_key != "":
		var cs := _music_stream(combat_key, true)
		if cs != null:
			_music_combat = _music_player_for(cs)
	combat_mix = 0.0
	_last_danger_t = -1000.0
	_pings.clear()
	_apply_music_volumes()

## T789: the playing track again from its start, crossfaded (the title's video starts with the theme).
func restart_music() -> void:
	if _music_main == null:
		return
	var stream := _music_main.stream
	_fade_out_music()
	_music_main = _music_player_for(stream)
	_music_gain = 0.0
	_apply_music_volumes()

func stop_music() -> void:
	_fade_out_music()

## Danger near the listener: DANGER_SHOTS of them inside DANGER_WINDOW_S bring the combat loop in;
## while it's in (or holding) one is enough to hold it.
func music_danger() -> void:
	if _music_t - _last_ping_t < DANGER_GAP_S:
		return
	_last_ping_t = _music_t
	_pings.append(_music_t)
	while _pings[0] < _music_t - DANGER_WINDOW_S:
		_pings.pop_front()
	if _pings.size() >= DANGER_SHOTS or combat_mix > 0.0 or _music_t - _last_danger_t < COMBAT_HOLD_S:
		_last_danger_t = _music_t

## T735 (HUMAN_FOUND: "Deathmatch countdown music stopped 1-2 seconds before the finish."): a track's length,
## so the countdown starts exactly that long before the buzzer (it plays from its first sample while it fades in).
func music_length(key: String) -> float:
	var s := _music_stream(key, false)
	return s.get_length() if s != null else 0.0

func current_music() -> String:
	return _music_main.stream.resource_path.get_file().get_basename() if _music_main != null else ""

func _music_stream(key: String, loop: bool) -> AudioStream:
	if not _MUSIC_PATHS.has(key):
		return null
	var path: String = _MUSIC_PATHS[key]
	var stream: AudioStream = _streams.get(key)
	if stream == null:
		if not ResourceLoader.exists(path, "AudioStream"):
			return null
		stream = ResourceLoader.load(path, "AudioStream") as AudioStream
		if stream == null:
			return null
		_streams[key] = stream
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = loop
	return stream

func _music_player_for(stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Music"
	p.stream = stream
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p

func _fade_out_music() -> void:
	var cos_k := cos(combat_mix * PI * 0.5)
	var sin_k := sin(combat_mix * PI * 0.5)
	if _music_main != null:
		_music_fading.append([_music_main, _music_gain * (cos_k if _music_combat != null else 1.0)])
	if _music_combat != null:
		_music_fading.append([_music_combat, _music_gain * sin_k])
	_music_main = null
	_music_combat = null

func _apply_music_volumes() -> void:
	if _music_main == null:
		return
	if _music_combat == null:
		_music_main.volume_db = MUSIC_DB + linear_to_db(maxf(_music_gain, 0.0001))
		return
	_music_main.volume_db = MUSIC_DB + linear_to_db(maxf(_music_gain * cos(combat_mix * PI * 0.5), 0.0001))
	_music_combat.volume_db = MUSIC_DB + linear_to_db(maxf(_music_gain * sin(combat_mix * PI * 0.5), 0.0001))

# T746 (user 2026-12-13: "Make the game music continue in the pause menu."): a single-player pause pauses the tree;
# the music players are this node's children, so this node runs on regardless. The SFX players hang off the root
# and still pause with the match.
var _click_frame := -1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# T759 (HUMAN_FOUND 2026-12-15: "The back buttons don't make any noise."): every button clicks when pressed --
	# the clicks were played by hand in each handler and the back buttons' handlers had none
	var click := play_sfx_2d.bind("ui_click")
	get_tree().node_added.connect(func(n: Node) -> void:
		if n is BaseButton and not (n as BaseButton).pressed.is_connected(click):  # a moved one (the hangar's (i) box) has it
			(n as BaseButton).pressed.connect(click))

func _process(delta: float) -> void:
	_music_t += delta
	for f in _music_fading.duplicate():
		f[1] -= delta / MUSIC_XFADE_S
		if f[1] <= 0.0 or not is_instance_valid(f[0]):
			if is_instance_valid(f[0]):
				(f[0] as Node).queue_free()
			_music_fading.erase(f)
		else:
			(f[0] as AudioStreamPlayer).volume_db = MUSIC_DB + linear_to_db(f[1])
	if _music_main == null:
		return
	_music_gain = minf(1.0, _music_gain + delta / MUSIC_XFADE_S)
	if _music_combat != null:
		if Input.is_action_pressed("fire_primary") or Input.is_action_pressed("fire_secondary"):
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:  # in play, not clicking a menu
				music_danger()
		var hot := _music_t - _last_danger_t < COMBAT_HOLD_S
		combat_mix = minf(1.0, combat_mix + delta / COMBAT_IN_S) if hot else maxf(0.0, combat_mix - delta / COMBAT_OUT_S)
	_apply_music_volumes()

func get_sfx_stream(key: String) -> AudioStream:
	return _load_sfx(key)

func _load_sfx(key: String) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	if not _SFX_PATHS.has(key):
		return null
	var path: String = _SFX_PATHS[key]
	var stream := ResourceLoader.load(path, "AudioStream") as AudioStream
	if stream == null:
		push_warning("SoundManager: file not found: " + path)
		return null
	_streams[key] = stream
	return stream
