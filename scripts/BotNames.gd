extends RefCounted
# T325 (HUMAN_FOUND 2026-11-05 late): bot callsigns from a preset list -- cool, cheesy is fine,
# nothing objectionable -- dealt from a shuffled deck so names don't repeat until the deck runs
# out (then it reshuffles). Assigned once per match in the roster (Lobby._build_roster), which
# every peer receives, so all peers show the same names.

const NAMES := [
	"MurderousMaximus27", "IroncladIvan", "ThunderTread", "RustBucket", "SirLaserLot",
	"CaptainCrater", "BoltThrower", "MegaMauler", "TitaniumTina", "GrimReaperX",
	"ColonelKaboom", "StompyMcStompface", "Gearhead42", "WreckingRalph", "PistonPete",
	"BlastRadius", "CogsworthPrime", "TankTopTony", "ScrapyardSally", "MissileMagnet",
	"HeavyMetalHank", "ChromeDome", "TurboTurtle", "RivetRita", "SteelSnoozer",
	"DukeOfDents", "BarrageBetty", "Shrapnelly", "OverclockedOtto", "GrindhouseGus",
	"ClankAttack", "VoltageVic", "TorqueMonster", "SmokestackSam", "DieselDan",
	"ArmorAmy", "CrashCourse", "BigIronBob", "CraterMaker99", "LaserLarry",
	"MechaMaverick", "SparkPlugSid", "TheRustler", "WarpathWendy", "BulldozerBill",
	"ThrottleJockey", "OctaneOllie", "HammerheadHal", "FlakJacket", "SiegeEngineer",
	"Ricochet", "BunkerBuster", "CannonFodder7", "MajorMeltdown", "DentedDave",
	"ShockAndAwe", "RoboRascal", "BoomBoomBernie", "GrapeshotGreg", "MortarMarty",
	"RampageRhonda", "BrassKnuckles", "GasketCase", "IronMatriarch", "CrankyCrank",
	"BlitzBoy", "NitroNed", "FlywheelFred", "CobaltCarl", "WelderWes",
	"SteamrollerSue", "TurretTim", "BolterBrian", "RecoilRoy", "ArcLightAl",
	"TrebuchetTrev", "ScorchMark", "HotShotHarry", "SprocketRocket", "HydraulicHugo",
	"MagnumMabel", "LugnutLou", "AmmoDump", "TheJuggernaut", "BrawlerBeau",
	"GatlingGabe", "DemolitionDot", "KilowattKyle", "ShellShock", "PlasmaPaul",
	"MuzzleFlash", "ExhaustPipe", "TractorBeam", "QuakeMaker", "GunmetalGwen",
	"BallisticBarry", "RocketRonnie", "ClutchKicker", "SalvoSteve", "SledgehammerSam",
	"CarbonCopy", "FuseboxFiona", "DamageControl", "ArmageddonAndy", "BrimstoneBo",
	"Overkill3000", "WarthogWally", "MeteorMike", "ShieldBashSheila", "IronsideIrene",
	"PowerSurge", "HavocHolly", "CrossfireCraig", "ReactorRick", "MechanicalMolly",
	"StaticShockSteve", "TheBigStomp", "DropForgeDebbie", "RampartRex", "ThermiteTheo",
	"GyroGina", "WarheadWalt", "SonicBoomer", "BedlamBen", "PileDriverPam",
	"NuclearNancy", "TungstenTom", "FireSaleFrank", "CircuitBreaker", "ChassisChad",
	"BlastDoorBecky", "CruiseMissile", "IronHorseHenry", "TankBusterTess", "RedlineRuss",
	"DeadeyeDolores", "HollowPointHank", "VolcanoVince", "MaulerMaude", "TriggerHappyTed",
	"ScrapMetalMax", "BigBerthaBev", "AnvilAnnie", "MolotovMo", "CrusherCrowley",
	"RiveterRuby", "ZapperZed", "SteelToeSteph", "BulletSpongeBud", "DynamoDiane",
]

