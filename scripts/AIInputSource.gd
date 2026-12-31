class_name AIInputSource
extends "res://scripts/InputSource.gd"

const TURN_SPEED    := 0.9   # rad/s
const ENGAGE_DIST   := 35.0  # close enough to shoot
const RETREAT_DIST  := 8.0   # too close - back off
const AIM_THRESHOLD := 0.25  # fire when within this many radians of target
const BURST_FIRE    := 1.6   # seconds of continuous fire per burst
const BURST_PAUSE   := 0.85  # seconds of pause between bursts
const STUCK_CHECK     := 0.5   # seconds between stuck checks
const STUCK_DIST      := 0.5   # minimum movement to not be considered stuck (m)
const ESCAPE_TIME     := 1.2   # base seconds to escape when stuck
const ESCAPE_TIME_MAX := 4.0   # maximum escape time for repeatedly stuck bots
const AVOID_ZONE_TIME := 40.0  # seconds to avoid the stuck zone
const AVOID_RADIUS    := 18.0  # radius (m) around stuck position to avoid beacons
const LOS_INTERVAL  := 0.12  # seconds between line-of-sight raycasts
const THREAT_MEMORY := 4.0   # T169: seconds an attacker stays a priority target
const THREAT_BONUS  := 8.0   # T169: score bonus for the recent attacker (~ 2/3 of a dying target)
const RETALIATE_CD  := 3.0   # T169: min seconds between damage-driven switches (no ping-pong)
const FINISH_HP     := 0.25  # T169: keep the current target below this HP fraction
const HELP_RADIUS   := 60.0  # T172: teammates this close hear who is shooting us
const FOCUS_BONUS   := 5.0   # T172: score per teammate already on that target (max 3)
const VISIBLE_BONUS := 6.0   # T172: candidate in line of sight
const CLOSE_RANGE   := 15.0  # T190: an enemy inside this takes priority over the focus target
const CLOSE_BONUS   := 40.0  # T190: tapers to 0 at CLOSE_RANGE; inside ~10 m beats focus + sight
const OUTNUMBER_RADIUS := 30.0  # T189: friends vs foes this close decide push or fall back
const CLAIM_STICKY := 3.0       # T189: score bonus for the beacon we already head for
const MAX_ON_BEACON := 2         # T611: bots one beacon draws; a third goes elsewhere
const CHASE_DIST    := 80.0  # T172: follow a target that broke line of sight

# T172. aim_jitter = radians of slow aim drift; turn_scale x TURN_SPEED = max turn rate;
# lead = fraction of the target's motion aimed ahead (projectile flight time);
# reaction = seconds before the first shot at a new target; pause = BURST_PAUSE scale
# (0 = hold the trigger); tactics = fight movement (keep weapon range + strafe), fire
# only on a hit-worthy aim / full charge / lock, abilities, chase, reload in lulls;
# team = focus fire, help calls, attackers share one objective beacon + regroup;
# juke = reverse the strafe the moment we're hit (beats an opponent leading the shot).
const DIFFICULTY_PRESETS: Array = [
	{"aim_jitter": 0.18,  "turn_scale": 0.55, "lead": 0.0, "reaction": 0.70, "pause": 1.0,  "tactics": false, "team": false},  # Easy
	# T357 (user on T282: "shift Normal and medium up a little so that the steps are fairly even"):
	# against a strafing target Normal hit ~1/5 as often as Medium (aim drift), and Medium -> Hard was
	# all play (Hard moves, jukes, picks its shots). Normal aims better; Medium plays Hard's tactics
	# with a little drift and slower reactions. Measured in tools/gd_probes/difficulty_steps.gd.
	{"aim_jitter": 0.025, "turn_scale": 1.40, "lead": 0.8, "reaction": 0.33, "pause": 0.7,  "tactics": false, "team": false},  # Normal
	{"aim_jitter": 0.006, "turn_scale": 2.20, "lead": 0.9, "reaction": 0.22, "pause": 0.35, "tactics": true,  "team": true},   # Medium
	# T282 (user 2026-11-05: "Hard will have no intentional bad strategy/aiming errors, elite will be
	# that plus upgrades"; "elite bots don't miss, and in fact shoot ahead of moving targets"): Hard
	# now plays exactly like Elite did -- no aim drift, full lead, no burst pauses, jukes; ELITE is
	# Hard + pilot upgrades ("upgrades": the named elite pilots of T325).
	# T520(e): Hard shares Elite's 12x turn (T282: Hard = Elite minus pilot upgrades; the 4x cap was an aiming limit)
	{"aim_jitter": 0.0,   "turn_scale": 12.0, "lead": 1.0, "reaction": 0.08, "pause": 0.0,  "tactics": true,  "team": true, "juke": true},   # Hard
	# T520(e) (user: Elites "should be able to do anything a human could theoretically do"): no turn-rate
	# cap a human doesn't have -- 12 x 0.9 = ~620 deg/s (a mouse flick), still half the gap per tick
	{"aim_jitter": 0.0,   "turn_scale": 12.0, "lead": 1.0, "reaction": 0.08, "pause": 0.0,  "tactics": true,  "team": true, "juke": true, "upgrades": true},  # Elite
]
# T172: roles by team slot (Arena: bot_id = 1 + team*100 + slot), not RNG: a random
# 2:1:1 roll could make a whole team defenders. Team presets drop the idle defender.
const ROLES_SOLO: Array = ["attacker", "attacker", "flanker", "defender"]
const ROLES_TEAM: Array = ["attacker", "attacker", "flanker", "attacker"]

# Role: "attacker" pushes enemy beacons, "defender" guards own beacons,
# "flanker" prioritises neutral beacons and approaches from the side.
var role: String = "attacker"
var personality: Dictionary = {}  # T350: an Elite pilot's {role, range_k, retreat_hp} (BotNames.ELITE_KIT)

var _target: Node3D = null
var _prev_target: Node3D = null  # T172: change detector for the reaction delay
var _react_timer: float = 0.0
var _threat: Node3D = null       # T169: who shot us last
var _threat_timer: float = 0.0
var _retaliate_cd: float = 0.0
var _beacons: Array = []
var _own_team: int = 1
var _claimed_beacon: Node = null   # beacon we told AIDirector we're heading to
var _look_delta: Vector2 = Vector2.ZERO
var _move_dir: Vector2 = Vector2.ZERO
var _firing: bool = false
var _ability_press: bool = false
var _reload_press: bool = false
var _strafe_timer: float = 0.0
var _strafe_sign: float = 1.0
var _burst_timer: float = BURST_FIRE
var _in_burst: bool = true
var _jitter: Vector2 = Vector2.ZERO
var _jitter_timer: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _stuck_timer: float = STUCK_CHECK
var _stuck_count: int = 0
var _escape_timer: float = 0.0
var _escape_vec: Vector2 = Vector2.RIGHT
var _avoid_zone:  Vector3 = Vector3(INF, 0.0, INF)  # stuck position to route around
var _avoid_timer: float = 0.0
var _target_refresh: float = 0.0
var _has_clear_shot: bool = false
var _los_timer: float = 0.0
var _los_blocked_time: float = 0.0  # seconds target has been LoS-blocked; drops target at 1s
var _rng: RandomNumberGenerator  # T98: seeded per-bot RNG; MP seed set by T104
var bot_id: int = 0  # T104: unique bot id set by Arena at spawn; used for seed derivation
var difficulty: int = -1  # T172: per-bot override (bot_eval); -1 = Game.settings bot_difficulty
## T589: balance runs only (tools/balance): "human" aims like a person -- Elite's play with HUMAN_AIM's
## aim. Calibrated on the user's recorded matches (tools/balance/aim_calibrate.py, 2026-11-29: 5795 shots):
## a human misses by about 1 m sideways at any range (median 4.9 deg under 25 m, 1.5 deg at 25-50, 0.7
## at 50+; bots 0.7 / 0.4 / 0.1), and twice as far on a target crossing the line of fire. T683 (three people's
## matches, 2026-12-30): under 80 m they do better than that, so err_m 0.9 -> 0.4 (~0.5 m at 20 m, 0.7 at 55).
var aim_model := ""
const HUMAN_AIM := {"err_m": 0.4, "err_per_m": 0.006, "lead": 0.5, "reaction": 0.30, "turn_scale": 3.0}
## T835 (user 2026-12-30: mortars are "incredibly difficult for humans to aim, so any balance number either makes them
## really strong when a bot uses them or lousy when a human does"): a bot's shell lands up to this far (m) off where its
## target stood -- sized so it does what a person's did in a recorded match, ~45% of a dead-on bot's damage a shell.
const LOB_MISS_M := 9.5
## FLAG: ELITE BOTS MISS ON PURPOSE HERE, the only place they do (T282: Elites make no deliberate aiming errors). The user
## accepted it for the mortar and dislikes the principle: false = Elite mortars land dead on again.
const ELITE_MORTARS_MISS := true
const LOB_MISS_ELITE_M := 7.0

func lob_miss() -> Vector3:
	var r := LOB_MISS_M
	if _level() >= 4 and aim_model != "human":
		r = LOB_MISS_ELITE_M if ELITE_MORTARS_MISS else 0.0
	return Vector3(0, 0, r * sqrt(_rng.randf())).rotated(Vector3.UP, _rng.randf() * TAU)

## T555: test harness only -- this bot flies a CLIENT's own mech, its input going to the server through
## the real path (Mech._maybe_forward_input). The game never sets it: bots are server-side (T40).
var drives_client := false

func _ready() -> void:
	_rng = RandomNumberGenerator.new()
	# M0.1: no randomize() -- that reseeds from system entropy and kills
	# determinism. The real per-bot seed arrives via set_mp_seed() in
	# Match._apply_bot_seeds(); bot_id makes each bot's stream distinct.
	_rng.seed = bot_id
	_think_n = THINK_EVERY - 1 - posmod(bot_id, THINK_EVERY)  # T525: deterministic phase, bots alternate
	add_to_group("ai_input_sources")
	call_deferred("_find_targets")

# T104: called by Match._apply_bot_seeds() on all peers to sync bot RNG.
func set_mp_seed(seed: int) -> void:
	_rng.seed = seed

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(Game):  # T847: at quit Game may be gone first
		Game.ai_director_clear_intent(get_parent())

func _preset() -> Dictionary:
	if aim_model == "human":
		if _human_preset.is_empty():  # Elite's play with HUMAN_AIM's aim
			_human_preset = DIFFICULTY_PRESETS[DIFFICULTY_PRESETS.size() - 1].duplicate()
			for k in ["lead", "reaction", "turn_scale"]:
				_human_preset[k] = HUMAN_AIM[k]
		return _human_preset
	var i: int = difficulty if difficulty >= 0 else Game.settings.get("bot_difficulty", 1)
	return DIFFICULTY_PRESETS[clampi(i, 0, DIFFICULTY_PRESETS.size() - 1)]

var _human_preset: Dictionary = {}

func _find_targets() -> void:
	_own_team = get_parent().get("team") if get_parent() != null else 1
	_beacons = get_tree().get_nodes_in_group("beacons")
	var roles: Array = ROLES_TEAM if _preset()["team"] else ROLES_SOLO
	role = roles[posmod(bot_id - 1, 100) % roles.size()]
	role = String(personality.get("role", role))  # T350
	# Re-evaluate target immediately when this bot takes damage (B26).
	var pawn := get_parent().get("pawn") as Node
	if pawn != null and pawn.has_signal("damaged"):
		pawn.damaged.connect(_on_pawn_damaged)
	if pawn != null and pawn.has_signal("damage_event"):
		pawn.damage_event.connect(_on_pawn_hit)  # T577: beams -> jink

## T577: a beam (laser / arc / flamer / T664 frost) on us keeps the jink going; one roll per engagement.
func _on_pawn_hit(_amount: float, source: Node) -> void:
	if not (source is LaserCannon or source is ArcWeapon or source is Flamer or source is FrostBeam):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _beam_seen > BEAM_FORGET_S:
		_beam_jink = _rng.randf() < _dodge_chance()
	_beam_seen = now
	if _beam_jink:
		_jink_t = JINK_HOLD_S

# T169: shot by someone other than our target -> turn on them now, unless we're about
# to finish the current target. Either way the attacker scores a bonus for a while.
# T172 (team presets): nearby teammates hear about the attacker too.
func _on_pawn_damaged() -> void:
	_hurt_frame = Engine.get_physics_frames()  # T635
	var pawn: Node = get_parent().get("pawn")
	var atk = pawn.get("last_attacker") if pawn != null else null  # untyped: may be freed
	if not _is_live_enemy(atk):
		_target_refresh = 0.0
		return
	if _preset()["team"] and pawn is Node3D:
		for ai in get_tree().get_nodes_in_group("ai_input_sources"):
			if ai == self or ai.get("_own_team") != _own_team or not ai.has_method("hear_threat"):
				continue
			var mate = ai.get_parent().get("pawn")
			if mate is Node3D and is_instance_valid(mate) \
					and (mate as Node3D).global_position.distance_to((pawn as Node3D).global_position) < HELP_RADIUS:
				ai.hear_threat(atk)
	_threat = atk
	_threat_timer = THREAT_MEMORY
	if _preset().get("juke", false) and _strafe_timer > 0.25:
		_strafe_sign = -_strafe_sign
		_strafe_timer = _rng.randf_range(0.4, 0.9)
	if atk == _target or _retaliate_cd > 0.0:
		return
	if _is_live_enemy(_target) and _hp_pct(_target) < FINISH_HP and _has_clear_shot:
		return
	_target = atk
	_target_refresh = 2.0
	_retaliate_cd = RETALIATE_CD
	_los_blocked_time = 0.0

