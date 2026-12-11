extends Node
# T696 measure: rides a balance_match; each second, per beacon: owner seconds, and for every live bot within
# 15 m of a beacon its team doesn't own, which _passing_beacon gate says no (or none: "open").
var _t := 0.0
var held := {}  # beacon -> [team0 s, team1 s, neutral s]
var why := {}   # beacon -> {reason: bot-seconds}
func _physics_process(delta: float) -> void:
	_t += delta
	if _t < 1.0:
		return
	_t -= 1.0
	var bs := get_tree().get_nodes_in_group("beacons")
	for b in bs:
		var k := "%d,%d" % [roundi(b.global_position.x), roundi(b.global_position.z)]
		if not held.has(k):
			held[k] = [0, 0, 0]; why[k] = {}
		held[k][int(b.get("owner_team")) if int(b.get("owner_team")) >= 0 else 2] += 1
	var ais: Array = get_tree().root.find_children("*", "", true, false).filter(func(n): return "_claimed_beacon" in n)
	for src in ais:
		var pm = src.get_parent().get("pawn")
		if pm == null or not is_instance_valid(pm) or pm.get("is_dead"):
			continue
		var team := int(src.get("_own_team"))
		for b in bs:
			if int(b.get("owner_team")) == team:
				continue
			var d := Vector2(pm.global_position.x - b.global_position.x, pm.global_position.z - b.global_position.z).length()
			if d >= 15.0:
				continue
			var k := "%d,%d" % [roundi(b.global_position.x), roundi(b.global_position.z)]
			var r: String
			if d < 6.0:
				r = "in_ring"
			elif src.get("_claimed_beacon") == b:
				r = "claimed_it"
			elif not src.call("_preset")["tactics"]:
				r = "no_tactics"
			elif src.get("_has_clear_shot"):
				r = "clear_shot"
			elif d >= float(src.get("PASS_M")):
				r = "beyond_pass_m"
			elif int(src.call("_enemies_near", b.global_position, float(src.get("PASS_FOE_M")))) > 0:
				r = "foe_near"
			else:
				r = "open"
			why[k][r] = int(why[k].get(r, 0)) + 1
func _exit_tree() -> void:
	print("[t696] ", JSON.stringify({"held": held, "why": why}))