# T335: ELITE bots -- a short list of good gamertags, each a pilot with a fixed build (skill ->
# level 1..12, Game.SKILL_TREE) that comes with the name every match: the upgrades are what make
# Elite > Hard (T282). 12 names cover a full 6v6 of bots.
# T691 (user 2026-12-10: ABILITY RECHARGE halved, "see if any elites need more skills now that it's worse"): each
# pilot with it got half its recharge levels back where its style points -- Sable damage +6, Wraith health 6,
# Paragon damage / health +2, Corsair damage +2 and health 3.
const ELITE := {
	"Inexorable": {"health": 12, "move_speed": 12, "beacon_capture": 12, "contested_hold": 12},
	"Vantablack": {"damage": 12, "projectile_speed": 12, "spread_reduction": 12, "health": 6},
	"Sable":      {"ability_recharge": 12, "reload_speed": 12, "lock_speed": 12, "damage": 12},
	"Deadlock":   {"damage": 12, "lock_speed": 12, "reload_speed": 10, "health": 6},
	"Bastion":    {"health": 12, "shield_capacity": 12, "repair_rate": 12},
	"Wraith":     {"damage": 10, "move_speed": 12, "ability_recharge": 12, "health": 6},
	"Halcyon":    {"health": 12, "repair_rate": 12, "move_speed": 10, "heal_power": 12},  # T695: the medic
	"Nocturne":   {"damage": 12, "projectile_speed": 8, "spread_reduction": 12, "reload_speed": 8},
	"Paragon":    {"damage": 10, "health": 10, "move_speed": 8, "reload_speed": 8, "ability_recharge": 8},
	"Tempest":    {"damage": 10, "projectile_speed": 12, "move_speed": 12},
	"Obsidian":   {"health": 12, "shield_capacity": 12, "damage": 8},
	"Corsair":    {"damage": 12, "reload_speed": 12, "ability_recharge": 10, "health": 3},
}

# T737 (HUMAN_FOUND 2026-12-12: three humans "beat a team of 5 elites on rush and deathmatch, both pretty soundly ...
# for preliminary: hard get the current elite pilot bonuses, and elites get the whole tree, maxed, doubled."): a HARD
# bot flies its ELITE build above (T834, user 2026-12-30: "Hard should stay at the old Elite, so those should have set
# hangars+names as well": the same pilots, hangars, styles and play at both levels); an ELITE bot every skill at
# twice its top level (Progression.skill_effect_in reads bots up to 2x; a player's skills stay sanitized to 1x).
static func bot_skills(bot_name: String, difficulty: int) -> Dictionary:
	if difficulty >= 4:
		var out := {}
		for k in Game.SKILL_TREE:
			out[k] = 2 * Game.skill_max(k)
		return out
	return (ELITE.get(bot_name, {}) as Dictionary).duplicate() if difficulty == 3 else {}