## T172: a teammate within HELP_RADIUS is being shot by `atk`. Bonus it; re-pick now
## unless we're already trading shots with someone.
func hear_threat(atk) -> void:
	if not _is_live_enemy(atk):
		return
	_threat = atk
	_threat_timer = THREAT_MEMORY
	if not (_is_live_enemy(_target) and _has_clear_shot):
		_target_refresh = 0.0

func _is_live_enemy(m) -> bool:
	return m != null and is_instance_valid(m) and m.visible and not m.get("is_dead") \
		and _sees(m) and m.get("team") != _own_team

# T407 (HUMAN_FOUND: "How hard would it be for bots to sometimes see through stealth? ... something like
# \"Bot difficulty * how \"noisy\" you're being = likelihood to be noticed\""): each second a stealthed
# enemy within NOTICE_RANGE has a NOTICE_RATE[difficulty] x noise x closeness chance of being spotted;
# spotted, this bot can target it for NOTICE_HOLD_S. Noise: 1, +3 if it fired in the last second, +1 if
# it's moving at over half its walk speed. Calibration knobs (NEEDS_HUMAN).
const NOTICE_RATE := [0.0, 0.02, 0.05, 0.15, 0.15]  # per second, point blank, quiet -- Easy never
const NOTICE_RANGE := 40.0
const NOTICE_HOLD_S := 4.0
var _spotted := {}  # stealthed mech -> seconds this bot still sees it

func _sees(m) -> bool:
	return not m.get("is_stealthy") or float(_spotted.get(m, 0.0)) > 0.0

func _tick_noticing(bot_mech: Node3D, delta: float) -> void:
	for k in _spotted.keys():
		_spotted[k] = float(_spotted[k]) - delta
		if float(_spotted[k]) <= 0.0 or not is_instance_valid(k):
			_spotted.erase(k)
	var lvl: int = difficulty if difficulty >= 0 else int(Game.settings.get("bot_difficulty", 1))
	var rate: float = NOTICE_RATE[clampi(lvl, 0, NOTICE_RATE.size() - 1)]
	if rate <= 0.0:
		return
	for m in bot_mech.get_tree().get_nodes_in_group("mechs"):
		if m == bot_mech or not m.get("is_stealthy") or m.get("is_dead") or m.get("team") == _own_team or _spotted.has(m):
			continue
		var d := bot_mech.global_position.distance_to((m as Node3D).global_position)
		if d > NOTICE_RANGE:
			continue
		var noise := 1.0
		if Engine.get_physics_frames() - int(m.get("last_fired_frame")) < Engine.physics_ticks_per_second:
			noise += 3.0
		var v: Vector3 = m.get("velocity")
		if Vector2(v.x, v.z).length() > 0.5 * float(m.get("walk_speed")):
			noise += 1.0
		if _rng.randf() < rate * noise * (1.0 - d / NOTICE_RANGE) * delta:
			_spotted[m] = NOTICE_HOLD_S

func _hp_pct(m: Node) -> float:
	return clampf(m.health / maxf(float(m.get("max_health") if m.get("max_health") != null else 1.0), 1.0), 0.0, 1.0)

# High score = close + low HP + recent attacker (T169).
# T172 team presets: + in sight, + teammates already shooting it (focus fire).
# T219: distance 0.3/m (was 0.1): a fresh enemy 25 m off lost to a hurt one 60 m off by
# ~3 points and the +2 switching hysteresis kept the far one -- idle bots ignored who was
# closest. Full HP difference (12) now buys ~40 m, not 120 m.
const DIST_WEIGHT := 0.3

# T493 (HUMAN_FOUND 2026-11-18: "Bots do not switch targets if their chosen target is behind an obstacle
# and there are other valid targets nearby. They shouldn't switch constantly, but keeping their target
# behind a wall should not render them all impotent."): _check_los already dropped a target out of sight
# for 1 s (3 s with tactics) -- and the re-pick chose it straight back (the score barely weighs sight).
# The dropped one now scores HIDDEN_PENALTY less for HIDDEN_HOLD_S: someone in view wins; nobody else,
# and it's still the pick.
const HIDDEN_PENALTY := 25.0
const HIDDEN_HOLD_S := 4.0
var _hidden_drop: Node3D = null
var _hidden_drop_t := 0.0

func _score(from: Node3D, em: Node3D) -> float:
	var d := from.global_position.distance_to(em.global_position)
	var score := (1.0 - _hp_pct(em)) * 12.0 - d * DIST_WEIGHT
	if d < CLOSE_RANGE:  # T190: whoever walked up to us is the threat, LOS or not
		score += CLOSE_BONUS * (1.0 - d / CLOSE_RANGE)
	if em == _threat and _threat_timer > 0.0:
		score += THREAT_BONUS
	if em == _hidden_drop and _hidden_drop_t > 0.0:
		score -= HIDDEN_PENALTY  # T493
	if _preset()["team"]:
		if _los_to(from, em):
			score += VISIBLE_BONUS
		score += FOCUS_BONUS * mini(_mates_on(em), 3) * (2.0 if _plus() else 1.0)  # T520(e): Bots+ focus harder
	return score

# ---- T520(e) BOTS+ (user 2026-11-19: "A non-potato target bots+ mode could be interesting" / "8 good. Include
# everything that would make a significant difference, and if that uses too much CPU, we can tune it" / "simple
# solutions when they are sufficient"): Elite bots only. T688 (user 2026-12-10: "remove the toggle (interferes with
# the gauntlet, for one)"): was Settings SMARTER ELITES, off by default; now always on for Elite. Cost re-measured
# then: 6 v 6 Elite on Factory, physics tick 9.30 -> 9.82 ms (+0.5 ms, ~3% of a core at 60 Hz; T520 had +0.6).
# Uses what a player sees (tags + minimap: every unstealthed enemy's position). Pieces: harder focus fire,
# beacon judgement (no lone walk into an outnumbered beacon, defend an owned one under threat), re-pathing
# twice as often. (Its sidestep became T577's dodging, every tier by chance.)
const GUARD_COST := 4.0         # T840: beacon score off per enemy near it beyond our mates near it
const PLUS_DEFEND := 12.0       # beacon score on: ours, enemies near, none of ours headed there
const PLUS_NEAR_M := 30.0       # "near a beacon"
const DODGE_LOOK_S := 1.2       # how far ahead an incoming shot is checked
const DODGE_MISS_M := 3.0       # passing closer than this = dodge
const DODGE_S := 0.4            # how long the sidestep lasts
var _dodge_t := 0.0
var _dodge_vec := Vector2.ZERO
# T577 (user 2026-11-28: "Elites trying to sidestep homing rockets doesn't work, as those don't miss. They should
# still try to dodge other bullets." / "Elites should dodge to the limit of what the mechs can do. Chance to dodge
# on lower ones." / "Dodging lasers makes it harder to aim them, so jinking there is still useful."): every
# straight shot in flight (group "shots"; homing skipped) on a collision course is sidestepped when the mech can
# get clear in the time left (_reach: its walk speed + acceleration) -- Elite always, lower tiers by DODGE_CHANCE,
# rolled once per shot. A beam on the bot (laser / arc / flamer damage) -> it jinks: a new side every ~JINK_S.
const DODGE_CHANCE := [0.0, 0.15, 0.3, 1.0, 1.0]  # Easy .. Elite. ponytail: my numbers, tune here
const DODGE_CLEAR_M := 1.6  # a shot passing farther than this (x the mech's scale) off its center misses
const JINK_S := 0.3
const JINK_HOLD_S := 0.35  # each beam damage tick keeps the jink going this long
const BEAM_FORGET_S := 1.0  # a beam gap longer than this = a new engagement (a new roll)
var _dodge_rolled := {}  # shot instance id -> dodge it?
var _jink_t := 0.0
var _jink_flip := 0.0
var _jink_sign := 1.0
var _jink_vec := Vector2.ZERO
var _beam_seen := -10.0
var _beam_jink := false

# T522: an enemy Orbital Strike's ring (OrbitalStrike.pending, every peer) -- Medium+ bots inside it walk
# straight out from its center (the counterplay a player has: the ring shows where it lands).
const _Orbital := preload("res://scripts/OrbitalStrike.gd")
const STRIKE_MARGIN_M := 2.0

# T578 (user 2026-11-28: "Make bots smarter about indirect avoidance of orbital strikes (they will currently not
# walk towards it to get away when confined)"): the way out is the nearest WALKABLE point just outside the ring --
# of STRIKE_EXITS points round it, the shortest nav path wins (past the center if straight out is a dead end);
# _steer_to follows that path. Picked once per strike per bot (path queries are dear).
const STRIKE_EXITS := 12
var _strike_entry: Array = []
var _strike_exit := Vector3.INF

func _strike_escape(bot_mech: Node3D) -> Vector2:
	for e in _Orbital.pending:
		if int(e[3]) == _own_team:
			continue
		var c: Vector3 = e[0]
		var r := float(e[1]) + STRIKE_MARGIN_M
		var away := bot_mech.global_position - c
		away.y = 0.0
		if away.length() > r:
			continue
		if e != _strike_entry or _strike_exit == Vector3.INF:
			_strike_entry = e
			var nav := bot_mech.get_node_or_null("NavAgent") as NavigationAgent3D
			var map: RID = nav.get_navigation_map() if nav != null else RID()
			_strike_exit = strike_exit(bot_mech.global_position, c, r + 1.0,
				func(a: Vector3, b: Vector3) -> float: return _path_len(map, a, b))
		var mv := _steer_to(bot_mech, _strike_exit)
		return mv if mv != Vector2.ZERO else _to_move(bot_mech, away if away.length() > 0.1 else Vector3.RIGHT)
	_strike_entry = []
	return Vector2.ZERO

## T578: of STRIKE_EXITS points on the circle (radius r round c), the one with the shortest walk from `from`
## (path_len: Callable(from, to) -> meters, INF = no way there). Straight out is tried first, so it wins ties;
## with no way anywhere (no navmesh yet) it's straight out. Static + injectable: probe ai_strike.
static func strike_exit(from: Vector3, c: Vector3, r: float, path_len: Callable) -> Vector3:
	var away := from - c
	away.y = 0.0
	var a0 := atan2(away.z, away.x) if away.length() > 0.1 else 0.0
	var best := Vector3.INF
	var best_len := INF
	for i in STRIKE_EXITS:
		var a := a0 + TAU * float(i) / float(STRIKE_EXITS)
		var p := c + Vector3(cos(a), 0.0, sin(a)) * r
		p.y = from.y
		var l: float = path_len.call(from, p)
		if l < best_len - 0.01:
			best_len = l
			best = p
	if best == Vector3.INF:
		best = c + Vector3(cos(a0), 0.0, sin(a0)) * r
		best.y = from.y
	return best

## Walking meters from a to b on the nav map (INF: the path stops short of b); straight-line with no map.
static func _path_len(map: RID, a: Vector3, b: Vector3) -> float:
	if not map.is_valid():
		return a.distance_to(b)
	var path := NavigationServer3D.map_get_path(map, a, b, true)
	if path.size() < 2:
		return INF
	var end: Vector3 = path[path.size() - 1]
	if Vector2(end.x - b.x, end.z - b.z).length() > 2.0:
		return INF
	var l := 0.0
	for k in range(1, path.size()):
		l += path[k - 1].distance_to(path[k])
	return l

func _level() -> int:
	return difficulty if difficulty >= 0 else int(Game.settings.get("bot_difficulty", 1))

func _plus() -> bool:
	return _level() >= 3  # T834: Hard is the old Elite; only the skills differ

func _dodge_chance() -> float:
	return float(DODGE_CHANCE[clampi(_level(), 0, DODGE_CHANCE.size() - 1)])

## T577: meters sideways a mech gets in t seconds from standing (accelerating at a up to speed v).
static func _reach(t: float, v: float, a: float) -> float:
	if a <= 0.0 or t < v / a:
		return 0.5 * a * t * t if a > 0.0 else v * t
	return v * t - 0.5 * v * v / a

