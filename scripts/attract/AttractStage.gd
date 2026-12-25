extends RefCounted
## T792: one reel stage's arena, built the same way by the recorder (tools/attract/director.gd) and the title's
## replay (AttractReel.gd), so its mechs line up with the recording's names and indices: a single-player match on
## `st.map` with the two elite squads, every mech a bot, no drop pods, the HUD hidden. make() puts the arena in (a
## child of root, the current scene); await settle() for its mechs on the field (the caller may free it meanwhile).

const Lobby := preload("res://scripts/Lobby.gd")
const BotNames := preload("res://scripts/BotNames.gd")

static func make(tree: SceneTree, st: Dictionary) -> Node:
	Game.force_drops = false
	Game.loadout["team_size"] = 5
	Game.loadout["sp_bots"] = []  # not the player's own bot counts and map pick: setup_sp_match puts those first
	Game.loadout.erase("sp_map_def")
	Game.loadout["mode"] = st["mode"]
	Game.loadout["map_def"] = load("res://resources/maps/%s.tres" % st["map"])
	Game.setup_sp_match()
	var at := [0, 0]
	for e in Game.mp_active_match["roster"]:
		var team := int(e["team"])
		var p: Array = st["blue" if team == 0 else "red"][at[team]]
		at[team] += 1
		e["name"] = p[0]
		e["difficulty"] = 4
		e["elite"] = p[0]
		e["skills"] = BotNames.bot_skills(p[0], 4)
		e["squad"] = Lobby.kit_squad([[p[1], p[2]]])
		e["personality"] = (BotNames.ELITE_KIT[p[0]]["personality"] as Dictionary).duplicate()
	var arena: Node = (load("res://scenes/arena/Arena.tscn") as PackedScene).instantiate()
	tree.root.add_child(arena)
	arena.get("hud").visible = false  # before a frame draws: its pickers sit over the reel's frozen frame (T800)
	tree.current_scene = arena
	return arena

static func settle(tree: SceneTree, arena: Node) -> void:
	for i in 3:
		await tree.process_frame
	if not is_instance_valid(arena):
		return
	arena.get("hud").squad_slot_selected.emit(0)
	await tree.process_frame
	if not is_instance_valid(arena):
		return
	arena.get("hud").spawn_selected.emit(0)
	for i in 3:
		await tree.process_frame
	if not is_instance_valid(arena):
		return
	arena.call("_bot_ify_disconnected_mech", arena.get("player_mech"), 1)
