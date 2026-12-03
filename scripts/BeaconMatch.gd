class_name BeaconMatch
extends "res://scripts/Match.gd"
# Drain model: both teams start at score_limit (1300 in Arena.tscn since T597: ~4.7 min bot matches).
# Each tick the team holding fewer beacons loses points.
# First to 0 loses.

@export var score_tick_rate: float = 1.0   # seconds between drain ticks
@export var points_per_tick: int = 10

var beacons: Array = []
var _tick_timer: float = 0.0
# T285 death match (Arena sets these before start): no beacons, so nothing drains; the match
# ends on elimination (Arena.on_player_eliminated) or at time_limit, where time_out_winner
# (Arena: more mechs left, -1 = draw) decides.
var deathmatch := false
var time_out_winner: Callable = func() -> int: return -1

func start() -> void:
	super.start()
	scores = [score_limit, score_limit]

func register_beacon(beacon: Node) -> void:
	beacons.append(beacon)
	beacon.captured.connect(_on_beacon_captured)

func _tick(delta: float) -> void:
	_tick_timer += delta
	if _tick_timer < score_tick_rate:
		return
	_tick_timer -= score_tick_rate
	_drain_tick()

func _drain_tick() -> void:
	var a := _count_beacons(0)
	var b := _count_beacons(1)
	var per_beacon := int(points_per_tick * 0.25)   # each captured beacon drains opponent slowly
	if per_beacon < 1:
		per_beacon = 1
	if a > 0:
		scores[1] = max(0, scores[1] - per_beacon * a)
	if b > 0:
		scores[0] = max(0, scores[0] - per_beacon * b)
	if multiplayer.has_multiplayer_peer() and Game.mp_live:  # T159/V52 stream gate
		for p in Game.stream_peers():  # T511
			_sync_scores.rpc_id(p, scores[0], scores[1], elapsed)

# T40: clients receive score updates here for HUD display; win evaluation stays server-only.
# T285: the match clock rides along (a client's Match never ticks: the HUD countdown).
@rpc("authority", "unreliable_ordered")
func _sync_scores(s0: int, s1: int, t: float) -> void:
	scores[0] = s0
	scores[1] = s1
	elapsed = t

func _check_win() -> void:
	if time_limit > 0.0 and elapsed >= time_limit:
		_end_match(time_out_winner.call())
		return
	for i in scores.size():
		if scores[i] <= 0:
			_end_match(1 - i)
			return

func _count_beacons(team: int) -> int:
	var n := 0
	for b in beacons:
		if b.owner_team == team:
			n += 1
	return n

func _on_beacon_captured(new_team: int) -> void:
	print("[Match] Beacon captured by team %d  |  A:%d  B:%d  neutral:%d" % [
		new_team, _count_beacons(0), _count_beacons(1),
		beacons.size() - _count_beacons(0) - _count_beacons(1)
	])