## T579 (user 2026-11-28: "make the smarter tiers grab beacons in passing when they're doing something else."):
## a Medium+ (tactics) bot steps onto a beacon not its team's within PASS_M -- not the one it heads for anyway,
## no enemy within PASS_FOE_M of it (T693) -- and holds it (PASS_HOLD_M) till it turns; mid-fight too (T696).
const PASS_M := 10.0
const PASS_HOLD_M := 2.5
# T693 (user 2026-12-10: "Quarry ... the middle beacon isn't taken, even when passing by."): an enemy within
# PLUS_NEAR_M (30 m) of the beacon called the grab off -- on Quarry that's the whole pit and its benches, so the
# center sat neutral ~64% of a match (the corners 15-30%). Only an enemy this close does now.
const PASS_FOE_M := 15.0
# T696 (user 2026-12-11: "Beacons are big enough that dodging within their perimeter is not hard. They can still
# dodge, just stay within the bounds, as a general rule."): a fight no longer calls the grab off (it was the one
# bypass left on every map: 15-53% of the bot-seconds near a center beacon). Fighting inside the ring keeps its
# own moves (strafe, dodge); past PASS_FIGHT_M from the middle (the ring is 6 m) it is steered back in.
const PASS_FIGHT_M := 4.5
# T703: a planted (toggle) anchor is let go when the target is this far past the guns' reach (or gone)
const ANCHOR_LEAVE_K := 1.15
const ANCHOR_BLIND_S := 2.0  # T706: planted this long with no clear shot -> let go
const ANCHOR_HOLD_S := 6.0   # T706: beacon modes -- the longest plant (the old 6 s timed anchor)
var _anchor_s := 0.0
var _anchor_blind_s := 0.0

func _passing_beacon(bot_mech: Node3D, has_target: bool) -> Node3D:
	if not _preset()["tactics"]:
		return null
	for b in _beacons:
		if not is_instance_valid(b) or b == _claimed_beacon or int(b.get("owner_team")) == _own_team:
			continue
		var d: Vector3 = (b as Node3D).global_position - bot_mech.global_position
		if Vector2(d.x, d.z).length() < PASS_M and _enemies_near((b as Node3D).global_position, PASS_FOE_M) == 0:
			return b
	return null

## Bots+: known enemies within PLUS_NEAR_M of a beacon.
func _enemies_near(p: Vector3, r: float = PLUS_NEAR_M) -> int:
	var n := 0
	for m in get_tree().get_nodes_in_group("mechs"):
		if _is_live_enemy(m) and p.distance_to((m as Node3D).global_position) < r:
			n += 1
	return n

func _mates_near(bot_mech: Node3D, p: Vector3) -> int:
	var n := 0
	for m in get_tree().get_nodes_in_group("mechs"):
		n += int(m != bot_mech and m.get("team") == _own_team and not m.get("is_dead")
				and (m as Node3D).global_position.distance_to(p) < PLUS_NEAR_M)
	return n

## An incoming straight shot that will pass within DODGE_MISS_M in the next DODGE_LOOK_S, that the mech can
## get clear of in time -> a sidestep (move input, local) across its path for DODGE_S. Server: the real shots.
func _check_dodge(bot_mech: Node3D) -> void:
	var chance := _dodge_chance()
	if chance <= 0.0:
		return
	if _dodge_rolled.size() > 512:
		_dodge_rolled.clear()  # ponytail: ids of long-gone shots; a live one just rolls again
	var p := bot_mech.global_position + Vector3.UP
	var mv: float = float(bot_mech.get("walk_speed"))
	var ma: float = float(bot_mech.get("turn_acceleration"))
	for s in get_tree().get_nodes_in_group("shots"):
		var pr := s as Projectile  # T642: typed reads (was s.get() x3 per shot per bot per tick); homing ones aren't Projectiles
		if pr == null or pr.team == _own_team:
			continue
		var v: Vector3 = pr._vel if pr._vel != Vector3.ZERO else -pr.global_transform.basis.z * pr.speed
		var rel := p - pr.global_position
		var vv := v.length_squared()
		if vv < 1.0:
			continue
		var t := rel.dot(v) / vv  # time of closest approach
		if t < 0.0 or t > DODGE_LOOK_S:
			continue
		var miss := (rel - v * t).length()
		if miss > DODGE_MISS_M or _reach(t, mv, ma) < DODGE_CLEAR_M * bot_mech.scale.x - miss:
			continue  # passes clear, or can't be got out of in time: no wasted step
		var id := (s as Node).get_instance_id()
		if not _dodge_rolled.has(id):
			_dodge_rolled[id] = _rng.randf() < chance
		if not _dodge_rolled[id]:
			continue
		var side := Vector3(-v.z, 0.0, v.x).normalized()
		if side.dot(rel) < 0.0:
			side = -side  # step out the way it's already off-center
		_dodge_vec = _to_move(bot_mech, side)
		_dodge_t = DODGE_S
		return

var _close_check := 0.0
var _close_seen: Node3D = null

func _nearest_enemy(from: Node3D) -> Node3D:
	var best: Node3D = null
	for em in get_tree().get_nodes_in_group("mechs"):
		if _is_live_enemy(em) and (best == null or from.global_position.distance_to(em.global_position) \
				< from.global_position.distance_to(best.global_position)):
			best = em
	return best

func _mates_on(em: Node) -> int:
	var n := 0
	for ai in get_tree().get_nodes_in_group("ai_input_sources"):
		if ai != self and ai.get("_own_team") == _own_team and ai.get("_target") == em:
			n += 1
	return n

# Picks the best target. Scans the live group, not a spawn-time list (T169: squad
# respawns and late bot takeovers were invisible to bots spawned earlier).
func _pick_best_target(from: Node3D) -> Node3D:
	var best: Node3D = null
	var best_score := -INF
	for em in get_tree().get_nodes_in_group("mechs"):
		if not _is_live_enemy(em):
			continue
		var score := _score(from, em)
		if score > best_score:
			best_score = score
			best = em
	if best != null and best.get("anchored") and _preset()["team"]:
		return _unplanted(from, best)
	return best

## T842: a planted (ANCHOR) mech takes a fifth of the damage (Mech.ANCHOR_DAMAGE_IN), so shoot someone else while
## there's someone else to shoot: the best one not planted, in sight and in range; else `planted` it is. In the recorded
## matches planted mechs soaked 25% of the Elites' fire, 5% of the players', nearly all with another enemy in sight.
func _unplanted(from: Node3D, planted: Node3D) -> Node3D:
	var reach := _fire_range(from)
	var best := planted
	var best_score := -INF
	for em in get_tree().get_nodes_in_group("mechs"):
		if not _is_live_enemy(em) or em.get("anchored") or from.global_position.distance_to(em.global_position) > reach \
				or not _los_to(from, em):
			continue
		var score := _score(from, em)
		if score > best_score:
			best_score = score
			best = em
	return best

## T189: nearest live teammate (bot or human) when the fight here is clearly lost on
## numbers -- 2+ more enemies than friends (self included) within OUTNUMBER_RADIUS; else
## null. A plain majority made the smaller team fall back all match and ball up.
func _fallback_ally(bot_mech: Node3D) -> Node3D:
	var pos := bot_mech.global_position
	var foes := 0
	var friends := 1
	var nearest: Node3D = null
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == bot_mech or m.get("is_dead") or not (m as Node3D).visible:
			continue
		var d: float = pos.distance_to((m as Node3D).global_position)
		if m.get("team") == _own_team:
			friends += int(d < OUTNUMBER_RADIUS)
			if nearest == null or d < pos.distance_to(nearest.global_position):
				nearest = m
		elif d < OUTNUMBER_RADIUS:
			foes += 1
	return nearest if foes >= friends + 2 else null

# T520(d) (user: bots "do a good job of targeting healers, but not of staying close to their own"): a
# hurt bot pulls toward a friendly Heron's repair ring, and a Heron keeps to the middle of its team.
const HEAL_SEEK_HP := 0.6     # under this share of health a bot seeks a Heron
const HEAL_SEEK_M := 60.0     # ... within this distance
const HEALER_GROUP_M := 80.0  # a Heron's "team" = living allies within this distance
const HEAL_PULL := 1.2        # weight of that pull in a fight (strafing is 0.9)

func _has_ability(m: Node, key: String) -> bool:
	var abs_ = m.get("_abilities")
	if not (abs_ is Array):
		return false
	for a in abs_:
		if a != null and a.get("effect_key") == key:
			return true
	return false

func _nearest_healer(bot_mech: Node3D) -> Node3D:
	var best: Node3D = null
	var bd := HEAL_SEEK_M
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == bot_mech or m.get("team") != _own_team or m.get("is_dead") or not (m as Node3D).visible:
			continue
		var d := bot_mech.global_position.distance_to((m as Node3D).global_position)
		if d < bd and _has_ability(m, "field_repair"):
			best = m
			bd = d
	return best

## The middle of our living mechs within HEALER_GROUP_M; x = INF when there are none.
func _allies_middle(bot_mech: Node3D) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == bot_mech or m.get("team") != _own_team or m.get("is_dead") or not (m as Node3D).visible:
			continue
		var p := (m as Node3D).global_position
		if bot_mech.global_position.distance_to(p) < HEALER_GROUP_M:
			sum += p
			n += 1
	return sum / n if n > 0 else Vector3(INF, 0.0, INF)

## T520(d): where this bot should keep close to -- a Heron if it's hurt, its team if it is a Heron.
func _heal_anchor(bot_mech: Node3D, own_hp_pct: float) -> Vector3:
	if not _preset()["team"]:
		return Vector3(INF, 0.0, INF)
	if _has_ability(bot_mech, "field_repair"):
		return _allies_middle(bot_mech)
	if own_hp_pct < HEAL_SEEK_HP:
		var h := _nearest_healer(bot_mech)
		if h != null:
			return h.global_position
	return Vector3(INF, 0.0, INF)

## T750 (user 2026-12-14, reworking T654's "slow mechs hunt while a quick teammate lives": "Don't go for an undefended
## beacon that a faster ally is moving toward, but the existence of faster allies should not negate it. Bots should
## communicate, choosing targets, based on move speed and location"): nobody is benched for being slow. A beacon with
## no enemy near it (BEATEN_FOE_M) is left to a teammate heading for it who gets there first -- walk time, not
## distance; bots read each other's claims, a human teammate counts when walking toward it. A slow mech whose beacons
## are all spoken for that way gets none and fights (T654's lean, now read off the map).
const BEATEN_FOE_M := 20.0
const HEADING_DOT := 0.8  # a human's walk this close to straight at the beacon = heading there

func _beaten_to(bot_mech: Node3D, b: Node3D) -> bool:
	var bp := b.global_position
	if _enemies_near(bp, BEATEN_FOE_M) > 0:
		return false  # defended: more guns help
	var pos := bot_mech.global_position
	var mine := Vector2(bp.x - pos.x, bp.z - pos.z).length() / maxf(float(bot_mech.get("base_walk_speed")), 0.1)
	if Game.ai_director_first_eta(b, _own_team, get_parent()) < mine:
		return true
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == bot_mech or m.get("team") != _own_team or m.get("is_dead") or m.get("_input_source") is AIInputSource:
			continue
		var mp := (m as Node3D).global_position
		var to := Vector2(bp.x - mp.x, bp.z - mp.z)
		var v: Vector3 = (m as CharacterBody3D).velocity
		var v2 := Vector2(v.x, v.z)
		if v2.length() > 0.5 and v2.normalized().dot(to.normalized()) > HEADING_DOT \
				and to.length() / maxf(float(m.get("base_walk_speed")), 0.1) < mine:
			return true
	return false

## T654: a live teammate to share the beacons with.
func _has_mate(bot_mech: Node3D) -> bool:
	for m in get_tree().get_nodes_in_group("mechs"):
		if m != bot_mech and m.get("team") == _own_team and not m.get("is_dead"):
			return true
	return false

## T654 (user 2026-12-09: "In a 1v1, defending beacons is a waste of time -- just stay out of range and go
## capture the others."): a defender with no live teammate plays attacker -- holding beats nobody when
## the enemy can walk round it to the rest.
func _pick_target_beacon(bot_mech: Node3D) -> Node:
	var r := role if role != "defender" or _has_mate(bot_mech) else "attacker"
	var best: Node = null
	var best_score := -INF
	# T189: every role pays the crowd penalty (2 bots per beacon free), so a team spreads
	# over the beacons instead of rushing one together (T172's shared attacker objective).
	var from: Vector3 = bot_mech.global_position
	for b in _beacons:
		if not is_instance_valid(b):
			continue
		# Skip beacons in the stuck zone.
		if _avoid_timer > 0.0 and \
				Vector2(b.global_position.x - _avoid_zone.x, b.global_position.z - _avoid_zone.z).length() < AVOID_RADIUS:
			continue
		var owner: int = b.get("owner_team") if b.get("owner_team") != null else -1
		var dist: float = from.distance_to(b.global_position)
		var priority: float
		match r:  # T654: a lone defender attacks
			"defender":
				if owner == _own_team:
					priority = 15.0
				elif owner == -1:
					priority = 3.0
				else:
					priority = 1.0
			"flanker":
				if owner == -1:
					priority = 14.0
				elif owner == 1 - _own_team:
					priority = 6.0
				else:
					continue
			_: # "attacker"
				if owner == _own_team:
					continue
				priority = 10.0 if owner == -1 else 5.0
		if owner != _own_team and _beaten_to(bot_mech, b):  # T750
			continue
		# T189: count the OTHER bots on it -- our own claim used to count against us, so a
		# bot flip-flopped between beacons; a small bonus keeps a claim unless clearly beaten.
		var others: int = Game.ai_director_intent_count(b, _own_team) - int(b == _claimed_beacon)
		# T611: two bots hold a beacon; a third (two teammates already nearer it) looks elsewhere. Elite's
		# penalty for a guarded enemy beacon (now GUARD_COST) outweighed the crowd penalty, so 3-4 bots piled onto
		# one free beacon (bot_spread 2.9-3.1); spare bots now push an enemy beacon or hunt (null = hunt).
		if others >= MAX_ON_BEACON and Game.ai_director_closer_claimers(b, _own_team, from, get_parent()) >= MAX_ON_BEACON:
			continue
		var crowd_penalty := maxf(0.0, float(others - 1)) * 5.0
		var score: float = priority - dist * 0.05 - crowd_penalty + (CLAIM_STICKY if b == _claimed_beacon else 0.0)
		if _plus():  # T520(e) beacon judgement
			var foes := _enemies_near(b.global_position)
			# T840: every guard counts, against the mates already there. The old flat -8, off once mates were merely on
			# their way, fed Elites one by one to a beacon three players sat on while two others stood empty all match
			score -= GUARD_COST * maxi(0, foes - _mates_near(bot_mech, b.global_position))
			if owner == _own_team and foes > 0 and others <= 0:
				score += PLUS_DEFEND
		if score > best_score:
			best_score = score
			best = b
	return best

