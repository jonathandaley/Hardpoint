extends MultiplayerAPIExtension
## T792: the title reel's network layer. The reel is a replay of the netcode's own stream: a client draws other mechs
## from the server's snapshots plus its broadcast RPCs (shots, abilities, deaths, respawns, beacons), and simulates
## nothing itself. Recording (tools/attract/director.gd), this wraps the game's normal single-player API (it stays
## the server, every call goes through) and logs each broadcast RPC. Replaying (AttractReel.gd), it plays a client
## that hears only the recording: no id of any mech's owner, sender = the server, and its own RPCs go nowhere.

var replay := false
var log: Array = []  # recording: [node path, method, args] since the owner last took them

var _base := SceneMultiplayer.new()

func _poll() -> Error:
	return _base.poll()

func _set_multiplayer_peer(p: MultiplayerPeer) -> void:
	_base.multiplayer_peer = p

func _get_multiplayer_peer() -> MultiplayerPeer:
	return _base.multiplayer_peer

func _get_unique_id() -> int:
	return 99 if replay else _base.get_unique_id()  # 99: a client that owns no mech (all of them interpolate)

func _get_peer_ids() -> PackedInt32Array:
	return _base.get_peers()

func _get_remote_sender_id() -> int:
	return 1 if replay else _base.get_remote_sender_id()  # the recording speaks for the server

func _rpc(peer: int, obj: Object, method: StringName, args: Array) -> Error:
	if replay:
		return OK  # a client's own sends (and a local bot's respawn timer) go nowhere: the recording has them
	if peer == 0 and obj is Node and (obj as Node).is_inside_tree():
		log.append([String((obj as Node).get_path()), String(method), args.duplicate(true)])
	return _base.rpc(peer, obj, method, args)

func _object_configuration_add(o: Object, c: Variant) -> Error:
	return _base.object_configuration_add(o, c)

func _object_configuration_remove(o: Object, c: Variant) -> Error:
	return _base.object_configuration_remove(o, c)
