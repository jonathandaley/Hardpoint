extends Node
# T230 probe (HUMAN_FOUND_ISSUES 2026-11-04: "two bots got stuck in the forest in sydney,
# and didn't move for a long time. They were both big"): two Everest bots (the slowest,
# 1.25 scale) dropped in Sydney's west park, everyone else frozen, head for the beacons
# and must get clear of the trees: each ends >= MIN_M from its drop point after RUN_S.
# Before T230 one pinned itself on a trunk's face for ~45 s (corner-cut waypoint, slow
# slide along the face): ~10 m in 40 s.
# T659 (flaked 1 suite run in ~41: bot 1 13.4 m): not a trunk pin (stuck count 0) -- a map
# powerup (Arena.spawn_map_powerup: an unseeded random navmesh point every 10 s) landed within
# the bots' 25 m pickup reach and pulled bot 1 back into the park. Now: no map powerups; the
# frozen mechs get an inert InputSource (B126 / B133) on a deck out of sight; the two bots are
# held still until the navmesh is ready, then get fresh AIs with fixed seeds, so the 40 s run is
# the same every time; a fail prints where each bot went, its goal and its stuck escapes.
# Note: the old 0.8 m box trunks put back no longer fail it either (old probe 28.8 / 29.8 x6, this
# one 24.4-28.2 / 28.3 over 9 seeds): bot 0 bumps the trunk at (-76, 8) and gets off it.

const RUN_S := 40.0
const MIN_M := 18.0  # Everest 0.75 m/s x 40 s = 30 m on a clear run
const Lobby := preload("res://scripts/Lobby.gd")
const InputSource := preload("res://scripts/InputSource.gd")
const DECK_Y := -200.0  # the frozen mechs stand here: below the map, out of sight

func _fail(msg: String) -> void:
	push_error("[probe] bot_park: " + msg)

func _inert(m: Node) -> void:
	var src: Node = InputSource.new()
	add_child(src)
	m.call("set_input_source", src)

## T659: a fresh AI for `m`'s bot player -- the old one ran for however many ticks the start took
## (its stuck checks fired on the held mech), and the match seed is random per run.
func _fresh_ai(m: Node, seed_v: int) -> Node:
	var old: Node = null
	for p in get_tree().get_nodes_in_group("ai_input_sources"):
		if p.get_parent().get("pawn") == m:
			old = p
	var player: Node = old.get_parent()
	var ai := Node.new()
	ai.set_script(old.get_script())
	ai.set("bot_id", old.get("bot_id"))
	ai.set("difficulty", old.get("difficulty"))
	ai.set("personality", old.get("personality"))
	player.remove_child(old)
	old.free()
	player.add_child(ai)
	ai.call("set_mp_seed", seed_v)
	player.set("input_source", ai)
	m.call("set_input_source", ai)
	return ai

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.mp_active_match["roster"] = []
	Game.loadout["team_size"] = 3
	Game.loadout["map_def"] = load("res://resources/maps/City.tres")
	Game.setup_sp_match()
	var md: Resource = load("res://resources/mechs/Everest.tres")
	var rng := RandomNumberGenerator.new()
	rng.seed = 230
	for e in Game.mp_active_match["roster"]:
		e["squad"] = [{"mech": md.resource_path, "weapons": Lobby.bot_weapon_paths(md, rng)}]
	var arena: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child.call_deferred(arena)
	for i in 2:
		await get_tree().process_frame
	if arena.get("_start_pick_open"):
		arena.get("hud").squad_slot_selected.emit(0)
		arena.get("hud").spawn_selected.emit(0)
	arena.set("powerup_every_s", 100000.0)  # T659: none (they spawn at random spots)
	var deck := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 2, 200)
	cs.shape = box
	deck.add_child(cs)
	arena.add_child(deck)
	deck.global_position = Vector3(0, DECK_Y - 1.0, 0)
	var bots: Array = []
	var n := 0
	for t in 2:
		for m in arena.get("_team_mechs")[t]:
			m.invincible = true
			_inert(m)  # the bots too, until the navmesh is ready
			if t == 0 and bots.size() < 2 and m != arena.get("player_mech"):
				bots.append(m)
			else:
				m.global_position = Vector3(-50.0 + 20.0 * n, DECK_Y, 0.0)
				n += 1
	if bots.size() < 2:
		_fail("found %d team-0 bots" % bots.size())
		get_tree().quit(0)
		return
	var drops := [Vector3(-76, 0.5, 6), Vector3(-72, 0.5, 9)]
	for k in bots.size():
		(bots[k] as Node3D).global_position = drops[k]
	var region: NavigationRegion3D = arena.get("_nav_region")
	for i in 3000:
		if region != null and region.navigation_mesh.get_polygon_count() > 0 and not region.is_baking():
			break
		await get_tree().physics_frame
	for i in 30:  # settle on the ground at the drops
		await get_tree().physics_frame
	var ais: Array = []
	for k in bots.size():
		(bots[k] as Node3D).global_position = drops[k]
		ais.append(_fresh_ai(bots[k], 659 + k))
	var start := Engine.get_physics_frames()
	var escapes := [0, 0]
	var was_esc := [false, false]
	var trail := [[], []]  # every 5 s: where it was
	for i in int(RUN_S * 60.0):
		await get_tree().physics_frame
		for k in bots.size():
			var esc: bool = float(ais[k].get("_escape_timer")) > 0.0
			if esc and not was_esc[k]:
				escapes[k] += 1
			was_esc[k] = esc
			if i % 300 == 299:
				var p: Vector3 = (bots[k] as Node3D).global_position
				trail[k].append("(%.0f, %.0f)" % [p.x, p.z])
	var got: Array = []
	for k in bots.size():
		var b: Node3D = bots[k]
		var d: float = Vector2(b.global_position.x - drops[k].x, b.global_position.z - drops[k].z).length()
		got.append("%.1f" % d)
		if d < MIN_M:
			var ag: NavigationAgent3D = b.get_node("NavAgent")
			var bc = ais[k].get("_claimed_beacon")
			_fail("Everest bot %d only %.1f m from its park drop after %.0f s (at %s; goal %s, beacon %s, next waypoint %s; %d stuck escapes, stuck count %d; every 5 s: %s; ran %d ticks)" % [
					k, d, RUN_S, b.global_position, ag.target_position, bc.name if bc != null else "-",
					ag.get_next_path_position(), escapes[k], ais[k].get("_stuck_count"), " ".join(trail[k]),
					Engine.get_physics_frames() - start])
	print("[probe] bot_park done (moved %s m in %.0f s)" % [", ".join(got), RUN_S])
	get_tree().quit(0)