# Register or update our beacon intent with the AIDirector.
func _claim_beacon(beacon: Node) -> void:
	if beacon == _claimed_beacon:
		return
	_claimed_beacon = beacon
	if beacon != null:
		Game.ai_director_set_intent(get_parent(), beacon, _own_team)
	else:
		Game.ai_director_clear_intent(get_parent())

## True when no collideable geometry lies between `from`'s eye and `em`'s center.
## Same PhysicsRayQueryParameters3D pattern as the weapon scripts.
func _los_to(from: Node3D, em: Node3D) -> bool:
	var eye: Vector3 = from.global_position + Vector3(0, 2.0, 0)
	var tgt: Vector3 = em.global_position + Vector3(0, 1.5, 0)
	var query := PhysicsRayQueryParameters3D.create(eye, tgt)
	query.exclude = from.get_exclude_rids()
	var result := from.get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return true
	# T172: the target's own parts count (its PhysicalShield is a child StaticBody3D;
	# shields read as walls, so shielded mechs were "unseen" point-blank)
	var col = result.get("collider")
	return col == em or (col is Node and em.is_ancestor_of(col))

func _check_los(bot_mech: Node3D) -> void:
	if _target == null or not is_instance_valid(_target) or not _target.visible:
		_has_clear_shot = false
		_los_blocked_time = 0.0
		return
	_has_clear_shot = _los_to(bot_mech, _target)
	if _has_clear_shot:
		_los_blocked_time = 0.0
	else:
		_los_blocked_time += LOS_INTERVAL
		# T172 tactics: hold the target 3 s (we chase it) instead of 1 s
		if _los_blocked_time >= (3.0 if _preset()["tactics"] else 1.0) and _hide_spot.x == INF:  # T635: not while hiding
			_hidden_drop = _target  # T493: the re-pick looks elsewhere first
			_hidden_drop_t = HIDDEN_HOLD_S
			_target = null
			_target_refresh = 0.0
			_los_blocked_time = 0.0

const NAV_REPLAN_M := 2.0  # T425: see _nav_next

# Returns the immediate nav-path waypoint toward goal_pos, or Vector3.ZERO if
# the navmesh is not ready yet (caller falls back to direct steering).
func _nav_next(bot_mech: Node3D, goal_pos: Vector3) -> Vector3:
	var nav_agent := bot_mech.get_node_or_null("NavAgent") as NavigationAgent3D
	if nav_agent == null:
		return Vector3.ZERO
	# T425: a new target_position = a new path query. Chasing a moving enemy set it every tick, so
	# each bot re-planned 60x a second (4 of the AI's 5.3 ms a tick on Badlands, T3500). Re-plan
	# when the goal has moved NAV_REPLAN_M or the old path is done; steering still aims at the
	# live goal once near it (_steer_to).
	var replan := NAV_REPLAN_M * (0.5 if _plus() else 1.0)  # T520(e): Bots+ re-paths twice as often
	if nav_agent.target_position.distance_squared_to(goal_pos) > replan * replan \
			or nav_agent.is_navigation_finished():
		nav_agent.target_position = goal_pos
	var next := nav_agent.get_next_path_position()
	# When no path exists yet (navmesh not baked or no route found),
	# get_next_path_position() returns the agent's current position.
	# Treat that as "not ready" and fall back to direct steering.
	if bot_mech.global_position.distance_to(next) < 1.0:
		return Vector3.ZERO
	return next

## World-space direction -> move input relative to the mech's aim basis.
func _to_move(bot_mech: Node3D, dir: Vector3) -> Vector2:
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return Vector2.ZERO
	var aim_basis: Basis = bot_mech.call("get_aim_basis")
	return Vector2(dir.dot(aim_basis.x), -dir.dot(-aim_basis.z)).normalized()

## Move input toward goal_pos along the nav path (direct steering until the navmesh is ready).
## T172: "arrived" = near the GOAL in plan view. A waypoint straight below/above (step
## riser) is < 1.5 m flat but > path_desired_distance in 3D, so the agent never advanced
## past it and the old `steer.length() > 1.5` check stood the bot still for good.
func _steer_to(bot_mech: Node3D, goal_pos: Vector3) -> Vector2:
	var to_goal := goal_pos - bot_mech.global_position
	to_goal.y = 0.0
	if to_goal.length() <= 1.5:
		return Vector2.ZERO
	var next := _nav_next(bot_mech, goal_pos)
	var steer: Vector3 = (next if next != Vector3.ZERO else goal_pos) - bot_mech.global_position
	steer.y = 0.0
	return _to_move(bot_mech, steer if steer.length() > 0.3 else to_goal)

# Runs at physics rate: Mech._handle_look consumes _look_delta once per physics
# tick, so computing it here (with the fixed physics delta) keeps bot turn speed
# independent of render frame rate. Also keeps per-tick RNG draws deterministic.
func _physics_process(delta: float) -> void:
	if not Game.prof_on:  # T165 profiling shim
		_physics_process_impl(delta)
		return
	var t0 := Time.get_ticks_usec()
	_physics_process_impl(delta)
	Game.prof_add("ai", Time.get_ticks_usec() - t0)

func _primary(bot_mech: Node) -> Node:
	for w in bot_mech.get_weapons():
		if is_instance_valid(w):
			return w
	return null

## T169: fire out to half the longest weapon's range (snipers/rockets reach), never under the old 50 m.
## T172 tactics: the weapon's real reach (projectiles expire at range).
func _fire_range(bot_mech: Node) -> float:
	var tactics: bool = _preset()["tactics"]
	var floor_m := 0.0 if tactics else ENGAGE_DIST + 15.0
	var r := 0.0
	for w in bot_mech.get_weapons():
		if is_instance_valid(w) and "range" in w:
			# T339: a lock (built only inside the weapon's range, T334) is reason enough to fire
			var reach := float(w.range) * (0.95 if tactics or w.get("requires_lock") == true else 0.5)
			# T417 (HUMAN_FOUND: "Normal-level bot shoots missile launcher when out of range."): the
			# 50 m floor never reaches past the weapon itself (missile LT 30 m, shotgun 40 m)
			r = maxf(r, minf(maxf(reach, floor_m), float(w.range) * 0.95))
	return r

## T172: distance a bot with this weapon fights from (shotgun close, sniper far).
func _pref_range(w: Node) -> float:
	if w == null:
		return 30.0
	if "pellet_count" in w:
		return 9.0
	return clampf(float(w.range) * 0.45, 10.0, 60.0) * float(personality.get("range_k", 1.0))  # T350

## T172: where to aim -- target center plus `lead` x its motion over the shot's flight time.
## Homing (lock) weapons and beams don't lead.
func _aim_point(bot_mech: Node3D, w: Node, lead: float) -> Vector3:
	var c: Vector3 = _target.call("center_mass") if _target.has_method("center_mass") else _target.to_global(Vector3.UP)  # T319
	if lead <= 0.0 or w == null or not ("projectile_speed" in w) or w.requires_lock:
		return c
	var spd: float = maxf(float(w.projectile_speed), 1.0)
	var v: Vector3 = _target.get("velocity") if _target.get("velocity") != null else Vector3.ZERO
	var muzzle: Vector3 = bot_mech.global_position + Vector3.UP * 2.0
	var p := c
	for i in 2:
		p = c + v * (muzzle.distance_to(p) / spd) * lead
	return p

const THINK_EVERY := 2  # T525: ticks between movement decisions -- calibration knob (1 = every tick)
var _think_n := 0  # T525: phase set from bot_id in _ready

