extends "res://autoloads/game/SyncLog.gd"
# T393 part 2 (T290 audit: Game.gd ~1900 lines): Game's local progression -- the skill tree, the
# profile (ELO / XP / levels / coins / skills), the hangar loadout + presets, settings, the gameplay
# RNG -- and their files. Game.gd extends this script, so every name stays Game.<name>. Nothing here
# reaches into Game's own members.

const _SAVE_PATH     := "user://profile.cfg"
const _SETTINGS_PATH := "user://settings.cfg"

# ELO constants
const _ELO_K := 32
const _BOT_ELO_BY_DIFFICULTY: Array = [800, 1000, 1200, 1400, 1600]

# Skill tree: coin costs for upgrade levels 2-12.
# T656 (user 2026-12-09: "coins should take longer, but not that much longer, 2-3x"; picked "maxing skills by
# coins takes 2-3x as long as reaching the level cap by XP"): 495 a skill, 7,920 for all 16 -- ~120 matches
# at ~67 coins a match vs ~46 to the level cap (was Fibonacci 100 ... 14,400: 37,500 a skill, ~9,000 matches).
# T697 (user 2026-12-11: "Double the skill coin cost, they're too cheap, I think."): x2 -- 990 a skill, ~16,800 for all
# 18 (~250 matches at ~67 a match).
const _SKILL_COSTS: Array[int] = [30, 40, 50, 60, 70, 80, 100, 110, 130, 150, 170]

# key -> {parents: Array[String], any_parent: bool, label: String, per_level: float}
# parents empty = root skill; any_parent=true means ONE parent unlocked suffices
## T550: "desc" -- what the skill does, for its info box in the hangar (probe skill_info).
const SKILL_TREE: Dictionary = {
	"damage":           {"parents": [],                             "any_parent": false, "label": "Damage",           "per_level": 0.015,
		"desc": "Every weapon you mount hits harder."},
	"health":           {"parents": [],                             "any_parent": false, "label": "Health",            "per_level": 0.02,
		"desc": "Your mech's hull has more hit points."},
	"projectile_speed": {"parents": ["damage"],                     "any_parent": false, "label": "Projectile Speed",  "per_level": 0.01,
		"desc": "Bullets and shells fly faster, so moving targets are easier to lead."},
	"spread_reduction": {"parents": ["projectile_speed"],           "any_parent": false, "label": "Spread Reduction",  "per_level": 0.06,
		"desc": "Bullet weapons scatter less (machine guns included), so more shots land at range."},
	"repair_rate":      {"parents": ["health"],                     "any_parent": false, "label": "Repair Rate",       "per_level": 0.5,
		"desc": "After 3 s without taking damage, your mech repairs itself at this rate."},
	# T695 (HUMAN_FOUND 2026-12-10: "New pilot skill, increases healing of healing abilities (repair rate passive
	# unchanged)"): JUMP+HEAL's heal and FIELD REPAIR's, x (1 + level x per_level)
	"heal_power":       {"parents": ["repair_rate"],                "any_parent": false, "label": "Heal Power",        "per_level": 0.03,
		"desc": "Healing abilities (jump heal, field repair) heal more. The repair after 3 s out of fire is Repair Rate's."},
	"shield_capacity":  {"parents": ["health"],                     "any_parent": false, "label": "Shield Capacity",   "per_level": 0.05,
		"desc": "Shields (energy or physical, on mechs that have one) soak up more damage."},
	"move_speed":       {"parents": ["damage", "health"],           "any_parent": true,  "label": "Move Speed",        "per_level": 0.01,
		"desc": "Your mech walks faster."},
	"beacon_capture":   {"parents": ["move_speed"],                 "any_parent": false, "label": "Beacon Capture",    "per_level": 0.05,
		"desc": "Beacons turn to your team faster while you stand in them."},
	"contested_hold":   {"parents": ["beacon_capture"],             "any_parent": false, "label": "Contested Hold",    "per_level": 0.5,
		"desc": "When enemies step into a beacon you are holding, it stays put for this long before it starts to turn."},
	"ability_recharge": {"parents": ["damage", "health"],           "any_parent": true,  "label": "Ability Recharge",  "per_level": 0.025,  # T691 (user): was 0.05
		"desc": "Abilities come back sooner."},
	"powerup_duration": {"parents": ["ability_recharge"],           "any_parent": false, "label": "Powerup Duration",  "per_level": 0.05,
		"desc": "Pickup boosts (damage, speed and the rest) last longer than their 10 s."},
	"coin_pickup":      {"parents": ["ability_recharge"],           "any_parent": false, "label": "Coin Pickup",       "per_level": 0.03,
		"desc": "Matches pay more coins."},
	"xp_bonus":         {"parents": ["ability_recharge"],           "any_parent": false, "label": "XP Bonus",          "per_level": 0.03,
		"desc": "Matches pay more XP, so pilot levels (and skill points) come sooner."},
	"reload_speed":     {"parents": ["damage", "ability_recharge"], "any_parent": true,  "label": "Reload Speed",      "per_level": 0.04,
		"desc": "Bullet weapons reload faster."},
	"lock_speed":       {"parents": ["damage", "ability_recharge"], "any_parent": true,  "label": "Lock Speed",        "per_level": 0.05,
		"desc": "Lock-on weapons (rocket, swarm, arc) lock sooner."},
	# T531: max scope zoom over 1x (level 1: 1.5x ... level 12: 7x): lasers + rifles (T624) + weapons with range > 150 m
	"scope_zoom":       {"parents": ["spread_reduction"],           "any_parent": false, "label": "Sniper Scope",      "per_level": 0.5,
		"desc": "The mouse wheel zooms your view in, up to this much: on lasers, rifles and weapons that reach past 150 m (not lock-on weapons or the orbital). Aim slows to match."},
	# T551 (user 2026-11-21: "Add tracer round pilot skill, sibling of scope, you pick a hotkey to toggle tracers
	# that anyone can see. Applies to every projectile weapon except shotgun."): one level -- owned or not
	"tracer_rounds":    {"parents": ["spread_reduction"],           "any_parent": false, "label": "Tracer Rounds",     "per_level": 1.0, "max_level": 1,
		"desc": "Press T in a match to switch tracers on or off: a bright streak behind every bullet, shell and missile you fire (not the shotgun), so you can walk your fire onto a target. Everyone sees them."},
}