# T350 (HUMAN_FOUND 2026-11-08: "Elites definitely should have preset hangars ... modified AI with
# personality ... a hangar that makes sense with their abilities and playstyles"): each Elite's
# squad -- [mech, weapon family (Lobby.WEAPON_CATALOG prefix)] x 5, every family fitting that mech's
# slots -- and how it fights: role (attacker / flanker / defender), range_k (x its weapon's usual
# fighting distance: < 1 closes in, > 1 holds off), retreat_hp (health share it gives ground at).
# T377 (HUMAN_FOUND 2026-11-09: "Elites should have different hangars based on game mode"): "squad"
# is the beacons hangar, "squad_dm" the death match one (no beacons to rush or hold: brawlers,
# missiles over aerial strikes, Taurus where a pilot rams; T833: none of the first five mechs, too light to trade). T434 (user 2026-11-16: "elites will probably
# want another new set of hangars for every mode"): "squad_rush" for BEACON RUSH -- held beacons are
# spawn points, so beacons are taken and held: Denali (ANCHOR) holders, fast capturers; never a heavy first (T836). Same personality.
# T658 (user 2026-12-09: "Elite gauntlet is great, have it be maps and modes that favor each elite."): beat
# each named Elite 1 v 1, in its own hangar and style (ELITE_KIT), on ground that suits it: [map, mode, why].
# The defenders (Bastion, Obsidian) fight death matches (user 2026-12-09: "In a 1v1, defending beacons is a
# waste of time -- just stay out of range and go capture the others.").
const GAUNTLET := {
	"Vantablack": ["Glacier", "deathmatch", "snipers across open ice"],
	"Nocturne":   ["Giza", "beacons", "a flanking sniper among the monuments"],
	"Wraith":     ["Corvette", "beacons", "cloaked shotguns round corridor corners"],
	"Tempest":    ["Forest", "beacons", "fast machine guns between the trunks"],
	"Inexorable": ["Factory", "rush", "heavy brawlers spawning on the deck's beacons"],
	"Obsidian":   ["Caldera", "deathmatch", "a wall of heavies on the terraces"],
	"Bastion":    ["Factory", "deathmatch", "shielded lasers down the launch rails"],
	"Sable":      ["Badlands", "beacons", "rockets and arcs out of the canyons"],
	"Deadlock":   ["Glacier", "beacons", "missiles and strikes with nowhere to hide"],
	"Halcyon":    ["Swamp", "beacons", "jump jets over the water you wade through"],
	"Paragon":    ["MathTemple", "beacons", "an all-rounder in the bowl"],
	"Corsair":    ["City", "deathmatch", "missiles and shotguns on street corners"],
}