func _physics_process_impl(delta: float) -> void:
	# T40: bots run server-only; clients receive mech state via replication, not AI.
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server() and not drives_client:
		return
	var bot_mech: Node3D = get_parent().get("pawn")
	if bot_mech == null:
		_look_delta = Vector2.ZERO
		_move_dir   = Vector2.ZERO
		_firing     = false
		return

	var preset: Dictionary = _preset()
	var tactics: bool = preset["tactics"]
	_tick_noticing(bot_mech, delta)  # T407
	_threat_timer -= delta
	_retaliate_cd -= delta
	_react_timer -= delta
	# T190: an enemy stepping in close forces a re-pick now, not at the next 2 s refresh
	_close_check -= delta
	if _close_check <= 0.0:
		_close_check = 0.25
		var near := _nearest_enemy(bot_mech)
		if near != null and bot_mech.global_position.distance_to(near.global_position) >= CLOSE_RANGE:
			near = null
		if near != null and near != _target and near != _close_seen:
			_target_refresh = 0.0  # once per close arrival; hysteresis may still keep the old target
		_close_seen = near
	# Refresh target periodically or when current target is no longer valid.
	_target_refresh -= delta
	if _target_refresh <= 0.0 or not is_instance_valid(_target) or not _target.visible:
		_target_refresh = 2.0
		var new_target := _pick_best_target(bot_mech)
		if new_target != null and new_target != _target and _is_live_enemy(_target):
			# Hysteresis: switch only for a clearly better target (+2 score; the old
			# `* 1.25` made switching easier, not harder, for the usual negative scores).
			if _score(bot_mech, new_target) <= _score(bot_mech, _target) + 2.0 \
					and not (_preset()["team"] and _target.get("anchored") and not new_target.get("anchored")):  # T842
				new_target = _target
		_target = new_target

	# Periodically check line-of-sight to target.
	_los_timer -= delta
	if _los_timer <= 0.0:
		_los_timer = LOS_INTERVAL
		_check_los(bot_mech)
	_hidden_drop_t = maxf(0.0, _hidden_drop_t - delta)  # T493

	var has_target: bool = _target != null and is_instance_valid(_target) and _target.visible and _sees(_target)
	if not has_target:
		_target = null
	# T172: a new target costs a reaction delay before the first shot.
	if _target != _prev_target:
		_prev_target = _target
		if _target != null:
			_react_timer = float(preset["reaction"]) * (1.0 + 0.5 * _rng.randf())
	var sens: float = Game.settings.get("mouse_sensitivity", 0.003)
	var aim_jitter: float = preset["aim_jitter"]
	if aim_model == "human" and has_target:  # T589: ~err_m sideways at any range (uniform +-2x: median = 1x)
		var d_t: float = maxf(1.0, (_target.global_position - bot_mech.global_position).length())
		aim_jitter = 2.0 * atan((float(HUMAN_AIM["err_m"]) + float(HUMAN_AIM["err_per_m"]) * d_t) / d_t)
	var eff_turn: float = TURN_SPEED * preset["turn_scale"]
	var weapon := _primary(bot_mech)
	var fire_range := _fire_range(bot_mech)

	var angle_h := 0.0
	var dist := INF
	var aim_p := Vector3.ZERO

	if has_target:
		dist = (_target.global_position - bot_mech.global_position).length()
		aim_p = _aim_point(bot_mech, weapon, preset["lead"])
		var to_target := aim_p - bot_mech.global_position

		# Horizontal aim
		var to_flat := Vector3(to_target.x, 0.0, to_target.z)
		var h_dist  := to_flat.length()
		if h_dist > 0.01:
			to_flat = to_flat / h_dist
			angle_h = (-bot_mech.get_aim_basis().z).signed_angle_to(to_flat, Vector3.UP)
		angle_h += _jitter.x
		var max_turn_h: float = eff_turn * delta
		var turn_h: float = clamp(angle_h * 0.5, -max_turn_h, max_turn_h)
		_look_delta.x = -turn_h / sens

		# Vertical aim
		var cam_arm := bot_mech.get_node_or_null("Torso/CameraArm") as SpringArm3D
		var cam     := bot_mech.get_node_or_null("Torso/CameraArm/Camera3D") as Camera3D
		if cam_arm and cam:
			var cam_to_target := aim_p - cam.global_position
			var cam_h_dist: float = Vector2(cam_to_target.x, cam_to_target.z).length()
			var desired_pitch: float = atan2(cam_to_target.y, maxf(cam_h_dist, 0.01))
			var pitch_diff: float    = desired_pitch - cam_arm.rotation.x + _jitter.y
			var turn_v: float        = clamp(pitch_diff * 0.5, -eff_turn * delta, eff_turn * delta)
			_look_delta.y = -turn_v / sens
	else:
		_look_delta = Vector2.ZERO
		_firing = false
		if tactics and _can_charge(bot_mech):  # T619: a charger with nothing to fight faces down its path (a charge runs along the facing)
			var agent := bot_mech.get_node_or_null("NavAgent") as NavigationAgent3D
			if agent != null and not agent.is_navigation_finished():
				var to := agent.get_next_path_position() - bot_mech.global_position
				to.y = 0.0
				if to.length() > 0.5:
					var ang: float = (-bot_mech.get_aim_basis().z).signed_angle_to(to.normalized(), Vector3.UP)
					_look_delta.x = -clampf(ang * 0.5, -eff_turn * delta, eff_turn * delta) / sens

	var own_max_hp: float = maxf(bot_mech.get("max_health") if bot_mech.get("max_health") != null else 1.0, 1.0)
	var own_hp_pct: float = clampf(bot_mech.health / own_max_hp, 0.0, 1.0)
	# T525 (browser / potato: the bots' tick was ~1.5 ms of a 4.4 ms tick on the T3500): where to go is
	# decided every THINK_EVERY ticks per bot (bots on alternate phases); aim, fire, abilities, noticing
	# and the stuck check still run every tick
	_think_n += 1
	if _think_n >= THINK_EVERY:
		_think_n = 0
		if tactics:
			_update_rwf(weapon)  # T359: hold / press on / back off with a reload-while-firing gun
		var pickup := wanted_pickup(bot_mech, has_target, dist, fire_range, own_hp_pct, tactics)
		var think_dt := delta * THINK_EVERY
		if pickup != null:
			_move_dir = _steer_to(bot_mech, pickup.global_position)  # T352
		elif tactics and _hide_wanted(bot_mech):
			_move_dir = _hide_move(bot_mech)  # T635: into cover till the guns are back
		elif tactics:
			_move_dir = _tactical_move(bot_mech, has_target, dist, fire_range, weapon, own_hp_pct, think_dt)
		else:
			_move_dir = _legacy_move(bot_mech, has_target, dist, own_hp_pct, think_dt)
		if pickup == null:  # T579: a beacon in passing
			var pb := _passing_beacon(bot_mech, has_target)
			if pb != null:
				var to_b := pb.global_position - bot_mech.global_position
				var fl := Vector2(to_b.x, to_b.z).length()
				if has_target and _has_clear_shot and fl < PASS_FIGHT_M:
					pass  # T696: fighting in the ring -- its own moves stand while it stays inside
				else:
					_move_dir = _steer_to(bot_mech, pb.global_position) if fl > PASS_HOLD_M else Vector2.ZERO

	# Decay stuck-zone avoidance cooldown.
	if _avoid_timer > 0.0:
		_avoid_timer -= delta
		if _avoid_timer <= 0.0:
			_avoid_zone = Vector3(INF, 0.0, INF)

	# Stuck detection - if not making progress while moving, escape.
	# Tracks consecutive stuck events to escalate escape aggressiveness.
	_stuck_timer -= delta
	if _stuck_timer <= 0.0:
		_stuck_timer = STUCK_CHECK
		# T172: a third of the distance this mech should cover; the flat 0.5 m read every
		# mech under 1 m/s (Warhog 0.9, Everest 0.75) as permanently stuck.
		var stuck_dist: float = minf(STUCK_DIST, float(bot_mech.get("walk_speed")) * STUCK_CHECK * 0.35)
		# T489 (bot_rwf, caught with positions: a strafe that flips direction nets ~0 m in 0.5 s at full
		# speed, read as stuck, and the escape overrode the retreat): stuck = little net progress AND
		# little real (post-slide) speed -- shuffling isn't stuck, pushing into a wall is
		var real_v: Vector3 = (bot_mech as CharacterBody3D).get_real_velocity()
		if _move_dir != Vector2.ZERO and \
				bot_mech.global_position.distance_to(_last_pos) < stuck_dist and \
				Vector2(real_v.x, real_v.z).length() < float(bot_mech.get("walk_speed")) * 0.35:
			_stuck_count += 1
			_escape_timer = minf(ESCAPE_TIME * _stuck_count, ESCAPE_TIME_MAX)
			var side := 1.0 if _rng.randf() > 0.5 else -1.0
			if _stuck_count <= 1:
				# First escape: sideways strafe
				_escape_vec = Vector2(side, -0.3).normalized()
			elif _stuck_count <= 2:
				# Second escape: back up with a sideways component
				_escape_vec = Vector2(side * 0.4, 0.9).normalized()
			else:
				# Repeated stuck: fully random direction to break the oscillation
				var angle := _rng.randf_range(0.0, TAU)
				_escape_vec = Vector2(cos(angle), sin(angle))
				# Mark the entire area as a stuck zone so ALL nearby beacons are avoided
				_avoid_zone  = bot_mech.global_position
				_avoid_timer = AVOID_ZONE_TIME
				_claim_beacon(null)
			# Reset so we don't immediately re-trigger stuck detection
			_last_pos = bot_mech.global_position
		else:
			_stuck_count = maxi(0, _stuck_count - 1)
			_last_pos = bot_mech.global_position

	if _escape_timer > 0.0:
		_escape_timer -= delta
		_move_dir = _escape_vec
	if preset["tactics"]:  # T522: out of an enemy orbital strike's ring before it lands
		var out := _strike_escape(bot_mech)
		if out != Vector2.ZERO:
			_move_dir = out
	if _dodge_chance() > 0.0:  # T520(e) / T577: sidestep an incoming shot; jink under a beam
		if _dodge_t <= 0.0 and _think_n == 0:  # T642: on this bot's think ticks (every 2nd, phases staggered) --
			_check_dodge(bot_mech)              # the scan is bots x shots in flight: 0.39 ms a tick at all-MG 5v5
		if _dodge_t > 0.0:
			_dodge_t -= delta
			_move_dir = _dodge_vec
		elif _jink_t > 0.0:
			_jink_t -= delta
			_jink_flip -= delta
			if _jink_flip <= 0.0:
				_jink_flip = _rng.randf_range(JINK_S * 0.7, JINK_S * 1.3)
				_jink_sign = -_jink_sign
				var atk = bot_mech.get("last_attacker")
				var line: Vector3 = bot_mech.global_position - (atk as Node3D).global_position \
						if atk is Node3D and is_instance_valid(atk) else -bot_mech.global_transform.basis.z
				_jink_vec = _to_move(bot_mech, Vector3(-line.z, 0.0, line.x).normalized() * _jink_sign)
			_move_dir = _jink_vec

	_ability_press = false
	_reload_press = false
	if has_target:
		# Aim jitter - slow random drift that makes the bot miss occasionally
		_jitter_timer -= delta
		if _jitter_timer <= 0.0:
			_jitter_timer = _rng.randf_range(0.08, 0.18)
			_jitter = Vector2(_rng.randf_range(-aim_jitter, aim_jitter),
							  _rng.randf_range(-aim_jitter, aim_jitter))
		# Burst fire - shoot for BURST_FIRE seconds, pause for BURST_PAUSE x preset pause
		var pause: float = BURST_PAUSE * float(preset["pause"])
		if pause <= 0.0:
			_in_burst = true
		else:
			_burst_timer -= delta
			if _burst_timer <= 0.0:
				_in_burst = not _in_burst
				_burst_timer = BURST_FIRE if _in_burst else pause
		var lob: bool = weapon != null and weapon.get("lobs") == true  # T458: a mortar fires over cover
		var ready: bool = _in_burst and dist < fire_range and (_has_clear_shot or lob) and _react_timer <= 0.0
		if tactics:
			_firing = ready and _gun_mask(bot_mech, aim_p)  # T634: each gun on its own gate (T359 hold included)
		else:
			_fire_mask.clear()
			# Fire when aimed closely enough, in range, in burst window, and LOS is clear.
			_firing = ready and abs(angle_h) < AIM_THRESHOLD and (lob or weapon == null or weapon.requires_lock \
				or _muzzle_line_clear(bot_mech, weapon, aim_p))  # T524
	if tactics:
		_use_abilities(bot_mech, has_target and dist < fire_range, own_hp_pct, has_target, dist, fire_range)
		if not has_target:
			_reload_press = _wants_reload(bot_mech)

## T352 (HUMAN_FOUND 2026-11-08: "bots go for powerups but can't pick up coins"): a bot detours
## to a powerup close by -- a repair kit when hurt (Hard / Elite from further, even mid-fight), any
## other one when nothing is in range to fight. Coins are left for the players.
const PICKUP_SEEK_M := 25.0
const REPAIR_SEEK_M := 45.0

func wanted_pickup(bot_mech: Node3D, has_target: bool, dist: float, fire_range: float,
		own_hp_pct: float, tactics: bool) -> Node3D:
	var fighting := has_target and dist < fire_range
	var best: Node3D = null
	var best_d := INF
	for p in bot_mech.get_tree().get_nodes_in_group("pickups"):
		var kind: String = p.get("kind")
		if kind == "coin" or p.get("collected"):
			continue
		var reach := 0.0
		if kind == "repair":
			if own_hp_pct < 0.6:
				reach = REPAIR_SEEK_M if tactics else PICKUP_SEEK_M
			elif own_hp_pct < 0.95 and not fighting:
				reach = PICKUP_SEEK_M
		elif not fighting:
			reach = PICKUP_SEEK_M if tactics else PICKUP_SEEK_M * 0.6
		var d := bot_mech.global_position.distance_to((p as Node3D).global_position)
		if d < reach and d < best_d:
			best = p
			best_d = d
	return best

## T359 (Medium since T627; user 2026-11-08: bots "continue firing with reload-while-firing weapons that are empty ...
## should probably only be for hard and elite"; then "RWF bots shouldn't always wait until they are
## full, rather, be smart about it (press forward if enemy has low health, hide if enemy has a
## reload-while-empty weapon, burst for a few shots, etc.)"): with a REFILLING gun, Hard / Elite fire
## down to RWF_LOW, then hold fire until it's back to RWF_RESUME (a burst's worth, not full) -- unless
## the target is nearly dead (press on). While holding against a target with a FIXED (reload-when-
## empty) gun they also give ground (the retreat strafe), out of its next full magazine.
const RWF_LOW := 0.15
const RWF_RESUME := 0.4      # calibration knob
const RWF_FINISH_HP := 0.25  # target health share that's worth emptying the gun for
var rwf_hold := false
var rwf_cover := false

func _update_rwf(w: Node) -> void:
	rwf_cover = false
	# T627 (user 2026-12-03: "Firing in bursts (how easier bots are supposed to shoot) should not apply to harder
	# ones inherently. Fire when they have a clear shot, but don't stop shooting for no reason."): the hold reads as
	# bursts -- Hard / Elite fire a refilling gun right down (empty is its own reason); Medium keeps the hold
	if _level() >= 3:
		rwf_hold = false
		return
	if w == null or not is_instance_valid(w) or int(w.get("max_ammo")) <= 0 or int(w.get("magazine_type")) != 1:
		rwf_hold = false
		return
	var t_ok := _target != null and is_instance_valid(_target)
	if t_ok and float(_target.get("health")) < RWF_FINISH_HP * maxf(float(_target.get("max_health")), 1.0):
		rwf_hold = false  # nearly dead: press on
		return
	var frac := float(w.get("ammo")) / float(w.get("max_ammo"))
	if not rwf_hold and frac <= RWF_LOW:
		rwf_hold = true
	elif rwf_hold and frac >= RWF_RESUME:
		rwf_hold = false
	if rwf_hold and t_ok and _target.has_method("get_weapons"):
		for tw in _target.get_weapons():
			if is_instance_valid(tw) and int(tw.get("max_ammo")) > 0 and int(tw.get("magazine_type")) == 0:
				rwf_cover = true

## T635 (user 2026-12-05: "refilling weapons firing continuously while having a clear shot but *hiding* when low to
## minimize return damage is a good idea. The easiest example is missile: hide behind a wall, step out and empty the
## clip, step behind again if taking return fire. This shouldn't change firing strategy, but moving strategy based on
## ammunition and incoming fire."): Hard / Elite. Guns spent (none with a shot left: each reloading, empty, or a
## refilling one under HIDE_LOW) while shot in the last HIDE_HURT_S -> walk to the nearest spot a few meters off that
## the shooter can't see; stay till the guns are back (refilling ones at HIDE_BACK, reloads done) or HIDE_MAX_S, then
## fight as usual (step out, shoot). Firing is untouched. No cover in reach, or nobody shooting = no hiding.
const HIDE_LOW := 0.15
const HIDE_BACK := 0.9      # calibration knob
const HIDE_HURT_S := 2.0
const HIDE_MAX_S := 8.0     # calibration knob (a light rifle refills 1 round a second)
const HIDE_RINGS := [5.0, 9.0]
const HIDE_RETRY_S := 1.0   # after a search finds no cover
var _hide_spot := Vector3(INF, 0.0, INF)
var _hide_t := 0.0
var _hide_from: Node3D = null
var _hide_retry := 0
var _hurt_frame := -100000
var _cover_wall: Node3D = null  # T732: the Eiger wall it's hiding behind (it leaves when the wall drops)