# Cumulative XP required to reach each level (index 0 = XP to reach level 2, etc.)
# T536 (user 2026-11-20: "Maybe have xp-per-level increase by 10% per level."): level L -> L + 1 costs
# 100 x 1.1^(L - 1) (100, 110, 121, ...); was (L x 100), so level 10 took 4,500 XP, now 1,358; level 20
# 19,000 -> 5,116. A pilot's level is a function of its XP (level_for_xp), recomputed on load.
const _LEVEL_THRESHOLDS: Array = [
	100, 210, 331, 464, 611, 772, 949, 1144, 1358, 1594,
	1853, 2138, 2452, 2797, 3177, 3595, 4054, 4560, 5116,
]  # 19 entries for levels 2-20

var profile: Dictionary = {
	"pilot_name": "Pilot",
	"wins": 0,
	"losses": 0,
	"elo": 1000,
	"xp": 0,
	"level": 1,
	"coins": 0,
	"skills": {},  # skill_key -> level (1-12); absent = locked
	"gauntlet": [],  # T658: the named Elites this pilot has beaten
	"career": {},  # T661: matches / kills / deaths / dealt / captures / healed / best_kills / lives {mech: n}
}

# Loadout is set in Hangar and consumed by Arena.
# mech_def is a MechDef resource; null until Hangar initializes it.
var loadout: Dictionary = {
	"mech_def": null,
	"bot_def": preload("res://resources/mechs/Hippogriff.tres"),
	"weapon_overrides": [],        # Array[PackedScene|null], parallel to mech_def.weapon_slots
	"mech_weapon_choices": {},     # {mech_resource_path: [weapon_scene_path, ...]} -- a mech's last picks
	"squad_weapons": [],           # T345: per squad slot [weapon paths]; empty = that mech's last picks
	"team_size": 1,                # mechs per team (1 = 1v1, 5 = 5v5)
	"squad": [],                   # Array of 5 mech resource paths (slot 0 = player mech)
	"presets": {},                 # T177: {name: {"squad": [mech paths], "weapons": {mech path: [weapon paths]}}}
	"map_def": null,               # MapDef resource; null = Math Temple (default)
	"mode": "beacons",             # T285: "beacons" or "deathmatch" (SP picker)
}

## T196: over-the-shoulder side of the local view, +1 right / -1 left (V swaps).
## T252: 0 = the raised center view (the default; user 2026-11-05). T802: 2 = first person; V cycles all four.
var shoulder := 0.0