const ELITE_KIT := {
	"Inexorable": {"squad": [["Hornet", "MG"], ["Pegasus", "SHOTGUN"], ["Hornet", "SHOTGUN"], ["Everest", "MG"], ["Hippogriff", "MG"]],
		"squad_dm": [["Taurus", "SHOTGUN"], ["Everest", "MG"], ["Taurus", "INFERNO"], ["Kanchenjunga", "SHOTGUN"], ["Hippogriff", "SHOTGUN"]],
		"squad_rush": [["Taurus", "SHOTGUN"], ["Denali", "MG"], ["Everest", "MG"], ["Hippogriff", "SHOTGUN"], ["Vesuvius", "MG"]],
		"personality": {"role": "attacker", "range_k": 0.7, "retreat_hp": 0.12}},   # health + speed + capture: rushes beacons
	"Vantablack": {"squad": [["Slip", "SNIPER"], ["Seeker", "SNIPER"], ["Hornet", "SNIPER"], ["Slip", "SNIPER"], ["Seeker", "SNIPER"]],
		"squad_dm": [["Kestrel", "SNIPER"], ["Hippogriff", "SNIPER"], ["Vesuvius", "SNIPER"], ["Denali", "SNIPER"], ["Eiger", "SNIPER"]],
		"squad_rush": [["Slip", "SNIPER"], ["Seeker", "SNIPER"], ["Denali", "SNIPER"], ["Slip", "SNIPER"], ["Seeker", "SNIPER"]],
		"personality": {"role": "attacker", "range_k": 1.8, "retreat_hp": 0.4}},    # damage + accuracy: holds range
	"Sable":      {"squad": [["Cesh", "ROCKET"], ["Pegasus", "ARC"], ["Cesh", "ARC"], ["Pegasus", "ROCKET"], ["Kestrel", "ROCKET"]],
		"squad_dm": [["Hippogriff", "ROCKET"], ["Pegasus", "ARC"], ["Kestrel", "ARC"], ["Heron", "ROCKET"], ["Hippogriff", "ARC"]],
		"squad_rush": [["Cesh", "ROCKET"], ["Pegasus", "ARC"], ["Cesh", "ARC"], ["Pegasus", "ROCKET"], ["Hornet", "ROCKET"]],
		"personality": {"role": "flanker", "range_k": 1.2, "retreat_hp": 0.3}},     # abilities + lock speed: locks from the side
	"Deadlock":   {"squad": [["Seeker", "ORBITAL"], ["Hornet", "MISSILE"], ["Pegasus", "MISSILE"], ["Hippogriff", "MISSILE"], ["Vesuvius", "ORBITAL"]],
		"squad_dm": [["Hippogriff", "MISSILE"], ["Vesuvius", "MORTAR"], ["Kestrel", "ROCKET"], ["Vesuvius", "ORBITAL"], ["Vesuvius", "SWARM"]],
		"squad_rush": [["Hippogriff", "MISSILE"], ["Vesuvius", "ORBITAL"], ["Vesuvius", "ORBITAL"], ["Denali", "MISSILE"], ["Seeker", "ORBITAL"]],
		"personality": {"role": "attacker", "range_k": 1.3, "retreat_hp": 0.3}},    # lock weapons
	"Bastion":    {"squad": [["Hornet", "LASER"], ["Pegasus", "LASER"], ["Swift", "LASER"], ["Heron", "RIFLE"], ["Kestrel", "LASER"]],
		"squad_dm": [["Kestrel", "LASER"], ["Everest", "LASER"], ["Kestrel", "MG"], ["Vesuvius", "LASER"], ["Kestrel", "RIFLE"]],
		"squad_rush": [["Kestrel", "LASER"], ["Denali", "LASER"], ["Everest", "LASER"], ["Eiger", "LASER"], ["Heron", "LASER"]],  # T663: Eiger walls off a held beacon
		"personality": {"role": "defender", "range_k": 1.0, "retreat_hp": 0.15}},   # shields + repair: holds what it has
	"Wraith":     {"squad": [["Cesh", "SHOTGUN"], ["Slip", "SHOTGUN"], ["Cesh", "SHOTGUN"], ["Hornet", "SHOTGUN"], ["Cesh", "MG"]],
		"squad_dm": [["Pegasus", "SHOTGUN"], ["Taurus", "SHOTGUN"], ["Kanchenjunga", "SHOTGUN"], ["Hippogriff", "SHOTGUN"], ["Kestrel", "SHOTGUN"]],
		"squad_rush": [["Cesh", "SHOTGUN"], ["Slip", "SHOTGUN"], ["Cesh", "SHOTGUN"], ["Hornet", "SHOTGUN"], ["Slip", "MG"]],
		"personality": {"role": "flanker", "range_k": 0.6, "retreat_hp": 0.25}},    # speed + stealth: ambushes up close
	"Halcyon":    {"squad": [["Pegasus", "RIFLE"], ["Pegasus", "LASER"], ["Heron", "RIFLE"], ["Pegasus", "RIFLE"], ["Hippogriff", "RIFLE"]],
		"squad_dm": [["Pegasus", "RIFLE"], ["Pegasus", "LASER"], ["Pegasus", "MG"], ["Heron", "RIFLE"], ["Hippogriff", "LASER"]],
		"squad_rush": [["Pegasus", "RIFLE"], ["Pegasus", "LASER"], ["Hornet", "RIFLE"], ["Pegasus", "RIFLE"], ["Denali", "LASER"]],
		"personality": {"role": "attacker", "range_k": 1.0, "retreat_hp": 0.45}},   # repair + jump heal: steps out to heal
	"Nocturne":   {"squad": [["Seeker", "SNIPER"], ["Slip", "RIFLE"], ["Seeker", "SNIPER"], ["Hornet", "SNIPER"], ["Slip", "SNIPER"]],
		"squad_dm": [["Hippogriff", "SNIPER"], ["Kestrel", "SNIPER"], ["Pegasus", "SNIPER"], ["Heron", "SNIPER"], ["Hippogriff", "SNIPER"]],
		"squad_rush": [["Seeker", "SNIPER"], ["Slip", "RIFLE"], ["Seeker", "SNIPER"], ["Slip", "SNIPER"], ["Hornet", "RIFLE"]],
		"personality": {"role": "flanker", "range_k": 1.6, "retreat_hp": 0.35}},    # a sniper on the flank
	"Paragon":    {"squad": [["Pegasus", "RIFLE"], ["Hornet", "MG"], ["Swift", "RIFLE"], ["Kestrel", "LASER"], ["Hippogriff", "MISSILE"]],
		"squad_dm": [["Pegasus", "RIFLE"], ["Hippogriff", "MISSILE"], ["Taurus", "SHOTGUN"], ["Kestrel", "LASER"], ["Vesuvius", "RIFLE"]],
		"squad_rush": [["Pegasus", "RIFLE"], ["Denali", "RIFLE"], ["Hornet", "MG"], ["Kestrel", "LASER"], ["Hippogriff", "MISSILE"]],
		"personality": {"role": "attacker", "range_k": 1.0, "retreat_hp": 0.3}},    # all-rounder
	"Tempest":    {"squad": [["Slip", "MG"], ["Seeker", "RIFLE"], ["Swift", "MG"], ["Hornet", "MG"], ["Slip", "MG"]],
		"squad_dm": [["Heron", "MG"], ["Pegasus", "MG"], ["Hippogriff", "MG"], ["Kestrel", "MG"], ["Pegasus", "RIFLE"]],
		"squad_rush": [["Slip", "MG"], ["Hornet", "MG"], ["Slip", "RIFLE"], ["Hornet", "RIFLE"], ["Slip", "MG"]],
		"personality": {"role": "flanker", "range_k": 0.9, "retreat_hp": 0.3}},     # fast, fast shots
	"Obsidian":   {"squad": [["Hornet", "MG"], ["Pegasus", "MG"], ["Swift", "MG"], ["Everest", "PATIENCE"], ["Vesuvius", "MG"]],
		"squad_dm": [["Everest", "PATIENCE"], ["Vesuvius", "MG"], ["Kanchenjunga", "MG"], ["Vesuvius", "PATIENCE"], ["Everest", "MG"]],
		"squad_rush": [["Hippogriff", "MG"], ["Everest", "PATIENCE"], ["Denali", "RIFLE"], ["Vesuvius", "PATIENCE"], ["Everest", "MG"]],
		"personality": {"role": "defender", "range_k": 1.1, "retreat_hp": 0.12}},   # a wall that hits hard
	"Corsair":    {"squad": [["Hippogriff", "MISSILE"], ["Pegasus", "SHOTGUN"], ["Hippogriff", "MG"], ["Hornet", "MISSILE"], ["Pegasus", "MG"]],
		"squad_dm": [["Hippogriff", "MISSILE"], ["Pegasus", "SHOTGUN"], ["Taurus", "SHOTGUN"], ["Hippogriff", "SHOTGUN"], ["Pegasus", "MG"]],
		"squad_rush": [["Hippogriff", "MISSILE"], ["Pegasus", "SHOTGUN"], ["Denali", "MG"], ["Hornet", "MISSILE"], ["Pegasus", "MG"]],
		"personality": {"role": "attacker", "range_k": 0.9, "retreat_hp": 0.3}},    # reloads fast, presses
}

static var _deck: Array = []
static var _elite_deck: Array = []

## Next callsign; `taken` = names already in this roster (a fresh reshuffle can't repeat them).
static func next_name(taken: Array = [], elite := false) -> String:
	var deck: Array = _elite_deck if elite else _deck
	if deck.is_empty():
		deck.append_array(ELITE.keys() if elite else NAMES)
		deck.shuffle()
	for i in deck.size():
		if not taken.has(deck[i]):
			return deck.pop_at(i)
	return deck.pop_back()