func _hide_wanted(bot_mech: Node3D) -> bool:
	var now := Engine.get_physics_frames()
	if _hide_spot.x != INF:
		_hide_t += THINK_EVERY / float(Engine.physics_ticks_per_second)
		var walled := _cover_wall != null
		if (_guns_back(bot_mech) and not walled) or _hide_t > _hide_limit(bot_mech) or not _is_live_enemy(_hide_from) \
				or (walled and not (is_instance_valid(_cover_wall) and _cover_wall.is_in_group("walls"))):
			_cover_wall = null
			_hide_spot = Vector3(INF, 0.0, INF)
			_los_blocked_time = 0.0
			return false
		return true
	if _level() < 3 or now < _hide_retry or now - _hurt_frame > int(HIDE_HURT_S * Engine.physics_ticks_per_second):
		return false
	var spent := _guns_spent(bot_mech)
	var hurt: bool = float(bot_mech.get("health")) / maxf(float(bot_mech.get("max_health")), 1.0) \
			< float(personality.get("retreat_hp", 0.3))
	if not spent and not hurt:
		return false
	var atk = bot_mech.get("last_attacker")
	var from: Node3D = atk if _is_live_enemy(atk) else (_target if _is_live_enemy(_target) else null)
	if from == null:
		return false
	# T732: a standing Eiger wall in reach is the cover of choice -- and the only cover a hurt bot with guns left
	# takes (it stays HIDE_MAX_S, then fights again till it's hit again)
	_hide_spot = _wall_cover_spot(bot_mech, from)
	if _cover_wall == null and spent:
		_hide_spot = _cover_spot(bot_mech, from)
	if _hide_spot.x == INF:
		_hide_retry = now + int(HIDE_RETRY_S * Engine.physics_ticks_per_second)
		return false
	_hide_from = from
	_hide_t = 0.0
	return true

func _hide_move(bot_mech: Node3D) -> Vector2:
	var to := _hide_spot - bot_mech.global_position
	to.y = 0.0
	if is_instance_valid(_cover_wall):  # T732: not in the navmesh, so a path runs into it -- round its nearer end
		var via := _wall_detour(_cover_wall, bot_mech.global_position, _hide_spot)
		if via.x != INF:
			return _to_move(bot_mech, via - bot_mech.global_position)
	if to.length() < 1.8:  # _steer_to "arrives" 1.5 m short; round a wall's end that's the difference
		return _to_move(bot_mech, to) if to.length() > 0.3 else Vector2.ZERO
	return _steer_to(bot_mech, _hide_spot)

func _ammo_share(w: Node) -> float:
	return float(w.get("ammo")) / maxf(float(w.get("max_ammo")), 1.0)

## T725 (HUMAN_FOUND: "Bots with patience don't get out of the line of fire correctly, instead just jinking."): a
## charging gun short of a firing charge (the HIDE_CHARGED its shot gate wants) has no shot either -- a Patience bot
## under fire takes cover while it charges and steps out with a full one.
const HIDE_CHARGED := 0.9

func _charging(w: Node) -> bool:
	return w.has_method("get_charge_progress") and float(w.get_charge_progress()) < HIDE_CHARGED

func _guns_spent(bot_mech: Node3D) -> bool:
	for w in bot_mech.get_weapons():
		if is_instance_valid(w) and not w.get("_reloading") and int(w.get("ammo")) > 0 \
				and (int(w.get("magazine_type")) != 1 or _ammo_share(w) > HIDE_LOW) and not _charging(w):
			return false
	return true

func _guns_back(bot_mech: Node3D) -> bool:
	for w in bot_mech.get_weapons():
		if is_instance_valid(w) and (w.get("_reloading") or (int(w.get("magazine_type")) == 1 and _ammo_share(w) < HIDE_BACK) \
				or _charging(w)):
			return false
	return true

## T725: how long a hide may last -- HIDE_MAX_S, or the time a charging gun still needs (Patience: 12 s full).
func _hide_limit(bot_mech: Node3D) -> float:
	var t := HIDE_MAX_S
	for w in bot_mech.get_weapons():
		if is_instance_valid(w) and _charging(w):
			t = maxf(t, (HIDE_CHARGED - float(w.get_charge_progress())) * float(w.get("max_charge_time")) + 0.5)
	return t

## T635: the navmesh spot on HIDE_RINGS around the bot (inner ring first) whose mech-center and top are both out of
## `from`'s eye line, the shortest walk away (a spot just behind a long wall can be a long way round); INF when none.
func _cover_spot(bot_mech: Node3D, from: Node3D) -> Vector3:
	var map: RID = bot_mech.get_world_3d().navigation_map
	var space := bot_mech.get_world_3d().direct_space_state
	var pos := bot_mech.global_position
	var eye := from.global_position + Vector3(0, 2.0, 0)
	var ex: Array[RID] = []
	ex.append_array(bot_mech.get_exclude_rids())
	ex.append_array(from.get_exclude_rids())
	var best := Vector3(INF, 0.0, INF)
	var best_d := INF
	for r in HIDE_RINGS:
		for i in 8:
			var a := TAU * i / 8.0
			var p := NavigationServer3D.map_get_closest_point(map, pos + Vector3(cos(a), 0.0, sin(a)) * float(r))
			var flat := Vector2(p.x - pos.x, p.z - pos.z).length()
			if flat > float(r) + 2.0 or flat >= best_d or absf(p.y - pos.y) > 3.0:
				continue
			if _unseen(space, eye, p, ex):
				var path := NavigationServer3D.map_get_path(map, pos, p, true)
				var d := 0.0
				for k in range(1, path.size()):
					d += path[k - 1].distance_to(path[k])
				if path.size() > 1 and d < best_d and d <= float(r) * 2.0 + 4.0:
					best = p
					best_d = d
		if best.x != INF:
			break
	return best

## T732 (HUMAN_FOUND 2026-12-12: "Bots should see eiger walls and hide behind them."): the nearest navmesh spot just
## behind a standing wall (either team's: it stops everything both ways) within WALL_COVER_R, on its far side from
## `from` and out of its eye line; INF when none.
const WALL_COVER_R := 12.0
const WALL_BEHIND := 1.8

func _wall_cover_spot(bot_mech: Node3D, from: Node3D) -> Vector3:
	var map: RID = bot_mech.get_world_3d().navigation_map
	var space := bot_mech.get_world_3d().direct_space_state
	var pos := bot_mech.global_position
	var eye := from.global_position + Vector3(0, 2.0, 0)
	var ex: Array[RID] = []
	ex.append_array(bot_mech.get_exclude_rids())
	ex.append_array(from.get_exclude_rids())
	var best := Vector3(INF, 0.0, INF)
	_cover_wall = null
	for w in bot_mech.get_tree().get_nodes_in_group("walls"):
		var wp: Vector3 = (w as Node3D).global_position
		if Vector2(wp.x - pos.x, wp.z - pos.z).length() > WALL_COVER_R:
			continue
		var n: Vector3 = (w as Node3D).global_transform.basis.z
		n.y = 0.0
		n = n.normalized()
		if n.dot(from.global_position - wp) > 0.0:
			n = -n
		var p := NavigationServer3D.map_get_closest_point(map, wp + n * WALL_BEHIND)
		if absf(p.y - wp.y) < 4.0 and _unseen(space, eye, p, ex) and pos.distance_to(p) < pos.distance_to(best):
			best = p
			_cover_wall = w
	return best

static func _unseen(space: PhysicsDirectSpaceState3D, eye: Vector3, p: Vector3, ex: Array[RID]) -> bool:
	for h in [1.5, 2.8]:
		var q := PhysicsRayQueryParameters3D.create(eye, p + Vector3(0, h, 0))
		q.exclude = ex
		if space.intersect_ray(q).is_empty():
			return false
	return true

## Where to head on the way round wall `w` from `pos` to `spot` on its far side: out of its span sideways (toward the
## end nearer the way), then round to the far side; INF once there (then straight to `spot`). A mech is ~2 m wide, so
## the line from its center clearing the wall's end isn't enough: WALL_CLEAR of room.
const WALL_CLEAR := 1.4

static func _wall_detour(w: Node3D, pos: Vector3, spot: Vector3) -> Vector3:
	var c := w.global_position
	var ax := w.global_transform.basis.x
	ax.y = 0.0
	ax = ax.normalized()
	var n := w.global_transform.basis.z
	n.y = 0.0
	n = n.normalized()
	if n.dot(spot - c) < 0.0:
		n = -n
	var side := n.dot(pos - c)
	if side > 0.3:
		return Vector3(INF, 0.0, INF)
	var half: float = float(w.get("wall_size").x) * 0.5 + WALL_CLEAR
	var along := ax.dot(pos - c)
	if absf(along) < half:
		var end := signf(ax.dot(spot - c) + along) if ax.dot(spot - c) + along != 0.0 else 1.0
		return c + ax * end * (half + 0.5) + n * side
	return c + ax * along + n * WALL_BEHIND

## T750 (user 2026-12-14: "Standing on a beacon to defend it doesn't usually make sense. Humans almost never contest
## beacons; there's usually not enough cover to make that effective. Eiger can defend them, when the skill recharge is
## high enough, but generally beacon strategy is cap then take cover. Remember that heavies have much bigger guns,
## too."): where to go for `beacon` -- not ours: onto it (capture). Ours (a defender holding it): a watch spot off the
## ring with a line of fire onto it, out of the threat's sight if one is in reach -- the threat is the nearest live
## enemy, else the enemy spawn; a longer gun watches from further (WATCH_REACH of its range). An Eiger-style mech
## with WALL_HOLD_CHARGES walls ready holds the ring itself.
const WATCH_REACH := 0.6
const WATCH_MIN_M := 10.0  # off the ring (Beacon.CIRCLE_RADIUS 6) with room
const WATCH_MAX_M := 22.0
const WATCH_EVERY_S := 3.0
const WALL_HOLD_CHARGES := 1  # calibration knob
var _watch := Vector3(INF, 0.0, INF)
var _watch_b: Node = null
var _watch_at := -100000

func _beacon_goal(bot_mech: Node3D, beacon: Node3D) -> Vector3:
	if int(beacon.get("owner_team")) != _own_team or _wall_hold(bot_mech):
		return beacon.global_position
	var now := Engine.get_physics_frames()
	if _watch_b != beacon or _watch.x == INF or now - _watch_at > int(WATCH_EVERY_S * Engine.physics_ticks_per_second):
		_watch_b = beacon
		_watch_at = now
		_watch = _watch_spot(bot_mech, beacon)
	return _watch

func _wall_hold(bot_mech: Node3D) -> bool:
	var ch = bot_mech.get("_ability_charges")
	return ch is Dictionary and ch.has("wall") and int(ch["wall"][0]) >= WALL_HOLD_CHARGES

func _watch_spot(bot_mech: Node3D, beacon: Node3D) -> Vector3:
	var bp := beacon.global_position
	var threat := Vector3(INF, 0.0, INF)
	var near := _nearest_enemy(bot_mech)
	if near != null:
		threat = near.global_position
	else:
		var arena := get_tree().get_first_node_in_group(&"nav_source")
		if arena != null and arena.has_method("spawn_points"):
			var sp: Array = arena.call("spawn_points", 1 - _own_team)
			if not sp.is_empty():
				threat = sp[0]
	var map: RID = bot_mech.get_world_3d().navigation_map
	var space := bot_mech.get_world_3d().direct_space_state
	var ex: Array[RID] = []
	ex.append_array(bot_mech.get_exclude_rids())
	if near != null:
		ex.append_array(near.get_exclude_rids())
	var pos := bot_mech.global_position
	var reach := clampf(_fire_range(bot_mech) * WATCH_REACH, WATCH_MIN_M, WATCH_MAX_M)
	var best := bp
	var best_s := INF
	for r in [WATCH_MIN_M, reach]:
		for i in 12:
			var a := TAU * i / 12.0
			var p := NavigationServer3D.map_get_closest_point(map, bp + Vector3(cos(a), 0.0, sin(a)) * float(r))
			var off := Vector2(p.x - bp.x, p.z - bp.z)
			if off.length() < WATCH_MIN_M - 2.0 or absf(p.y - bp.y) > 6.0:
				continue
			var rim := bp + Vector3(off.x, 0.0, off.y).normalized() * 3.0 + Vector3(0, 1.0, 0)  # the ring's near side
			var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 2.0, 0), rim)
			q.exclude = ex
			if not space.intersect_ray(q).is_empty():
				continue  # no line of fire onto the ring
			var score := Vector2(p.x - pos.x, p.z - pos.z).length()
			if threat.x != INF and not _unseen(space, threat + Vector3(0, 2.0, 0), p, ex):
				score += 25.0  # in the open
			if score < best_s:
				best_s = score
				best = p
	return best

