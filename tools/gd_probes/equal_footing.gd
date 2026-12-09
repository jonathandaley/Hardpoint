extends Node
# T657 probe (user 2026-12-09: "Equal footing switch is a good idea"): with the host's EQUAL FOOTING on,
# the match roster carries no player's skills (every peer's mechs are built from it) and an Elite bot
# keeps its build; off, a player's skills ride as before. The lobby shows the host a switch for it.

const Lobby := preload("res://scripts/Lobby.gd")

func _fail(msg: String) -> void:
	push_error("[probe] equal_footing FAIL: " + msg)
	get_tree().quit(1)

func _skills_of(roster: Array) -> Array:
	var player := {}
	var elite := {}
	for e in roster:
		if int(e["peer_id"]) == 11:
			player = e.get("skills", {})
		elif e.get("name") == "Inexorable":
			elite = e.get("skills", {})
	return [player, elite]

func _ready() -> void:
	var vet := {"pilot_name": "Vet", "squad": [], "ready": true, "team_pref": 0, "level": 17,
		"skills": {"damage": 12, "health": 12}}
	var lobby := {"peers": {11: vet}, "team_size": 2, "bot_fill": true, "mode": "beacons",
		"bot_setup": [[{"d": 3, "e": ""}], [{"d": 4, "e": "Inexorable"}, {"d": 3, "e": ""}]]}
	Game.mp_lobby = lobby.duplicate(true)
	var s := _skills_of(Lobby._build_roster())
	if (s[0] as Dictionary).get("damage", 0) != 12:
		_fail("without equal footing the player's skills didn't ride the roster (%s)" % str(s[0]))
		return
	Game.mp_lobby = lobby.duplicate(true)
	Game.mp_lobby["equal_footing"] = true
	s = _skills_of(Lobby._build_roster())
	if not (s[0] as Dictionary).is_empty():
		_fail("with equal footing on, the player still carries skills %s" % str(s[0]))
		return
	if (s[1] as Dictionary).is_empty():
		_fail("equal footing stripped the Elite bot's build too")
		return
	# the host's switch (a fresh host session)
	Game.mp_lobby = {"peers": {}}
	var l: Node = load("res://scenes/ui/Lobby.tscn").instantiate()
	add_child(l)
	for i in 3:
		await get_tree().process_frame
	var cb := l.find_child("EqualFootingCheck", true, false) as CheckBox
	if cb == null:
		_fail("the host's lobby has no EQUAL FOOTING switch")
		return
	var r := cb.get_global_rect()
	var mo := (l.find_child("MapOption", true, false) as Control).get_global_rect()
	if r.position.x < 0.0 or r.end.x > 640.5 or r.end.y > 360.5 or r.intersects(mo):
		_fail("the EQUAL FOOTING switch sits off screen or over the map menu (%s, map %s)" % [r, mo])
		return
	cb.button_pressed = true
	if not Game.mp_lobby.get("equal_footing", false):
		_fail("turning EQUAL FOOTING on didn't reach the lobby state")
		return
	print("[probe] equal_footing done")
	get_tree().quit(0)
