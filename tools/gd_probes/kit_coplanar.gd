extends Node
# T742 probe (HUMAN_FOUND: "Mesh race in everest cross in the middle."): two unrotated kit boxes of one part whose
# same-facing faces lie on one plane and overlap flicker (z-fight) there -- Everest's cross bars did. No overlap of
# MIN_AREA or more anywhere in MechKit.DATA. ponytail: slivers under MIN_AREA (a few mm wide) are left alone.

const Kit := preload("res://scripts/MechKit.gd")
const MIN_AREA := 0.01
const EPS := 0.0001

func _ready() -> void:
	var bad := []
	for mech in Kit.DATA:
		for part in Kit.DATA[mech]:
			var boxes = Kit.DATA[mech][part]
			if not (boxes is Array):
				continue
			var flat := []
			for b in boxes:
				if b is Array and b.size() == 10 and absf(b[6]) + absf(b[7]) + absf(b[8]) < EPS:
					flat.append(b)
			for i in flat.size():
				for j in range(i + 1, flat.size()):
					var a: Array = flat[i]
					var c: Array = flat[j]
					for ax in 3:
						for side in [-1.0, 1.0]:
							if absf(a[3 + ax] + side * a[ax] / 2.0 - c[3 + ax] - side * c[ax] / 2.0) > EPS:
								continue
							var area := 1.0
							for o in 3:
								if o != ax:
									area *= maxf(0.0, minf(a[3 + o] + a[o] / 2.0, c[3 + o] + c[o] / 2.0) - maxf(a[3 + o] - a[o] / 2.0, c[3 + o] - c[o] / 2.0))
							if area >= MIN_AREA:
								bad.append("%s %s boxes %d/%d axis %d (%.3f m2)" % [mech, part, i, j, ax, area])
	if not bad.is_empty():
		push_error("[probe] kit_coplanar: coplanar overlapping faces: " + ", ".join(bad))
	print("[probe] kit_coplanar done (%d)" % bad.size())
	get_tree().quit(0)