## Pre-T172 movement (Easy..Medium): beacon routing, back off when crowded, flee when low.
func _legacy_move(bot_mech: Node3D, has_target: bool, dist: float, own_hp_pct: float, delta: float) -> Vector2:
	var role_retreat_dist := RETREAT_DIST * (1.5 if role == "defender" else 1.0)
	if own_hp_pct < 0.20 and has_target:
		return _to_move(bot_mech, bot_mech.global_position - _target.global_position)
	if has_target and dist < role_retreat_dist:
		_claim_beacon(null)
		return Vector2(0.0, 1.0)
	var beacon := _pick_target_beacon(bot_mech)
	_claim_beacon(beacon)
	if beacon != null:
		return _steer_to(bot_mech, _beacon_goal(bot_mech, beacon))  # T750
	if has_target:
		# All beacons owned - circle-strafe and fight.
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = _rng.randf_range(1.5, 3.0)
			_strafe_sign  = 1.0 if _rng.randf() > 0.5 else -1.0
		if dist > minf(ENGAGE_DIST, _fire_range(bot_mech) * 0.9):  # T417: a short gun closes in to its reach
			return Vector2(0.0, -1.0)
		return Vector2(_strafe_sign, -0.3).normalized()
	var near := _nearest_enemy(bot_mech)  # T285: no beacons (death match) -> hunt
	if near != null:
		_search_pos = near.global_position
	return _steer_to(bot_mech, near.global_position if near != null else _search_goal(bot_mech))  # T653

## T653 (T651's bot check: in death match, bots stood still whenever every enemy was cloaked -- 20% of
## their time against Cesh): with no enemy in sight, search -- where one was last seen (never where a
## cloaked one really is), then patrol: our beacons in beacon modes, else the enemy spawns and the middle.
const SEARCH_REACHED_M := 6.0
var _search_pos := Vector3.INF

func _search_goal(bot_mech: Node3D) -> Vector3:
	var pos := bot_mech.global_position
	if _search_pos != Vector3.INF and Vector2(_search_pos.x - pos.x, _search_pos.z - pos.z).length() > SEARCH_REACHED_M:
		return _search_pos
	var spots: Array = []
	for b in _beacons:
		if is_instance_valid(b):
			spots.append((b as Node3D).global_position)
	var arena := get_tree().get_first_node_in_group(&"nav_source")
	if spots.is_empty() and arena != null and arena.has_method("spawn_points"):
		spots = (arena.call("spawn_points", 1 - _own_team) as Array).duplicate()
		var own: Array = arena.call("spawn_points", _own_team)
		if not spots.is_empty() and not own.is_empty():
			spots.append((spots[0] + own[0]) * 0.5)
	_search_pos = spots[_rng.randi() % spots.size()] if not spots.is_empty() else pos
	return _search_pos

## T172 (Hard, Elite). In a fight: hold the weapon's preferred range and strafe (slow
## projectiles miss a sidestepping mech), keep capturing a contested objective underfoot,
## back off when hurt. Target out of sight: chase it. Otherwise: objective beacon, with
## the pack (wait when far ahead), or hunt the nearest enemy once every beacon is ours.
func _tactical_move(bot_mech: Node3D, has_target: bool, dist: float, fire_range: float,
		weapon: Node, own_hp_pct: float, delta: float) -> Vector2:
	var beacon := _pick_target_beacon(bot_mech)
	_claim_beacon(beacon)
	var pos := bot_mech.global_position
	if has_target:
		_search_pos = _target.global_position  # T653: last seen
	var ally: Node3D = _fallback_ally(bot_mech) if _preset()["team"] else null
	var anchor := _heal_anchor(bot_mech, own_hp_pct)  # T520(d)
	var far_from_anchor: bool = anchor.x != INF and pos.distance_to(anchor) > Mech.FIELD_R * 0.7
	if has_target and _has_clear_shot and dist < fire_range * 1.1:
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = _rng.randf_range(0.5, 1.4)
			_strafe_sign = 1.0 if _rng.randf() > 0.5 else -1.0
		var to_t := _target.global_position - pos
		to_t.y = 0.0
		to_t = to_t.normalized()
		var side := Vector3(-to_t.z, 0.0, to_t.x) * _strafe_sign
		if beacon != null and beacon.get("owner_team") != _own_team:
			var to_b: Vector3 = beacon.global_position - pos
			to_b.y = 0.0
			if to_b.length() < 10.0:  # capture while fighting: stay on the circle
				return _to_move(bot_mech, to_b.normalized() + side * 0.6) if to_b.length() > 2.0 else _to_move(bot_mech, side)
		var pref := _pref_range(weapon)
		var radial := 0.0
		if not _muzzle_clear:  # T524: the eye sees over the crest, the gun doesn't -- step up to it
			radial = 1.0
		var retreat := own_hp_pct < float(personality.get("retreat_hp", 0.3)) or ally != null or rwf_cover  # T189: outnumbered -> give ground too; T359
		if retreat:
			radial = -1.0
		elif not _muzzle_clear:
			pass  # T524: keep closing in (set above)
		elif dist < pref * 0.7:
			radial = -0.6
		elif dist > pref * 1.15 and beacon == null:
			radial = 1.0
		var ahead := to_t
		var to_own: bool = not retreat and beacon != null and beacon.get("owner_team") != _own_team
		if radial > 0.0 and to_own:
			radial = 0.0  # T837: on to the beacon, round the wall (one path a think: T425)
		elif radial > 0.0:  # T837: closing in goes round what's in the way, not into it
			var step := _nav_next(bot_mech, _target.global_position)
			if step != Vector3.ZERO and absf(step.y - pos.y) < 4.0:  # not while it's off the navmesh (a jump)
				ahead = pos.direction_to(Vector3(step.x, pos.y, step.z))
		var move := ahead * radial + side * 0.9
		# T189: fight on the way to your own objective. Everyone shares the focus target, so
		# range-keeping on it alone pulled the whole team into one clump.
		if to_own:
			var nxt := _nav_next(bot_mech, beacon.global_position)  # around walls, not into them
			var to_obj: Vector3 = (nxt if nxt != Vector3.ZERO else beacon.global_position) - pos
			to_obj.y = 0.0
			move += to_obj.normalized()
		if far_from_anchor:  # T520(d): into the Heron's ring / back to the team
			var to_a := anchor - pos
			to_a.y = 0.0
			move += to_a.normalized() * HEAL_PULL
		return _to_move(bot_mech, move)
	# T840: with a beacon to take it goes on there; a target slipping behind a wall used to pull it off after him
	var to_take: bool = beacon != null and beacon.get("owner_team") != _own_team
	if has_target and not _has_clear_shot and dist < CHASE_DIST and not to_take:
		return _steer_to(bot_mech, _target.global_position)
	var goal: Vector3 = _beacon_goal(bot_mech, beacon) if beacon != null else Vector3(INF, 0.0, INF)  # T750
	if beacon == null:
		var near := _nearest_enemy(bot_mech)
		if near != null:
			_search_pos = near.global_position
		goal = near.global_position if near != null else _search_goal(bot_mech)  # T653
	if ally != null and pos.distance_to(ally.global_position) > 15.0:
		return _steer_to(bot_mech, ally.global_position)  # T189: regroup only when outnumbered
	if far_from_anchor:
		return _steer_to(bot_mech, anchor)  # T520(d)
	return _steer_to(bot_mech, goal)

## T172 tactics: only pull the trigger when the shot can land -- aim within a body
## width of the (led) target, a lock for lock weapons, a full Patience charge.
# T524 (user 2026-11-19: "I saw a bot shooting a laser into a shallow hill. If it was human, its crosshair
# would probably have been clear, but its weapons are lower and were occluded. Make sure they're drawing
# sight lines perfectly."): the eye line (_los_to, 2 m up) can clear a crest the gun can't. A shot also
# needs the line from the weapon's muzzle to the aim point clear (the target / its shield don't count);
# lobbed (mortar) and lock-on shots are exempt. Cached MUZZLE_CHECK_TICKS; a blocked gun with a clear
# eye line steps the bot toward the target (_tactical_move) to clear the crest.
const MUZZLE_CHECK_TICKS := 4
var _muzzle_clear := true  # the first gun's line (_tactical_move steps up to clear it)
var _muzzle_cache := {}    # T634: each gun's own cached line -- weapon -> [ticks left, clear]

func _muzzle_line_clear(bot_mech: Node3D, w: Node, aim_p: Vector3) -> bool:
	var c: Array = _muzzle_cache.get(w, [0, true])
	c[0] -= 1
	if c[0] <= 0:
		var mz = w.get("muzzle_local")
		var from: Vector3 = (w as Node3D).to_global(mz) if mz is Vector3 else (w as Node3D).global_position
		from = w.call("shot_origin", from)  # a barrel in a wall sees nothing of it (a ray from inside doesn't hit)
		var q := PhysicsRayQueryParameters3D.create(from, aim_p)
		q.exclude = bot_mech.get_exclude_rids()
		var hit := bot_mech.get_world_3d().direct_space_state.intersect_ray(q)
		var col = hit.get("collider")
		c = [MUZZLE_CHECK_TICKS, hit.is_empty() or (is_instance_valid(_target) and (col == _target or (col is Node and _target.is_ancestor_of(col))))]
		if _muzzle_cache.size() > 8:
			_muzzle_cache.clear()  # guns swapped out (re-armed): drop the stale ones
		_muzzle_cache[w] = c
	if w == _primary(bot_mech):
		_muzzle_clear = c[1]
	return c[1]

## T634 (user 2026-12-05, on T627: "The problem was firing a machine gun in bursts from 10m while having a clear
## shot the entire time"): one trigger fired every gun on the FIRST gun's gate, so its missing lock, charge-up,
## blocked muzzle or T359 refill hold stopped the guns beside it too (a Patience + machine gun bot fired 1 round in
## 11 s at 10 m; a rifle's refill hold burst the machine gun next to it). Each gun now has its own gate; the mech
## fires the ones marked here (InputSource.fire_mask).
var _fire_mask: Array = []

func fire_mask() -> Array:
	return _fire_mask

func _gun_mask(bot_mech: Node3D, aim_p: Vector3) -> bool:
	_fire_mask.clear()
	var any := false
	for w in bot_mech.get_weapons():
		var ok: bool = is_instance_valid(w) and _shot_worth_taking(bot_mech, w, aim_p) \
				and not (rwf_hold and int(w.get("magazine_type")) == 1)
		_fire_mask.append(ok)
		any = any or ok
	return any

func _shot_worth_taking(bot_mech: Node3D, w: Node, aim_p: Vector3) -> bool:
	if w == null:
		return false
	if w.requires_lock:
		var lt = bot_mech.get("locked_target")
		return lt != null and is_instance_valid(lt)
	if w.has_method("get_charge_progress") and w.get_charge_progress() < 0.9:
		return false
	if w.get("lobs") != true and not _muzzle_line_clear(bot_mech, w, aim_p):
		return false  # T524
	var cam: Camera3D = bot_mech.get("camera")
	if cam == null or aim_model == "human":  # T589: a person fires while still settling (the recordings' error is at shots)
		return true
	var to_p := aim_p - cam.global_position
	var miss := sin((-cam.global_transform.basis.z).angle_to(to_p)) * to_p.length()
	var scale: float = _target.global_transform.basis.get_scale().x
	return miss < 0.9 * scale + to_p.length() * 0.01

## T172 tactics: jump-heal when it heals in full (or when hurt in a fight), cloak to
## ambush or escape. Presses only off cooldown (each press is a sync-log event).
func _use_abilities(bot_mech: Node3D, fighting: bool, own_hp_pct: float, has_target := false,
		dist := INF, fire_range := 0.0) -> void:
	var cds: Dictionary = bot_mech.get("_ability_cooldowns")
	var active: Dictionary = bot_mech.get("_ability_active_timers")
	var dt := bot_mech.get_physics_process_delta_time()  # T706: planted clocks run through the press lockout too
	var anchored_now: bool = bool(bot_mech.get("anchored"))
	_anchor_s = _anchor_s + dt if anchored_now else 0.0
	_anchor_blind_s = _anchor_blind_s + dt if anchored_now and not _has_clear_shot else 0.0
	for ab in bot_mech.get("_abilities"):
		var key: String = ab.effect_key
		if cds.get(key, 0.0) > 0.0 or active.get(key, 0.0) > 0.0:
			continue
		match key:
			"jump_heal":
				_ability_press = bot_mech.health <= bot_mech.max_health - Mech.JUMP_HEAL or (fighting and own_hp_pct < 0.6) \
					or jump_travel_wanted(bot_mech, has_target, own_hp_pct)  # T520(b)
			"stealth":
				_ability_press = stealth_wanted(bot_mech, has_target, dist, fire_range, own_hp_pct)
			"charge":
				_ability_press = charge_wanted(bot_mech, has_target, dist)
			"anchor":  # T430: plant when trading shots in range with a clear line; T703 (a toggle): a press flips
				# it, so press only to change state -- unplant once the target is gone or well out of reach
				# T706 (round 3: planted bots stalled ~50% of their lives, beacons swap 8 -> 2): also let go after
				# ANCHOR_BLIND_S with no clear shot, and in beacon modes after ANCHOR_HOLD_S planted (the old timed plant)
				var planted: bool = bool(bot_mech.get("anchored"))
				if not planted:
					_ability_press = has_target and _has_clear_shot and dist <= fire_range
				else:
					_ability_press = not has_target or dist > fire_range * ANCHOR_LEAVE_K or _anchor_blind_s > ANCHOR_BLIND_S \
						or (not _beacons.is_empty() and _anchor_s > ANCHOR_HOLD_S)
			"avalanche":  # T680: an enemy it would land on -- steered at through the windup (get_move_direction)
				var at := avalanche_target(bot_mech)
				_ability_press = at.is_finite()
				if _ability_press:
					_aval_at = at
					_aval_steer_until = Engine.get_physics_frames() + int(Mech.AVAL_WINDUP_S * Engine.physics_ticks_per_second) + 2
			"field_repair":  # T455: when it or an ally in reach is hurt
				_ability_press = field_repair_wanted(bot_mech, own_hp_pct, fighting)
			"wall":  # T663: cover in a ranged trade on / near a beacon, or hurt under fire; T674 charges spaced WALL_GAP_TICKS
				_ability_press = wall_wanted(bot_mech, has_target, dist, own_hp_pct, fire_range) \
						and Engine.get_physics_frames() - _last_wall_frame > WALL_GAP_TICKS
				if _ability_press:
					_last_wall_frame = Engine.get_physics_frames()
			"dash":  # T454: in a gunfight, burst along whatever it's strafing; charges spaced DASH_GAP_TICKS
				_ability_press = fighting and has_target and dist <= fire_range \
						and Engine.get_physics_frames() - _last_dash_frame > DASH_GAP_TICKS
				if _ability_press:
					_last_dash_frame = Engine.get_physics_frames()
		if _ability_press and key in ["jump_heal", "dash", "avalanche"]:
			var dir: Vector3 = (_aval_at - bot_mech.global_position) if key == "avalanche" else bot_mech.velocity
			if lands_in_hazard(bot_mech, Vector2(dir.x, dir.z), LEAP_CHECK_M):
				_ability_press = false
				_aval_at = Vector3.INF

