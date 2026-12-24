extends Node
# Audit 2026-12-24: a save cut short (a crash, a power cut, a full disk mid-save) read as a new pilot -- level 1, no
# coins -- and the next save made that permanent; there was no second copy. Saves are written beside the file and
# renamed over it, the last one stays as .bak, and a file that isn't whole (cut at any length, empty, zeros, gone) is
# never used while a whole copy exists. A profile from before the markers loads as it did.

const P := "user://profile.cfg"
var _bad := 0

func _fail(msg: String) -> void:
	_bad += 1
	push_error("[probe] save_files FAIL: " + msg)

func _put(path: String, raw: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(raw)
	f.close()

func _clear() -> void:
	for p in [P, P + ".tmp", P + ".bak"]:
		DirAccess.remove_absolute(p)

func _reload() -> int:  # a restart: the coins the game then sees
	Game.profile["coins"] = 0
	Game.profile["xp"] = 0
	Game.profile["skills"] = {}
	Game.loadout["presets"] = {}
	Game._load_profile()
	Game._load_loadout()
	return int(Game.profile["coins"])

func _save(coins: int) -> void:
	Game.profile["coins"] = coins
	Game.save_profile()

func _ready() -> void:
	# a profile as the version before this one wrote it: ConfigFile.save, no markers
	_clear()
	var old := ConfigFile.new()
	for kv in [["pilot_name", "Old \"Hand\" Müller"], ["wins", 12], ["losses", 7], ["elo", 1234], ["xp", 5000], ["level", 20], ["coins", 777],
			["skills", {"damage": 3, "health": 1}], ["gauntlet", ["Taurus"]], ["career", {"matches": 19, "lives": {"Eiger": 2}}], ["tutorial_done", ["move"]]]:
		old.set_value("profile", kv[0], kv[1])
	old.set_value("loadout", "presets", {"A": {"squad": [], "weapons": {}, "slot_weapons": []}})
	old.set_value("loadout", "team_size", 4)
	old.set_value("loadout", "sp_bots", [3, 4])
	old.set_value("net", "token", "abc123")
	old.save(P)
	_reload()
	for k in ["pilot_name", "wins", "losses", "elo", "xp", "coins", "skills", "gauntlet", "career", "tutorial_done"]:
		if Game.profile[k] != old.get_value("profile", k):
			_fail("an old profile's %s loaded as %s" % [k, Game.profile[k]])
	if Game.loadout["presets"] != old.get_value("loadout", "presets") or Game.loadout["sp_bots"] != [3, 4] or Game.loadout["team_size"] != 4:
		_fail("an old profile's loadout changed on load")
	# saved by this version: every key of every section still there, and the old file kept
	Game.save_profile()
	var now := ConfigFile.new()
	now.load(P)
	for s in old.get_sections():
		for k in old.get_section_keys(s):
			if k != "level" and now.get_value(s, k, null) != old.get_value(s, k):  # (level follows the XP, T536)
				_fail("[%s] %s: %s became %s on the first save" % [s, k, old.get_value(s, k), now.get_value(s, k, null)])

	# cut at every length, over a whole .bak
	_save(1000)
	_save(1001)
	var whole := FileAccess.get_file_as_bytes(P)
	if Game.has_method("_whole_cfg"):
		for n in whole.size() - 1:  # (without only its last newline it is whole)
			_put(P, whole.slice(0, n))
			if Game._whole_cfg(P) != null:
				_fail("cut at %d of %d bytes the file still passes for whole" % [n, whole.size()])
				break
	for i in 12:
		var n := int(whole.size() * i / 12.0)
		_put(P, whole.slice(0, n))
		var c := _reload()
		if c != 1000 and c != 1001:
			_fail("cut at %d of %d bytes: %d coins on the next start, want 1000 (the .bak)" % [n, whole.size(), c])
	# a save after such a start: the pilot is back in the main file, and the .bak was not replaced by the damaged one
	_put(P, whole.slice(0, int(whole.size() * 0.4)))
	var bak := FileAccess.get_file_as_bytes(P + ".bak")
	_reload()
	Game.save_loadout()
	if FileAccess.get_file_as_bytes(P + ".bak") != bak or bak.is_empty():
		_fail("a damaged file replaced the good .bak")
	if _reload() != 1000 or (Game.loadout["presets"] as Dictionary).is_empty() or Game._cfg_to_update(P).get_value("net", "token", "") != "abc123":
		_fail("the save after a damaged one lost the pilot, the presets or the rejoin token")
	# empty, zeros (a power cut), other bytes, gone
	_save(1001)
	var zeros := whole.duplicate()
	for i in range(zeros.size() / 2, zeros.size()):
		zeros[i] = 0
	for raw: PackedByteArray in [PackedByteArray(), "\n\n".to_utf8_buffer(), zeros, "PK\u0003 not a save".to_utf8_buffer()]:
		_put(P, raw)
		if _reload() != 1000:
			_fail("a %d-byte damaged file: %d coins, want the .bak's 1000" % [raw.size(), Game.profile["coins"]])
	DirAccess.remove_absolute(P)
	if _reload() != 1000:
		_fail("the file gone: %d coins, want the .bak's 1000" % Game.profile["coins"])
	# stopped between the two renames: the finished .tmp is the newest
	_put(P + ".tmp", whole)
	if _reload() != 1001:
		_fail("stopped between the renames: %d coins, want the .tmp's 1001" % Game.profile["coins"])
	# a rename that is refused (a folder in the way stands in for Windows' locks): the save still lands
	_clear()
	DirAccess.make_dir_recursive_absolute(P + ".bak/x")
	_save(5)
	_save(6)
	if _reload() != 6:
		_fail("with renames to .bak refused: %d coins, want 6" % Game.profile["coins"])
	DirAccess.remove_absolute(P + ".bak/x")
	_clear()
	DirAccess.make_dir_recursive_absolute(P + ".tmp")  # nothing can be written: the last save is left alone
	old.save(P)
	_save(9)
	if _reload() != 777:
		_fail("the .tmp could not be written: %d coins, want the last save's 777" % Game.profile["coins"])
	_clear()
	print("[probe] save_files done (%d-byte save, %d failures)" % [whole.size(), _bad])
	get_tree().quit(1 if _bad > 0 else 0)
