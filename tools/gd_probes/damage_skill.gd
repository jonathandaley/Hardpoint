extends Node
# The Damage pilot skill ("Every weapon you mount hits harder.") reaches every catalog weapon's stated damage, lowest and
# highest case (audit 2026-12-24: shotguns and Patience deal their own damage_close / damage_far, min / max_damage,
# which it skipped) -- and the server's cap on a hit (Mech.request_damage) lets the raised damage through.
# A splash, a burn and the orbital's rim keep their own numbers whatever the skill (the owner's call): their high end is
# what is checked there.

const Lobby := preload("res://scripts/Lobby.gd")
const SlotDef := preload("res://scripts/WeaponSlotDef.gd")
const OWN_LOW := ["MISSILE", "MORTAR", "SWARM", "ORBITAL"]  # damage_range's low end is their splash / rim

func _ready() -> void:
	var bad: Array = []
	var k := 1.0 + Game.skill_effect_in({"damage": 12}, "damage")
	var n := 0
	for c in Lobby.WEAPON_CATALOG:
		var got: Array = []
		for lv in [0, 12]:
			var m: Node = (load("res://scenes/mech/Mech.tscn") as PackedScene).instantiate()
			add_child(m)
			var slot := SlotDef.new()
			slot.slot_size = int(c["slot_size"])
			slot.weapon_scene = load(c["path"])
			m.call("configure_weapons", [slot])
			m.set("pilot_skills", {"damage": lv})
			m.call("apply_pilot_skills")
			var w: Node = (m.call("get_weapons") as Array)[0]
			got.append(w.call("damage_range"))
			var cap: float = float(w.get("max_damage")) if "max_damage" in w else float(w.get("damage"))
			var one: float = (got[-1] as Vector2).y / (float(w.get("pellet_count")) if "pellet_count" in w else float(w.get("burst_count")) if "burst_count" in w else 1.0)
			if one > cap * 1.5:
				bad.append("%s: a %.1f hit is over the server's cap (%.1f x 1.5)" % [c["name"], one, cap])
			m.free()
		n += 1
		if absf((got[1] as Vector2).y / (got[0] as Vector2).y - k) > 0.001:
			bad.append("%s: Damage 12 takes its top hit from %.1f to %.1f (want x%.2f)" % [c["name"], got[0].y, got[1].y, k])
		if not String(c["name"]).get_slice(" ", 0) in OWN_LOW and absf((got[1] as Vector2).x / (got[0] as Vector2).x - k) > 0.001:
			bad.append("%s: Damage 12 takes its lowest hit from %.1f to %.1f (want x%.2f)" % [c["name"], got[0].x, got[1].x, k])
	if not bad.is_empty() or n == 0:
		push_error("[probe] damage_skill FAIL: " + "; ".join(bad))
		get_tree().quit(1)
		return
	print("[probe] damage_skill done (%d weapons)" % n)
	get_tree().quit(0)