var settings: Dictionary = {
	"mouse_sensitivity": 0.003,
	"bot_difficulty": 1,  # 0=Easy  1=Normal  2=Medium  3=Hard  4=Elite
	"master_volume": 0.5,
	"ui_volume": 1.0, "sfx_volume": 1.0, "ambience_volume": 1.0, "music_volume": 1.0,  # T433
	"guns_volume": 1.0, "launchers_volume": 1.0, "beams_volume": 1.0, "impacts_volume": 1.0,  # T762
	"abilities_volume": 1.0, "footsteps_volume": 1.0, "servos_volume": 1.0,
	"view": "center",   # T252/T802: center (raised, crosshair over the mech) / right / left / first (V cycles)
	"fancy_hangar": true,  # T254: the animated repair bay (GRAPHICS > FANCY HANGAR)
	"map_effects": true,  # T446: ambient map particles, e.g. Swamp's fireflies (GRAPHICS > AMBIENT EFFECTS)
	"camera_shake": true,  # T478: recoil + stomp shake (GRAPHICS > CAMERA SHAKE)
	"cinematics": true,  # T753: the frigate behind the loading bar and the hangar behind the mech picker (GRAPHICS > CINEMATICS)
	"casings_long": true,  # T263: spent casings pool 1000 (ON) or 150 (GRAPHICS > LONG-LASTING CASINGS)
	"fancy_effects": true,  # T523: GRAPHICS > FANCY EFFECTS; T687 (user 2026-12-10: "All graphics should default to fancy.") on
	"render_scale": 1.0,  # T428: the match's 3D view at 1.0 / 0.75 / 0.5 of the window (GRAPHICS > RESOLUTION)
	"texel_detail": 1,  # GRAPHICS > TEXTURE DETAIL: 1 chunky (as designed) / 2 fine / 4 ultra = texels that many times smaller
	"record_matches": false,  # T389: the T157 session recorder on a player's machine (Settings, for bug reports)
	"reload_sound": true,  # T717: AUDIO > RELOAD SOUND (a clunk when your magazine is full again)
}
## T777: the settings as shipped (the AUDIO page's RESET TO DEFAULT reads its volumes)
var setting_defaults: Dictionary = settings.duplicate()

# M0.1: central seeded RNG for all gameplay randomness (weapon spread, etc.).
# Seeded from the match_seed in Match.start() (MP: the _rpc_match_start payload) so the server
# (and any deterministic replay) produces a reproducible physics tick stream.
# Cosmetic randomness (VFX, camera shake, drop-pod debris) stays on the global
# randf_range and is intentionally NOT routed here.
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

func seed_rng(s: int) -> void:
	rng.seed = s

# ---- save files that survive a crash, a power cut or a full disk mid-save ----
# A save is written whole to <file>.tmp and only then renamed over the real one, which stays as <file>.bak: at every
# moment at least one whole copy is on disk. A file cut short can still parse (cut between two keys), so a save starts
# and ends with a marker comment; one from before the markers has neither and loads as it always did.
const _CFG_HEAD := "; Hardpoint save"
const _CFG_TAIL := "; end of save"

## The file's text if it is all there, else "".
static func _whole_text(path: String) -> String:
	var raw := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	if raw.is_empty() or raw.has(0):  # a power cut can leave the right length, all or partly zeros
		return ""
	var text := raw.get_string_from_utf8().strip_edges()
	if text.begins_with(";") and not (text.begins_with(_CFG_HEAD) and text.ends_with(_CFG_TAIL)):
		return ""
	return text

static func _whole_cfg(path: String) -> ConfigFile:
	var text := _whole_text(path)
	var cfg := ConfigFile.new()
	return cfg if text != "" and cfg.parse(text) == OK and not cfg.get_sections().is_empty() else null

## The newest whole copy of a save (the file, a finished .tmp whose rename never came, the .bak); with none, whatever
## a damaged file still gives. null = nothing saved.
static func _open_cfg(path: String) -> ConfigFile:
	for p: String in [path, path + ".tmp", path + ".bak"]:
		var cfg := _whole_cfg(p)
		if cfg != null:
			if p != path:
				push_warning("%s is missing or damaged: using %s" % [path, p])
			return cfg
	var rest := ConfigFile.new()
	if FileAccess.file_exists(path):
		rest.load(path)
	return null if rest.get_sections().is_empty() else rest

static func _cfg_to_update(path: String) -> ConfigFile:  # a save sets its own keys and keeps the others
	var cfg := _open_cfg(path)
	return cfg if cfg != null else ConfigFile.new()