## T690: a leap, dash or jump heading over ground that kills (Caldera's lava, MapScene.hazard_at) -- along `dir`
## (none: straight up, lands here) every 2 m out to `reach`. 2 of 9 lava deaths jumped the column ring.
const LEAP_CHECK_M := 16.0  # m: past the farthest (AVALANCHE's ~14 m; Pegasus ~11; a dash)

static func lands_in_hazard(bot_mech: Node3D, dir: Vector2, reach: float) -> bool:
	var map: Node = bot_mech.get_tree().get_first_node_in_group("map_scene")
	if map == null:
		return false
	var p := Vector2(bot_mech.global_position.x, bot_mech.global_position.z)
	if dir.length() < 0.5:
		return map.hazard_at(p.x, p.y)
	var d := dir.normalized()
	var s := 2.0
	while s <= reach:
		if map.hazard_at(p.x + d.x * s, p.y + d.y * s):
			return true
		s += 2.0
	return false

## T680 (user: "This should help fix the closing-the-distance issue"): AVALANCHE at the nearest enemy no farther
## off than the leap's carry plus 3/4 of the stomp's reach. Through the windup the bot steers at it -- or stands
## still when it's already inside that 3/4 reach, leaping straight up to land on the spot (a bot backing off leapt
## away from an enemy 6 m off). Vector3.INF: none.
const AVAL_CARRY_M := Mech.AVAL_FWD * 2.0 * Mech.AVAL_UP / 20.0  # m along the ground (project gravity 20)
var _aval_at := Vector3.INF
var _aval_steer_until := 0

static func avalanche_target(bot_mech: Node3D) -> Vector3:
	var best := Vector3.INF
	var best_d := AVAL_CARRY_M + 0.75 * Mech.STOMP_R
	for m in bot_mech.get_tree().get_nodes_in_group("mechs"):
		if m.get("team") == bot_mech.get("team") or m.get("is_dead") or float(m.get("health")) <= 0.0:
			continue
		var to: Vector3 = (m as Node3D).global_position - bot_mech.global_position
		var d := Vector2(to.x, to.z).length()
		if d <= best_d:
			best_d = d
			best = (m as Node3D).global_position
	return best

## Torso-relative move (as _move_dir) toward the avalanche mark; none when it's close enough to leap straight up.
func _aval_move() -> Vector2:
	var me := get_parent().get("pawn") as Node3D
	if me == null or not is_instance_valid(me):
		return _move_dir
	var to := _aval_at - me.global_position
	to.y = 0.0
	if to.length() <= 0.75 * Mech.STOMP_R:
		return Vector2.ZERO
	var b: Basis = (me.get("torso") as Node3D).global_transform.basis
	var dir := to.normalized()
	return Vector2(dir.dot(b.x), -dir.dot(-b.z)).normalized()

## T455: repair when it's hurt in a fight, or an ally in reach is down to 70% or less.
static func field_repair_wanted(bot_mech: Node3D, own_hp_pct: float, fighting: bool) -> bool:
	if own_hp_pct < 0.6 and fighting:
		return true
	for m in bot_mech.get_tree().get_nodes_in_group("mechs"):
		if m != bot_mech and m.get("team") == bot_mech.get("team") and float(m.get("health")) > 0.0 \
				and float(m.get("health")) <= 0.7 * float(m.get("max_health")) \
				and m.global_position.distance_to(bot_mech.global_position) <= Mech.FIELD_R:
			return true
	return false

## T663 (user 2026-12-09: the WALL "Lets slow heavies hold beacons on open maps (Giza, Glacier) against snipers"):
## an Eiger raises it trading shots at range (its target past WALL_RANGE_M, inside its guns' reach, a clear line)
## on or near a beacon, or hurt and hit just now -- only with its aim on the target, as the wall goes up along the
## aim, and never with the target closer than the wall would stand (it would go up behind them).
const WALL_RANGE_M := 25.0
const WALL_BEACON_M := 12.0  # "on or near a beacon": twice the capture ring (Beacon.CIRCLE_RADIUS)
const WALL_HURT := 0.5
const WALL_HURT_S := 1.5     # "under fire": damaged this recently
const WALL_AIM_RAD := 0.3
const WALL_GAP_TICKS := 180  # T674: 3 s -- the second charge goes up once the fight has moved, not stacked on the first
var _last_wall_frame := -100000

func wall_wanted(bot_mech: Node3D, has_target: bool, dist: float, own_hp_pct: float, fire_range: float) -> bool:
	if not has_target or not _has_clear_shot or dist < Mech.WALL_AHEAD + 2.0:
		return false
	var to := _target.global_position - bot_mech.global_position
	to.y = 0.0
	var fwd: Vector3 = -(bot_mech.get_aim_basis() as Basis).z
	fwd.y = 0.0
	if to.length() < 0.01 or fwd.angle_to(to) > WALL_AIM_RAD:
		return false
	if own_hp_pct < WALL_HURT and Engine.get_physics_frames() - _hurt_frame < int(WALL_HURT_S * Engine.physics_ticks_per_second):
		return true
	if dist < WALL_RANGE_M or dist > fire_range:
		return false
	for b in _beacons:
		if is_instance_valid(b):
			var d: Vector3 = (b as Node3D).global_position - bot_mech.global_position
			if Vector2(d.x, d.z).length() < WALL_BEACON_M:
				return true
	return false

const DASH_GAP_TICKS := 90  # T454: 1.5 s at 60 Hz -- a bot doesn't spend both dash charges at once
var _last_dash_frame := -100000

## Presses spaced CHARGE_GAP_TICKS (T769: the charge stays on, see charge_wanted).
const CHARGE_GAP_TICKS := 60
## T837 (user 2026-12-30: "Taurus got stuck while charging on Quarry."): no charge the same way again (within ~45 deg)
## this close to where a wall stopped the last one -- it walks round first.
const CHARGE_WALL_M := 4.0
const CHARGE_WALL_DOT := 0.7
var _last_charge_frame := -100000

## T520(b) (user: Elites "Should be using jump to get to beacons faster" -- "ignore ledges"): a
## Pegasus with nothing to fight, healthy, heading to a beacon 35 m+ off hops toward it (the jump
## carries the move direction at ~3.75x walking: ~20 m a hop vs ~6 walking). Open ground only.
const JUMP_TRAVEL_M := 35.0
const JUMP_TRAVEL_HP := 0.7

func jump_travel_wanted(bot_mech: Node3D, has_target: bool, own_hp_pct: float) -> bool:
	if has_target or own_hp_pct < JUMP_TRAVEL_HP or _move_dir.length() < 0.5 or not is_instance_valid(_claimed_beacon):
		return false
	if not (bot_mech as CharacterBody3D).is_on_floor():
		return false
	return bot_mech.global_position.distance_to((_claimed_beacon as Node3D).global_position) > JUMP_TRAVEL_M

## T619: the mech has CHARGE (an array of one or two: no cache, a respawn can change the mech)
func _can_charge(bot_mech: Node) -> bool:
	for ab in bot_mech.get("_abilities"):
		if ab.effect_key == "charge":
			return true
	return false

## T769 (user 2026-12-15: "Taurus bots turn off charge sometimes, they should use it continually like a human would
## (no penalty anyway)."): going anywhere or fighting, a Taurus bot keeps CHARGE on -- sets off as soon as it can and
## never pulls up; it steers by its facing like a player (turns cost speed, Mech._charge_steer), and after an impact
## ends one it sets off again.
func charge_wanted(bot_mech: Node3D, has_target: bool, _dist: float) -> bool:
	if Engine.get_physics_frames() - _last_charge_frame < CHARGE_GAP_TICKS:
		return false
	if bot_mech.get("lunging"):  # on (or still rolling to a stop from an impact): never the pull-up press
		return false
	if bot_mech.global_position.distance_to(bot_mech.get("lunge_wall_at")) < CHARGE_WALL_M \
			and (bot_mech.call("_lunge_facing") as Vector3).dot(bot_mech.get("lunge_wall_dir")) > CHARGE_WALL_DOT:
		return false
	var want := has_target or _move_dir.length() > 0.5
	if want:
		_last_charge_frame = Engine.get_physics_frames()
	return want

## T295 (HUMAN_FOUND 2026-11-05 late: "Cesh bots should use stealth more intelligently"): cloak
## for a reason, not whenever a fight is on (24 s on, 24 s off) -- to close in on a target still
## out of range, to shake an enemy lock (built or building), to slip away hurt, or to cross open
## ground to a beacon the team doesn't hold. Trading shots in range at good health: stay visible.
const STEALTH_CLOSE_K := 2.5     # approach: target within this x weapon range, not yet in range
const STEALTH_LOCK_PROGRESS := 0.4
const STEALTH_BEACON_M := Vector2(25.0, 90.0)
const STEALTH_WATCH_M := 70.0  # T520(c): an enemy this near the bot or the beacon makes the run worth a cloak

func stealth_wanted(bot_mech: Node3D, has_target: bool, dist: float, fire_range: float,
		own_hp_pct: float) -> bool:
	if own_hp_pct < 0.4 and has_target:
		return true
	if has_target and dist > fire_range and dist < fire_range * STEALTH_CLOSE_K:
		return true
	for m in get_tree().get_nodes_in_group("mechs"):
		if m == bot_mech or not _is_live_enemy(m):
			continue
		if m.get("locked_target") == bot_mech:
			return true
		if m.get("_lock_candidate") == bot_mech and float(m.get("lock_progress")) >= STEALTH_LOCK_PROGRESS:
			return true
	if not has_target and is_instance_valid(_claimed_beacon) and _claimed_beacon.get("owner_team") != _own_team:
		var d := bot_mech.global_position.distance_to(_claimed_beacon.global_position)
		if d <= STEALTH_BEACON_M.x or d >= STEALTH_BEACON_M.y:
			return false
		# T520(c) (user: Elites "stealth right from the start"): every bot's first beacon run fired
		# this -- a cloak spent on empty ground. Only with a live enemy within STEALTH_WATCH_M of the
		# bot or the beacon (positions are known, like a player's tags + minimap: T520 rule)
		var bp: Vector3 = (_claimed_beacon as Node3D).global_position
		for m in get_tree().get_nodes_in_group("mechs"):
			if m != bot_mech and _is_live_enemy(m) and (bot_mech.global_position.distance_to(m.global_position) < STEALTH_WATCH_M \
					or bp.distance_to(m.global_position) < STEALTH_WATCH_M):
				return true
	return false

## T172 tactics: top up a fixed magazine below half while nothing is in sight.
func _wants_reload(bot_mech: Node) -> bool:
	for w in bot_mech.get_weapons():
		if is_instance_valid(w) and w.max_ammo > 0 and w.magazine_type == 0 \
				and not w.is_reloading() and w.ammo < w.max_ammo * 0.5:
			return true
	return false

func get_move_direction() -> Vector2:
	if Engine.get_physics_frames() <= _aval_steer_until and get_parent() != null:
		return _aval_move()  # T680
	return _move_dir

func get_look_delta() -> Vector2:
	# Drain on read (same pattern as PlayerInputSource/NetworkInputSource) so a
	# turn impulse is never applied twice if a tick ever reads without a fresh write.
	var d := _look_delta
	_look_delta = Vector2.ZERO
	return d

func is_firing_primary() -> bool:
	return _firing

func is_ability_pressed() -> bool:
	return _ability_press

func is_reload_pressed() -> bool:
	return _reload_press
