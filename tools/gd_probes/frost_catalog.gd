extends Node
# T664 probe (FROST BEAM in the game's lists; user 2026-12-09 picked "Frost beam (light + heavy)" from: "Low
# damage, slows the target while it's held on ... Nothing counters very fast lights today except hitscan
# guns."): RIME LT / RIME HV are in Lobby.WEAPON_CATALOG (names, long names, slot sizes) as FrostBeam
# scenes of the right size; low damage (burst DPS under the laser's of the same size; T768: was under half) and a shorter
# reach than the laser, the heavy out-hitting and out-reaching the light; the hangar "i" box, the TRY IT
# drill, the HUD icon and the kit model all know it; and bots carry it only on mechs it suits (the shield
# mechs and brawlers, never the snipers / missile boats / medic / Denali).

const Lobby := preload("res://scripts/Lobby.gd")
const H := preload("res://scripts/Hangar.gd")
const WeaponKit := preload("res://scripts/WeaponKit.gd")
const WeaponVisuals := preload("res://scripts/WeaponVisuals.gd")
const SUITED := ["Kestrel", "Everest", "Taurus", "Kanchenjunga", "Swift", "Cesh"]
const NEVER := ["Slip", "Seeker", "Hornet", "Hippogriff", "Vesuvius", "Denali", "Heron"]

func _fail(msg: String) -> void:
	push_error("[probe] frost_catalog FAIL: " + msg)
	get_tree().quit(1)

func _cat(name: String) -> int:
	for i in Lobby.WEAPON_CATALOG.size():
		if Lobby.WEAPON_CATALOG[i]["name"] == name:
			return i
	return -1

func _burst(w: Node) -> float:
	return float(w.get("damage")) * float(w.get("fire_rate"))

func _ready() -> void:
	Game.fixed_bots = ""  # the random draw itself
	var bad: Array = []
	var guns := {}
	for want in [["RIME LT", "RIME LIGHT", 0, "LASER LT"], ["RIME HV", "RIME HEAVY", 1, "LASER HV"]]:
		var i := _cat(want[0])
		if i < 0:
			bad.append("%s missing from WEAPON_CATALOG" % want[0])
			continue
		var e: Dictionary = Lobby.WEAPON_CATALOG[i]
		if e["long"] != want[1] or int(e["slot_size"]) != want[2]:
			bad.append("%s: long %s, slot %s (want %s, %d)" % [want[0], e["long"], e["slot_size"], want[1], want[2]])
		var w: Node = (load(e["path"]) as PackedScene).instantiate()
		var laser: Node = (load(Lobby.WEAPON_CATALOG[_cat(want[3])]["path"]) as PackedScene).instantiate()
		guns[want[2]] = w
		if not (w is FrostBeam) or int(w.get("slot_size")) != want[2]:
			bad.append("%s: %s is not a slot-%d FrostBeam" % [want[0], e["path"], want[2]])
		# T768 (user 2026-12-15: "Rime is too weak."): x1.75 -- still under the laser's (it slows too), was under half
		if _burst(w) >= 0.85 * _burst(laser):
			bad.append("%s burst %.1f DPS, not under %s's %.1f" % [want[0], _burst(w), want[3], _burst(laser)])
		if float(w.get("range")) >= float(laser.get("range")):
			bad.append("%s reaches %.0f m, the laser %.0f" % [want[0], w.get("range"), laser.get("range")])
		var tip := H.weapon_tip(i)
		var desc: String = H.WEAPON_DESC.get("RIME", "")
		if desc == "" or not tip.contains(desc):
			bad.append("%s's hangar info box has no frost text:\n%s" % [want[0], tip])
		var drill: Dictionary = load("res://scripts/Tutorial.gd").drill_weapon(e)
		if String(drill["steps"][0]["text"]).begins_with("Aim at the target and fire"):
			bad.append("%s's TRY IT drill has only the generic text" % want[0])
		var hud: Node = load("res://scripts/WeaponHUD.gd").new()
		var icon: String = hud.call("_weapon_icon_path", w)
		hud.free()
		if icon == "" or not ResourceLoader.exists(icon):
			bad.append("%s has no HUD icon (%s)" % [want[0], icon])
		laser.free()
	if not WeaponKit.DATA.has(WeaponVisuals.kit_name("res://scenes/weapons/FrostBeamLight.tscn")):
		bad.append("no kit model for FrostBeam")
	if guns.size() == 2:
		for k in ["damage", "range"]:
			if float(guns[1].get(k)) <= float(guns[0].get(k)):
				bad.append("RIME HV %s %s not over the LT's %s" % [k, guns[1].get(k), guns[0].get(k)])
		var r: float = float(guns[1].get("range")) / float(guns[0].get("range"))
		if absf(r - 150.0 / 120.0) > 0.01:  # the laser's LT / HV reach ratio
			bad.append("HV / LT reach %.2f, the laser's is 1.25" % r)
	for w in guns.values():
		w.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = 664
	for name in SUITED + NEVER:
		var md: Resource = load("res://resources/mechs/%s.tres" % name)
		var frost := 0
		for i in 300:
			var p: String = Lobby.bot_weapon_paths(md, rng)[0]
			if p.get_file().begins_with("FrostBeam"):
				frost += 1
		if name in SUITED and frost == 0:
			bad.append("%s (suits it) never drew a frost beam in 300" % name)
		if name in NEVER and frost > 0:
			bad.append("%s drew a frost beam %d / 300 (want never)" % [name, frost])
	if not bad.is_empty():
		_fail("; ".join(bad))
		return
	print("[probe] frost_catalog done (LT %s, HV %s)" % [Lobby.WEAPON_CATALOG[_cat("RIME LT")]["path"].get_file(), Lobby.WEAPON_CATALOG[_cat("RIME HV")]["path"].get_file()])
	get_tree().quit(0)