static func _save_cfg(cfg: ConfigFile, path: String) -> void:
	var text := "%s\n\n%s\n%s\n" % [_CFG_HEAD, cfg.encode_to_text(), _CFG_TAIL]
	var tmp := path + ".tmp"
	if not _write_text(tmp, text):
		push_warning("could not write %s (disk full?): the last save is kept" % tmp)
		return
	if _whole_cfg(path) != null:  # never a damaged file over a good .bak
		_move_file(path, path + ".bak")
	if not _move_file(tmp, path):
		_write_text(path, text)  # renames refused: in place, with the whole .tmp beside it

static func _write_text(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return FileAccess.get_file_as_string(path) == text  # a full disk shows only here

static func _move_file(from: String, to: String) -> bool:
	if DirAccess.rename_absolute(from, to) == OK:
		return true
	DirAccess.remove_absolute(to)  # Windows can refuse to rename over a file
	return DirAccess.rename_absolute(from, to) == OK

## T192: a callsign saved on this machine = signed in (TitleScreen skips the guest path).
## The file also holds the loadout, so the pilot_name key is the test, not the file.
var has_profile := false

func _load_profile() -> void:
	var cfg := _open_cfg(_SAVE_PATH)
	if cfg == null:
		return
	has_profile = cfg.has_section_key("profile", "pilot_name")
	profile["pilot_name"]  = cfg.get_value("profile", "pilot_name",  profile["pilot_name"])
	profile["wins"]        = cfg.get_value("profile", "wins",        0)
	profile["losses"]      = cfg.get_value("profile", "losses",      0)
	profile["elo"]         = cfg.get_value("profile", "elo",         1000)
	profile["xp"]          = cfg.get_value("profile", "xp",         0)
	profile["level"]       = cfg.get_value("profile", "level",       1)
	profile["coins"]       = cfg.get_value("profile", "coins",       0)
	profile["skills"] = cfg.get_value("profile", "skills", {})
	profile["gauntlet"] = cfg.get_value("profile", "gauntlet", [])
	profile["career"] = cfg.get_value("profile", "career", {})
	profile["tutorial_done"] = cfg.get_value("profile", "tutorial_done", [])  # T581: chapter ids
	_check_level_up()  # T536: the level curve changed -- a save's level follows its XP

func save_profile() -> void:
	var cfg := _cfg_to_update(_SAVE_PATH)
	cfg.set_value("profile", "pilot_name",  profile.get("pilot_name",  "Pilot"))
	cfg.set_value("profile", "wins",        profile.get("wins",        0))
	cfg.set_value("profile", "losses",      profile.get("losses",      0))
	cfg.set_value("profile", "elo",         profile.get("elo",         1000))
	cfg.set_value("profile", "xp",          profile.get("xp",         0))
	cfg.set_value("profile", "level",       profile.get("level",       1))
	cfg.set_value("profile", "coins",       profile.get("coins",       0))
	cfg.set_value("profile", "skills",      profile.get("skills", {}))
	cfg.set_value("profile", "gauntlet",    profile.get("gauntlet", []))
	cfg.set_value("profile", "career",      profile.get("career", {}))
	cfg.set_value("profile", "tutorial_done", profile.get("tutorial_done", []))
	_save_cfg(cfg, _SAVE_PATH)
	has_profile = true

# ---- ELO / XP / match helpers ----

func get_bot_elo() -> int:
	var diff: int = clampi(settings.get("bot_difficulty", 1), 0, 4)
	return _BOT_ELO_BY_DIFFICULTY[diff]

func apply_coin_pickup_bonus(base: int) -> int:
	return roundi(float(base) * (1.0 + get_skill_effect("coin_pickup")))

## T656 (user 2026-12-09: "Xp doesn't get converted, saved for when skills are added (xp not capped, but level
## capped until a new skill)"): one skill point a level, so the level stops at the number of skills (17);
## XP keeps counting past it, and a new skill raises the cap -- banked XP levels the pilot up at once.
## ponytail: _LEVEL_THRESHOLDS runs to level 20; extend it past 19 skills.
static func level_cap() -> int:
	return mini(SKILL_TREE.size(), _LEVEL_THRESHOLDS.size() + 1)

static func level_for_xp(xp: int) -> int:
	var lv := 1
	while lv < level_cap() and xp >= int(_LEVEL_THRESHOLDS[lv - 1]):
		lv += 1
	return lv

func _check_level_up() -> void:
	# T536: from the XP alone (the curve changed: old saves recompute, never stuck on an old level)
	profile["level"] = level_for_xp(int(profile.get("xp", 0)))

## XP remaining until the next level (0 if max level).
func xp_to_next_level() -> int:
	var lv: int = profile.get("level", 1)
	if lv >= level_cap():  # T656
		return 0
	return _LEVEL_THRESHOLDS[lv - 1] - profile.get("xp", 0)

# ---- Skill tree helpers ----

func skill_level(key: String) -> int:
	return int(profile.get("skills", {}).get(key, 0))

func skill_points_available() -> int:
	return maxi(0, profile.get("level", 1) - profile.get("skills", {}).size())

func _parents_unlocked(key: String) -> bool:
	var def: Dictionary = SKILL_TREE.get(key, {})
	var parents: Array = def.get("parents", [])
	if parents.is_empty():
		return true
	var skills: Dictionary = profile.get("skills", {})
	if def.get("any_parent", false):
		for p: String in parents:
			if skills.has(p):
				return true
		return false
	for p: String in parents:
		if not skills.has(p):
			return false
	return true

func can_unlock(key: String) -> bool:
	if not SKILL_TREE.has(key):
		return false
	if profile.get("skills", {}).has(key):
		return false
	return skill_points_available() > 0 and _parents_unlocked(key)

func can_upgrade(key: String) -> bool:
	var lv: int = skill_level(key)
	if lv <= 0 or lv >= skill_max(key):
		return false
	return profile.get("coins", 0) >= _SKILL_COSTS[lv - 1]

func unlock_skill(key: String) -> bool:
	if not _skill_apply("unlock_skill", key):
		return false
	save_profile()
	return true

func upgrade_skill(key: String) -> bool:
	if not _skill_apply("upgrade_skill", key):
		return false
	save_profile()
	return true

# The rules-checked change to `profile` (no save).
func _skill_apply(op: String, key: String) -> bool:
	if op == "unlock_skill":
		if not can_unlock(key):
			return false
		var skills: Dictionary = profile.get("skills", {})
		skills[key] = 1
		profile["skills"] = skills
		return true
	if op == "upgrade_skill":
		if not can_upgrade(key):
			return false
		var lv: int = skill_level(key)
		profile["coins"] = profile.get("coins", 0) - _SKILL_COSTS[lv - 1]
		var skills: Dictionary = profile.get("skills", {})
		skills[key] = lv + 1
		profile["skills"] = skills
		return true
	return false

func get_skill_effect(key: String) -> float:
	var def: Dictionary = SKILL_TREE.get(key, {})
	return float(skill_level(key)) * float(def.get("per_level", 0.0))

## T332: a pilot's skill effect from its own skills (the roster entry), not this machine's profile.
## T361 (HUMAN_FOUND 2026-11-08 late: "Skill tree should show what it does ... so that the numbers
## are visible"): a skill's total effect at `level`, as the player reads it -- "+6%", "+1.5 HP/s".
static func skill_effect_text(key: String, level: int) -> String:
	var v: float = float(level) * float(SKILL_TREE.get(key, {}).get("per_level", 0.0))
	var unit := "%"
	match key:
		"repair_rate":
			unit = " HP/s"
		"contested_hold":
			unit = " s"
		"tracer_rounds":  # T551: an unlock
			return "on / off (T)"
		"scope_zoom":  # T531: the max zoom itself
			return "%sx" % (("%d" % roundi(1.0 + v)) if is_equal_approx(v, roundf(v)) else ("%.1f" % (1.0 + v)))
		_:
			v *= 100.0
	var n := ("%d" % roundi(v)) if is_equal_approx(v, roundf(v)) else ("%.1f" % v)
	return "+%s%s" % [n, unit]

## T737: up to twice the top level -- an Elite bot's doubled tree (BotNames.bot_skills); a player's levels are
## sanitized to 1x where they come in (sanitize_skills, the hangar's own buy cap).
static func skill_effect_in(skills: Dictionary, key: String) -> float:
	var def: Dictionary = SKILL_TREE.get(key, {})
	return float(clampi(int(skills.get(key, 0)), 0, 2 * skill_max(key))) * float(def.get("per_level", 0.0))

## T551: a skill's top level -- 12, or its "max_level" (Tracer Rounds: 1, an unlock).
static func skill_max(key: String) -> int:
	return int(SKILL_TREE.get(key, {}).get("max_level", 12))

## T332 / V41: skills as a client reports them -- known keys, levels 1..12, no more unlocks
## than its level allows (skill_points_available).
static func sanitize_skills(raw, level: int) -> Dictionary:
	var out := {}
	if not raw is Dictionary:
		return out
	for k in raw:
		if SKILL_TREE.has(str(k)) and out.size() < maxi(0, level):
			out[str(k)] = clampi(int(raw[k]), 1, skill_max(str(k)))
	return out

func _load_settings() -> void:
	var cfg := _open_cfg(_SETTINGS_PATH)
	if cfg == null:
		apply_volumes()  # first run: the defaults
		return
	settings["mouse_sensitivity"] = cfg.get_value("settings", "mouse_sensitivity", settings["mouse_sensitivity"])
	settings["bot_difficulty"]    = cfg.get_value("settings", "bot_difficulty",    settings["bot_difficulty"])
	for bv in VOLUME_BUSES:  # T433: master + the four group sliders
		settings[bv[1]] = clampf(float(cfg.get_value("settings", bv[1], settings[bv[1]])), 0.0, 1.0)
	settings["view"]              = cfg.get_value("settings", "view",              settings["view"])
	settings["fancy_hangar"]      = cfg.get_value("settings", "fancy_hangar",      settings["fancy_hangar"])
	settings["map_effects"]       = cfg.get_value("settings", "map_effects",       settings["map_effects"])
	settings["camera_shake"]      = cfg.get_value("settings", "camera_shake",      settings["camera_shake"])
	settings["cinematics"]        = cfg.get_value("settings", "cinematics",        settings["cinematics"])
	settings["casings_long"]      = cfg.get_value("settings", "casings_long",      settings["casings_long"])
	settings["fancy_effects"]     = cfg.get_value("settings", "fancy_effects",     settings["fancy_effects"])
	settings["record_matches"]    = cfg.get_value("settings", "record_matches",    settings["record_matches"])
	settings["reload_sound"]      = cfg.get_value("settings", "reload_sound",      settings["reload_sound"])
	var detail := int(cfg.get_value("settings", "texel_detail", settings["texel_detail"]))
	settings["texel_detail"]      = detail if detail in [1, 2, 4] else 1
	settings["render_scale"]      = clampf(float(cfg.get_value("settings", "render_scale", settings["render_scale"])), 0.5, 1.0)
	shoulder = {"shoulder": 1.0, "right": 1.0, "left": -1.0, "first": 2.0}.get(settings["view"], 0.0)  # T252/T802 ("shoulder": before T802)
	apply_volumes()

func _load_loadout() -> void:
	var cfg := _open_cfg(_SAVE_PATH)
	if cfg == null:
		return
	var mech_path: String = _migrate_weapons(cfg.get_value("loadout", "mech_path", ""))
	if mech_path != "":
		var md = load(mech_path)
		if md != null:
			loadout["mech_def"] = md
	loadout["mech_weapon_choices"] = _migrate_weapons(cfg.get_value("loadout", "mech_weapon_choices", {}))
	loadout["squad_weapons"] = _migrate_weapons(cfg.get_value("loadout", "squad_weapons", []))  # T345
	var bot_path: String = _migrate_weapons(cfg.get_value("loadout", "bot_path", ""))
	if bot_path != "":
		var bd = load(bot_path)
		if bd != null:
			loadout["bot_def"] = bd
	loadout["team_size"] = cfg.get_value("loadout", "team_size", 1)
	loadout["sp_bots"] = cfg.get_value("loadout", "sp_bots", [])  # T251: [ally, enemy]; [] = fill to team_size
	var squad_paths: Array = _migrate_weapons(cfg.get_value("loadout", "squad", []))
	loadout["squad"] = squad_paths
	loadout["presets"] = _migrate_weapons(cfg.get_value("loadout", "presets", {}))
	var map_path: String = cfg.get_value("loadout", "map_path", "")
	if map_path != "" and ResourceLoader.exists(map_path):  # T248: a saved map that was deleted (Ironworks) -> default
		var mpd = load(map_path)
		if mpd != null:
			loadout["map_def"] = mpd
	loadout["mode"] = cfg.get_value("loadout", "mode", "beacons")  # T285

# T522: AERIAL HV became ORBITAL HV (its saves move there too). T194: the heavy rocket launcher was cut (rockets are light-only; ORBITAL HV is the heavy
# pick). Saved choices and presets from before load with the replacement.
const _CUT_WEAPONS := {"res://scenes/weapons/RocketLauncherHeavy.tscn": "res://scenes/weapons/OrbitalStrikeHeavy.tscn",
	"res://scenes/weapons/AerialStrikeHeavy.tscn": "res://scenes/weapons/OrbitalStrikeHeavy.tscn",
	"res://resources/mechs/Etna.tres": "res://resources/mechs/Kanchenjunga.tres"}  # T481: renamed

static func _migrate_weapons(v: Variant) -> Variant:
	if v is String:
		return _CUT_WEAPONS.get(v, v)
	if v is Array:
		return (v as Array).map(func(x: Variant) -> Variant: return _migrate_weapons(x))
	if v is Dictionary:
		var out := {}
		for k in v:
			out[_migrate_weapons(k)] = _migrate_weapons(v[k])  # T481: keys are mech paths too
		return out
	return v

func save_loadout() -> void:
	var cfg := _cfg_to_update(_SAVE_PATH)  # preserve existing sections
	var mech_def = loadout.get("mech_def")
	cfg.set_value("loadout", "mech_path", mech_def.resource_path if mech_def != null else "")
	cfg.set_value("loadout", "mech_weapon_choices", loadout.get("mech_weapon_choices", {}))
	cfg.set_value("loadout", "squad_weapons", loadout.get("squad_weapons", []))  # T345
	var bot_def = loadout.get("bot_def")
	cfg.set_value("loadout", "bot_path", bot_def.resource_path if bot_def != null else "")
	cfg.set_value("loadout", "team_size", loadout.get("team_size", 1))
	cfg.set_value("loadout", "sp_bots", loadout.get("sp_bots") if loadout.get("sp_bots") is Array else [])  # T251 ([] = fill)
	cfg.set_value("loadout", "squad", loadout.get("squad", []))
	cfg.set_value("loadout", "presets", loadout.get("presets", {}))
	var map_def = loadout.get("sp_map_def", loadout.get("map_def"))  # T670: the SP picker's own, not a gauntlet / quick match's
	cfg.set_value("loadout", "map_path", map_def.resource_path if map_def != null else "")
	cfg.set_value("loadout", "mode", loadout.get("mode", "beacons"))  # T285
	_save_cfg(cfg, _SAVE_PATH)

## T345 (HUMAN_FOUND 2026-11-08: "two of the same mech in a squad can't carry different weapons --
## changing one changes all"): each squad slot keeps its own picks; a slot never set falls back to
## that mech's last picks (mech_weapon_choices), so a mech new to the squad starts as you left it.
func slot_weapons(i: int) -> Array:
	var sw: Array = loadout.get("squad_weapons", [])
	if i < sw.size() and sw[i] is Array and not (sw[i] as Array).is_empty():
		return sw[i]
	var squad: Array = loadout.get("squad", [])
	return loadout.get("mech_weapon_choices", {}).get(squad[i], []) if i >= 0 and i < squad.size() else []

func set_slot_weapons(i: int, paths: Array) -> void:
	var sw: Array = loadout.get("squad_weapons", [])
	while sw.size() <= i:
		sw.append([])
	sw[i] = paths.duplicate()
	loadout["squad_weapons"] = sw

## T177: hangar squad presets -- the whole squad (5 mech paths) plus the weapon choices
## of the mechs in it, under a typed name. Same name = overwrite. T345: and each slot's own picks.
func save_preset(pname: String) -> void:
	var choices: Dictionary = loadout.get("mech_weapon_choices", {})
	var weapons := {}
	for path in loadout.get("squad", []):
		if choices.has(path):
			weapons[path] = (choices[path] as Array).duplicate()
	var presets: Dictionary = loadout.get("presets", {})
	var per_slot: Array = []
	for i in (loadout.get("squad", []) as Array).size():
		per_slot.append(slot_weapons(i).duplicate())
	presets[pname] = {"squad": (loadout.get("squad", []) as Array).duplicate(), "weapons": weapons,
		"slot_weapons": per_slot}
	loadout["presets"] = presets
	save_loadout()

## Makes preset `pname` the current squad (its weapon choices win for its mechs). False if unknown.
func load_preset(pname: String) -> bool:
	var p: Dictionary = loadout.get("presets", {}).get(pname, {})
	if p.is_empty():
		return false
	loadout["squad"] = (p["squad"] as Array).duplicate()
	var choices: Dictionary = loadout.get("mech_weapon_choices", {})
	for path in p["weapons"]:
		choices[path] = (p["weapons"][path] as Array).duplicate()
	loadout["mech_weapon_choices"] = choices
	loadout["squad_weapons"] = (p.get("slot_weapons", []) as Array).duplicate(true)  # T345 (older presets: per mech)
	if not loadout["squad"].is_empty():
		var md = load(loadout["squad"][0])
		if md != null:
			loadout["mech_def"] = md
	save_loadout()
	return true

func delete_preset(pname: String) -> void:
	loadout.get("presets", {}).erase(pname)
	save_loadout()

func save_settings() -> void:
	var cfg := _cfg_to_update(_SETTINGS_PATH)
	cfg.set_value("settings", "mouse_sensitivity", settings.get("mouse_sensitivity", 0.003))
	cfg.set_value("settings", "bot_difficulty",    settings.get("bot_difficulty",    1))
	for bv in VOLUME_BUSES:  # T433
		cfg.set_value("settings", bv[1], settings.get(bv[1], 1.0))
	cfg.set_value("settings", "view",              settings.get("view",              "center"))
	cfg.set_value("settings", "fancy_hangar",      settings.get("fancy_hangar",      true))
	cfg.set_value("settings", "map_effects",       settings.get("map_effects",       true))
	cfg.set_value("settings", "camera_shake",      settings.get("camera_shake",      true))
	cfg.set_value("settings", "cinematics",        settings.get("cinematics",        true))
	cfg.set_value("settings", "casings_long",      settings.get("casings_long",      true))
	cfg.set_value("settings", "fancy_effects",     settings.get("fancy_effects",     true))
	cfg.set_value("settings", "record_matches",    settings.get("record_matches",    false))
	cfg.set_value("settings", "reload_sound",      settings.get("reload_sound",      true))
	cfg.set_value("settings", "texel_detail",      settings.get("texel_detail",      1))
	cfg.set_value("settings", "render_scale",      settings.get("render_scale",      1.0))
	_save_cfg(cfg, _SETTINGS_PATH)

# T433 (user 2026-11-16: "Multiple volume sliders, probably under an \"Audio\" tag: master, UI, SFX,
# ambiance, music (stub)"): [bus, settings key, label]. Every bus but Master sends to Master. No
# music or ambience sounds exist yet: their buses + sliders wait for them (players set .bus).
# [bus, setting, label, sends to]. T762 (user 2026-12-15: "The footstep sounds are annoying ... Maybe just a separate
# slider?" + "I think audio needs a lot more sliders in general, because the sound issues might just be mixing
# issues."): the effects split into groups, each its own bus sending into SFX (EFFECTS still scales them all);
# SoundManager.bus_for says which key plays on which. A parent comes before its groups.
const VOLUME_BUSES := [["Master", "master_volume", "MASTER", "Master"], ["UI", "ui_volume", "UI", "Master"],
	["SFX", "sfx_volume", "EFFECTS", "Master"],
	["Guns", "guns_volume", "  GUNS", "SFX"], ["Launchers", "launchers_volume", "  LAUNCHERS", "SFX"],
	["Beams", "beams_volume", "  BEAMS", "SFX"], ["Impacts", "impacts_volume", "  HITS + BLASTS", "SFX"],
	["Abilities", "abilities_volume", "  ABILITIES", "SFX"], ["Footsteps", "footsteps_volume", "  FOOTSTEPS", "SFX"],
	["Servos", "servos_volume", "  LEG SERVOS", "SFX"],
	["Ambience", "ambience_volume", "AMBIENCE", "Master"], ["Music", "music_volume", "MUSIC", "Master"]]

func apply_volumes() -> void:
	for bv in VOLUME_BUSES:
		var i := AudioServer.get_bus_index(bv[0])
		if i < 0:
			i = AudioServer.bus_count
			AudioServer.add_bus(i)
			AudioServer.set_bus_name(i, bv[0])
		if i > 0:
			AudioServer.set_bus_send(i, bv[3])
		AudioServer.set_bus_volume_db(i, linear_to_db(float(settings.get(bv[1], 1.0))))
	# T777 (the mix): a limiter on Master catches the summed peaks, so quiet, peaky sounds can be brought up to their
	# role's level (tools/audio/mix.py lets a trim push a file's peak to +2 dBFS) without clipping
	if AudioServer.get_bus_effect_count(0) == 0:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		AudioServer.add_bus_effect(0, lim)
