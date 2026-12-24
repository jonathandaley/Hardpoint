extends Node
# The visual smoothness test (user 2026-12-24: "a visual smoothness test, making sure the layout makes sense") -- its
# motion half, on demand like feel_check (not a suite gate). It plays scripted sequences and samples, every frame, the
# camera that is really on screen (the match's, the launch bay's, the loading screen's frigate view), what covers it,
# the bodies in view and the work done, then flags:
#   jump      one frame's move / turn / zoom far beyond what the frames around it predict (a cut, a snap)
#   speed     the camera starts or stops moving in one frame (no ease)
#   shiver    rapid back-and-forth
#   pop       a body in view that appears or vanishes in one frame, big on screen, with no fade / shrink
#   cover     a full-screen cover (picker, starfield, loading screen) that comes or goes in one frame
#   facing    the way the view faces before the landing differs from where the pilot ends up facing
#   mech      a mech in view that jumps
#   work      a frame that creates far more nodes / runs far longer in script than the frames around it
# A cut someone decided on is in INTENDED, by name with its reason: it is still measured and listed, only not failed.
# Writes <out>/report.txt (failures first), quits 1 when anything fails, 2 when refused.
#   xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --path . --resolution 1280x720 --audio-driver Dummy \
#     --fixed-fps 60 res://tools/feel/motion_check.tscn -- <out dir> [--only a,b] [--draw] [--list]
#   ... --fixed-fps 144 ... -- <out dir> --only refresh      (a fast screen: how often the view stands still)
# --fixed-fps 60 is required: a sample is 1/60 s whatever the machine does. By default the 3D view is not drawn (cameras
# and nodes behave the same; 2-4 min in all on 2 cores); --draw draws it and saves a before | after PNG per finding
# (a few sequences at a time: software GL is ~10 x slower). It refuses to run with a real audio driver.
# selftest always runs first: a straight walk must come out clean and an injected jump, turn, zoom, shiver and pop must
# all be caught -- else the checker is blind and the run fails whatever the rest says.
# ponytail: camera shake is switched off for the run (it is noise by design); script ms on a shared machine are only
# compared with the same run's own median -- node counts are the hard number. One match on one machine: a client's
# interpolated / predicted motion is not covered here (the sync harness has it).

const LIMITS := {
	"jump_m": 0.30,        # a frame's move beyond the prediction (12 m/s of walking is 0.2 m a frame, predicted)
	"jump_deg": 3.0,       # ... turn
	"jump_fov": 1.5,       # ... zoom, degrees (an orthographic view: % of its size)
	"speed_m": 0.5,        # a start / stop that lasts: per frame (30 m/s at once)
	"noise_x": 6.0,        # and this many times the median of the frames around it
	"shiver_n": 4,         # reversals within SHIVER_WIN frames ...
	"shiver_m": 0.02,      # ... of steps at least this long
	"shiver_deg": 0.25,
	"pop_frac": 0.10,      # a body this share of the view's height
	"cover_step": 0.5,     # a cover's opacity change in one frame
	"facing_deg": 10.0,    # shown before the landing vs the pilot's own view after it
	"mech_m": 0.6,         # a mech's move beyond the prediction
	"work_nodes": 150,     # nodes created in one uncovered frame
	"work_x": 15.0,        # script time against the sequence's median ...
	"work_ms": 12.0,       # ... and at least this long
}
const SHIVER_WIN := 10
const HID := 0.9         # a change under a cover this opaque isn't seen
const DropPod := preload("res://scripts/DropPod.gd")
const LaunchBay := preload("res://scripts/LaunchBay.gd")
const FrigateView := preload("res://scripts/FrigateView.gd")
const AttractReel := preload("res://scripts/attract/AttractReel.gd")

## Cuts and pops decided on: [sequence (glob), marker (glob), kind (glob), what (glob), reason]. The marker is the
## script step just before the frame. What isn't here fails.
const INTENDED := [
	["*", "pick_shown", "cover", "*", "pickers replace the view at once (T267: the ride, 'before switching to the mech picker')"],
	["*", "pod_ride", "cover", "*", "T267: the ride, then the picker takes the screen"],
	["*", "mech_picked", "cover", "*", "mech picker -> spawn map: two pages of one menu"],
	["*", "spawn_picked", "cover", "*", "the picker gives way to the launch bay, or on a respawn to its falling pod (T754)"],
	["*", "spawn_picked", "jump", "*", "same cut: the camera behind the picker moves to the pod"],
	["*", "impact", "speed", "view DropPod*", "the pod hits the ground: it stops"],
	["*", "impact", "pop", "*Mech_* in its pod", "T754: the mech is shown inside the closed pod as it lands"],
	["*", "tab", "jump", "*", "TAB: the spectator changes mechs"],
	["*", "*", "pop", "Mech_* (dead)", "T267: the wreck goes in its own explosion"],
	["*", "*", "pop", "EjectPod*", "T267: the canister fires out of the wreck, and ends in a last puff at the top"],
	["*", "*", "pop", "effect", "flashes, casings, smoke puffs, sparks and rubble are born at full size"],
	["views", "to_first", "pop", "Mech_0_0", "T802: first person leaves the own body out; it goes as the camera reaches the eye (how close: probe shoulder_cam)"],
	["drop_first", "landed", "pop", "Mech_r0_s1", "T802: the same, landing in first person"],
	["reel", "*", "pop", "Wall_*", "Wall.RISE_S: a wall rises in 0.25 s; the reel's wall clock can skip the start of it"],
	["reel", "shot*", "cover", "*ReelFreeze", "T792: the last frame freezes over the cut, then fades"],
]

var _out := ""
var _only: PackedStringArray = []
var _draw := false
var _fails: Array = []
var _known: Array = []
var _lines: Array = []
var _told := {}  # [index in _fails, line, "the other sequences that show it"]

# ---- the recording of the running sequence
var _seq := ""
var _on := false
var _marks: Array = []        # [frame, name]
var _ch := {}                 # channel -> [{f, cam, pos, q, fov, ortho}]
var _cover := PackedFloat32Array()
var _cover_name: Array = []
var _script_ms := PackedFloat32Array()
var _nodes := PackedInt32Array()
var _node_kinds: Array = []
var _pops: Array = []         # [frame, what, share, came]
var _mechs := {}              # mech name -> [[f, pos]]
var _f := 0
var _added := 0
var _added_by := {}
var _t0 := 0
var _bodies := {}             # instance id -> GeometryInstance3D
var _seen := {}               # id -> last look of a body on screen
var _shown := {}              # id -> true: shown last frame, in the frame or not
var _head: Node               # first in every frame: the script clock starts
var _img: Image = null
var _img_ride: Image = null   # the last frame before the landing
var _shot_q: Array = []       # [frame, label] to save once drawn
var _shots := 0
var _wall := false            # the title reel runs on the wall clock: steps are scaled to 1/60 s
var _wall_t := 0
var _dts := PackedFloat32Array()

class Head extends Node:
	var owner_check: Node
	func _physics_process(_d: float) -> void:
		_process(0.0)
	func _process(_d: float) -> void:
		if owner_check._t0 == 0:
			owner_check._t0 = Time.get_ticks_usec()

# ---------------------------------------------------------------- sampling

## One sample per drawn frame, just before it is drawn: scripts, timers, tweens and freed nodes have all had their say.
func _sample_frame() -> void:
	if not _on:
		return
	_script_ms.append((Time.get_ticks_usec() - _t0) / 1000.0 if _t0 > 0 else 0.0)
	_t0 = 0
	_nodes.append(_added)
	_node_kinds.append(_added_by)
	_added = 0
	_added_by = {}
	var now := Time.get_ticks_usec()
	_dts.append(clampf((now - _wall_t) / 1e6 * 60.0, 0.05, 60.0) if _wall else 1.0)
	_wall_t = now
	var cov := _covering()
	_cover.append(cov[0])
	_cover_name.append(cov[1])
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_sample("view", cam)
	for n in get_tree().get_nodes_in_group("_motion_subview"):
		var c := n.get("_cam") as Camera3D
		if c != null and c.is_inside_tree() and (n as Control).is_visible_in_tree():
			_sample("bay" if n is LaunchBay else "frigate", c)
	_look_at_bodies(cam, cov[0])
	for p in get_tree().get_nodes_in_group("_motion_pod"):
		if p.get("local") and p.call("landed") and not p.has_meta("_motion_hit"):
			p.set_meta("_motion_hit", true)
			_mark("impact")
	for m in get_tree().get_nodes_in_group("mechs"):
		if (m as Node3D).is_visible_in_tree() and not m.get("is_dead"):
			if not _mechs.has(m.name):
				_mechs[m.name] = []
			_mechs[m.name].append([_f, (m as Node3D).global_position])
	if _draw:
		_draw_watch(cam)
	_f += 1

func _sample(ch: String, cam: Camera3D) -> void:
	if not _ch.has(ch):
		_ch[ch] = []
	var ortho := cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	_ch[ch].append({"f": _f, "cam": _cam_name(cam), "pos": cam.global_position,
		"q": cam.global_basis.orthonormalized().get_rotation_quaternion(), "fov": cam.size if ortho else cam.fov, "ortho": ortho})

func _cam_name(cam: Node) -> String:
	var n := cam
	while n != null and n.get_script() == null and String(n.name).begins_with("@"):
		n = n.get_parent()
	return String((n if n != null else cam).name) + ("" if n == cam else "/cam")

## What hides the 3D view right now: [opacity 0..1, names]. Only known full-screen covers count; the re-entry heat and
## the damage tint are see-through by design.
func _covering() -> Array:
	var clear := 1.0
	var names := PackedStringArray()
	for l in [Game.get("loading")]:
		if is_instance_valid(l) and not l.is_queued_for_deletion():
			clear *= 1.0 - _alpha(l.get("_stars"))
			names.append("LoadingScreen")
	for pod in get_tree().get_nodes_in_group("_motion_pod"):
		var ov = pod.get("_overlay")
		if is_instance_valid(ov) and ov.has_node("DropBayStars"):
			var a := _alpha(ov.get_node("DropBayStars"))
			if a > 0.0:
				clear *= 1.0 - a
				names.append("DropBay")
	var arena := get_tree().root.get_node_or_null("Arena")
	var hud = arena.get("hud") if arena != null else null
	if is_instance_valid(hud) and (hud as CanvasLayer).visible:
		var picker = hud.get("_squad_picker")
		if is_instance_valid(picker) and not picker.is_queued_for_deletion():
			clear *= 1.0 - _alpha(picker)
			names.append("MechPicker")
		for u in hud.get("_spawn_ui"):
			if is_instance_valid(u) and u.name == "SpawnStars" and not u.is_queued_for_deletion():
				clear *= 1.0 - _alpha(u)
				names.append("SpawnMap")
	for bg in get_tree().get_nodes_in_group("_motion_title"):
		clear *= 1.0 - _alpha(bg)
		names.append("Title")
	for fr in get_tree().get_nodes_in_group("_motion_freeze"):
		var a := _alpha(fr) if (fr as TextureRect).texture != null else 0.0
		if a > 0.0:
			clear *= 1.0 - a
			names.append("ReelFreeze")
	return [1.0 - clear, "+".join(names)]

func _alpha(c) -> float:
	if not is_instance_valid(c) or not (c as CanvasItem).is_visible_in_tree():
		return 0.0
	var a: float = (c as ColorRect).color.a if c is ColorRect and (c as ColorRect).material == null else 1.0
	var n := c as Node
	while n is CanvasItem:
		a *= (n as CanvasItem).modulate.a
		n = n.get_parent()
	return a

func _on_node_added(n: Node) -> void:
	_added += 1
	if _on:
		var k := n.get_class()
		_added_by[k] = int(_added_by.get(k, 0)) + 1
	if n is GeometryInstance3D:
		_bodies[n.get_instance_id()] = n
	elif n is SubViewportContainer and (n is LaunchBay or n is FrigateView):
		n.add_to_group("_motion_subview")
	elif n is TextureRect and n.name == "ReelFreeze":
		n.add_to_group("_motion_freeze")
	elif n.name == "Background" and n.get_parent().name == "TitleScreen":
		n.add_to_group("_motion_title")
	elif n is DropPod:
		n.add_to_group("_motion_pod")
	elif n is SubViewport and not _draw:
		(n as SubViewport).set.call_deferred("disable_3d", true)

## The thing a mesh belongs to: "vfx" for effects, the pod / mech / pickup / map otherwise.
func _owner_of(n: Node) -> String:
	var p := n
	while p != null and p.get_parent() != null:
		var up := p.get_parent()
		if up == get_tree().root or String(up.name) == "Arena" or up == self:
			break
		p = up
	var nm := String(p.name)
	if p.get_parent() == get_tree().root and not nm in ["Arena", "MotionCheck"] or p.get_script() == null and nm.begins_with("@"):
		return "effect"
	if nm in ["Casings", "FxPool", "WallRubble", "Explosion"]:
		return "effect"
	if p.is_in_group("mechs"):
		var g := n
		while g != p and not g is WeaponBase:
			g = g.get_parent()
		if g != p and p.get("is_dead") == false and (p as Node3D).visible:
			return "effect"  # a gun's flash, beam or glow (its mech is there)
		if p.get("is_dead"):
			return nm + " (dead)"
		if p.get_meta("staged", false) or p.get_meta("dropping", false):
			return nm + " in its pod"
	return nm

## Bodies on screen: a look at each (where, how big, how solid) every frame; one that was there and is gone, or is there
## and wasn't, is a pop -- unless it faded or shrank first, left the frame, or stands behind something.
func _look_at_bodies(cam: Camera3D, cover: float) -> void:
	var seen := {}
	var shown := {}
	if cam != null and cover < HID:
		var origin := cam.global_position
		var fwd := -cam.global_basis.z
		var tan_v := tan(deg_to_rad(cam.fov) * 0.5)
		var was := _ch["view"] as Array
		var cut: bool = was.size() > 1 and (was[-1]["f"] != was[-2]["f"] + 1 or was[-1]["pos"].distance_to(was[-2]["pos"]) > 3.0)
		for id in _bodies.keys():
			var b = _bodies[id]
			if not is_instance_valid(b):
				_bodies.erase(id)
				continue
			var g := b as GeometryInstance3D
			if not g.is_inside_tree() or not g.is_visible_in_tree() or (g.layers & cam.cull_mask) == 0 or g.get_viewport() != get_viewport():
				continue
			shown[id] = true
			var box := g.get_aabb()
			var at := g.global_transform * box.get_center()
			var to := at - origin
			var d := to.dot(fwd)
			var r := (g.global_basis * box.size).length() * 0.5
			var inside := to.length() < r * 0.6
			if d < 0.2 and not inside:
				continue
			var share := r / (maxf(d, 0.2) * tan_v)
			if share < float(LIMITS["pop_frac"]) * 0.5 or not (inside or cam.is_position_in_frustum(at)):
				continue
			seen[id] = {"at": at, "r": r, "share": minf(share, 9.9), "a": _solid(g), "who": _owner_of(g)}
		if not cut and not _shown.is_empty() and not _cover.is_empty():
			var pops := {}
			for id in seen:
				if not _shown.has(id):
					_count_pop(pops, seen[id], true, origin, cam)
			for id in _seen:
				if not seen.has(id):
					var b = _bodies.get(id)
					if is_instance_valid(b) and b.is_inside_tree() and b.is_visible_in_tree() and (b.layers & cam.cull_mask) != 0:
						continue  # left the frame, or got small: still there
					var look: Dictionary = _seen[id]
					if is_instance_valid(b) and b.is_inside_tree():
						look["who"] = _owner_of(b)  # (dead by now, say)
					_count_pop(pops, look, false, origin, cam)
			for k in pops:
				var who: String = k[0]
				if who.begins_with("Mech_") and pops[k][1] < 4 and pops[k][0] < 4.0:  # one part of it: an ability's glow or ring
					who = "effect"
				_pops.append([_f, who, pops[k][0], k[1]])
				if _draw and who != "effect":
					_shot_q.append([_f, "pop_%s" % who])
	_seen = seen
	_shown = shown

func _count_pop(pops: Dictionary, look: Dictionary, came: bool, origin: Vector3, cam: Camera3D) -> void:
	var to: Vector3 = look["at"] - origin
	var inside: bool = to.length() < look["r"] * 0.6  # the eye is in it
	if look["share"] < float(LIMITS["pop_frac"]) or look["a"] < 0.25 or not (inside or cam.is_position_in_frustum(look["at"])):
		return
	var q := PhysicsRayQueryParameters3D.create(origin, look["at"] - to.normalized() * minf(look["r"], to.length() * 0.5), 1)
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		return
	var k := [look["who"], came]
	var was: Array = pops.get(k, [0.0, 0])
	pops[k] = [maxf(was[0], look["share"]), was[1] + 1]

func _solid(g: GeometryInstance3D) -> float:
	var a := 1.0 - g.transparency
	var sc := g.global_basis.get_scale().abs()
	if minf(sc.x, minf(sc.y, sc.z)) < 0.12 * maxf(sc.x, maxf(sc.y, sc.z)):
		return 0.0  # squashed flat: growing out of nothing or shrinking into it (a wall rising)
	var m := g.material_override as BaseMaterial3D
	if m != null and m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		a *= m.albedo_color.a
		if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:  # a drop pod fades speck by speck
			a *= 1.0 - m.alpha_scissor_threshold
	return a

# ---------------------------------------------------------------- pictures (--draw)

var _prev_step := Vector3.ZERO
var _last_pos := Vector3.ZERO
var _last_q := Quaternion.IDENTITY

func _draw_watch(cam: Camera3D) -> void:
	if cam == null:
		return
	var step := cam.global_position - _last_pos
	var q := cam.global_basis.orthonormalized().get_rotation_quaternion()
	if _f > 1 and ((step - _prev_step).length() > float(LIMITS["jump_m"]) or rad_to_deg(q.angle_to(_last_q)) > 6.0):
		_shot_q.append([_f, "view"])
	_prev_step = step
	_last_pos = cam.global_position
	_last_q = q

func _after_draw() -> void:
	if not _on or not _draw:
		return
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	if not _shot_q.is_empty() and _img != null and _shots < 80 and _img.get_size() == img.get_size():
		_save_pair(_img, img, "%s_f%04d_%s" % [_seq, _shot_q[0][0], _shot_q[0][1]])
		_shots += 1
	_shot_q.clear()
	_img = img

func _save_pair(before: Image, after: Image, name: String) -> void:
	var w := after.get_width()
	var h := after.get_height()
	var pair := Image.create(w * 2 + 8, h, false, Image.FORMAT_RGB8)
	pair.blit_rect(before, Rect2i(0, 0, w, h), Vector2i.ZERO)
	pair.blit_rect(after, Rect2i(0, 0, w, h), Vector2i(w + 8, 0))
	pair.save_png(_out.path_join(name.replace(" ", "_").validate_filename() + ".png"))

# ---------------------------------------------------------------- judging

func _begin(seq: String) -> void:
	_seq = seq
	_marks = [[0, "start"]]
	_ch = {}
	_cover = PackedFloat32Array()
	_cover_name = []
	_script_ms = PackedFloat32Array()
	_nodes = PackedInt32Array()
	_node_kinds = []
	_pops = []
	_mechs = {}
	_dts = PackedFloat32Array()
	_seen = {}
	_shown = {}
	_f = 0
	_added = 0
	_added_by = {}
	_wall_t = Time.get_ticks_usec()
	_t0 = 0
	_on = true
	print("[motion] %s ..." % seq)

func _mark(name: String) -> void:
	_marks.append([_f, name])

func _marker_at(f: int) -> Array:  # [name, frames since]
	var out: Array = _marks[0]
	for m in _marks:
		if m[0] <= f:
			out = m
	return [out[1], f - int(out[0])]

## Ends the recording and judges it; returns what it found ([kind, frame, text]), reported unless `quiet`.
func _end(quiet := false) -> Array:
	_on = false
	var hits: Array = []
	for ch in _ch:
		_judge_camera(ch, _ch[ch], hits)
	for f in range(1, _cover.size()):
		var a := _cover[f - 1]
		var b := _cover[f]
		if absf(b - a) > float(LIMITS["cover_step"]):
			hits.append(["cover", f, "%s" % [_cover_name[f] if b > a else _cover_name[f - 1]],
				"%s in one frame (opacity %.2f -> %.2f)" % ["covers the view" if b > a else "uncovers the view", a, b]])
		elif a > HID and b > HID and not Array(_cover_name[f].split("+")).any(func(c): return c in _cover_name[f - 1]):
			hits.append(["cover", f, "%s -> %s" % [_cover_name[f - 1], _cover_name[f]], "one full screen replaces another in one frame"])
	for p in _pops:
		hits.append(["pop", p[0], p[1], "%s in one frame, %d%% of the view's height" % ["appears" if p[3] else "vanishes", roundi(p[2] * 100.0)]])
	for m in _mechs:
		var s: Array = _mechs[m]
		for i in range(2, s.size()):
			if s[i][0] != s[i - 2][0] + 2:
				continue
			var r: float = ((s[i][1] - s[i - 1][1]) / _dts[s[i][0]] - (s[i - 1][1] - s[i - 2][1]) / _dts[s[i][0] - 1]).length()
			if r > float(LIMITS["mech_m"]) and _cover[s[i][0]] < HID and _cover[s[i][0] - 1] < HID:
				hits.append(["mech", s[i][0], m, "moves %.2f m beyond the frame before" % r])
	_judge_work(hits)
	hits = _merge(hits)
	if not quiet:
		_report(hits)
	return hits

func _judge_camera(ch: String, s: Array, hits: Array) -> void:
	var n := s.size()
	var dp := PackedVector3Array()   # per frame: the move, and the turn as an axis * degrees
	var dq := PackedVector3Array()
	var dz := PackedFloat32Array()
	var ok: Array = []
	dp.resize(n)
	dq.resize(n)
	dz.resize(n)
	for i in range(1, n):
		var k := 1.0 / _dts[s[i]["f"]]
		var q: Quaternion = (s[i - 1]["q"] as Quaternion).inverse() * (s[i]["q"] as Quaternion)
		if q.w < 0.0:
			q = -q
		dp[i] = (s[i]["pos"] - s[i - 1]["pos"]) * k
		dq[i] = q.get_axis() * rad_to_deg(q.get_angle()) * k if q.get_angle() > 1e-5 else Vector3.ZERO
		dz[i] = ((s[i]["fov"] - s[i - 1]["fov"]) * (100.0 / maxf(s[i - 1]["fov"], 0.1) if s[i]["ortho"] else 1.0)) * k
		var f: int = s[i]["f"]
		ok.append(f == s[i - 1]["f"] + 1 and (ch != "view" or (_cover[f] < HID and _cover[f - 1] < HID)))
	ok.push_front(false)
	var rp := PackedFloat32Array()
	var rq := PackedFloat32Array()
	var rz := PackedFloat32Array()
	rp.resize(n)
	rq.resize(n)
	rz.resize(n)
	for i in range(2, n):
		if ok[i] and ok[i - 1]:
			rp[i] = (dp[i] - dp[i - 1]).length()
			rq[i] = (dq[i] - dq[i - 1]).length()
			rz[i] = absf(dz[i] - dz[i - 1])
		elif ok[i]:  # the first frame after a cover went: no history to predict from
			rp[i] = 0.0
	for i in range(2, n):
		for t in [["jump_m", rp, "m"], ["jump_deg", rq, "deg"], ["jump_fov", rz, "fov"]]:
			var r: float = (t[1] as PackedFloat32Array)[i]
			if r <= float(LIMITS[t[0]]) or r <= float(LIMITS["noise_x"]) * _around(t[1], i):
				continue
			var a: float = dp[i - 1].length() if t[2] == "m" else dq[i - 1].length() if t[2] == "deg" else absf(dz[i - 1])
			var b: float = dp[i].length() if t[2] == "m" else dq[i].length() if t[2] == "deg" else absf(dz[i])
			var c := b
			if i + 1 < n and ok[i + 1]:
				c = dp[i + 1].length() if t[2] == "m" else dq[i + 1].length() if t[2] == "deg" else absf(dz[i + 1])
			# a lone step (the frame after is back to normal) is a jump; one that lasts is a change of speed
			var lone := b > a and c < a + (b - a) * 0.5
			var cams := "" if s[i]["cam"] == s[i - 1]["cam"] else " (%s -> %s)" % [s[i - 1]["cam"], s[i]["cam"]]
			var u: String = {"m": "m", "deg": "deg", "fov": "% size" if s[i]["ortho"] else "deg fov"}[t[2]]
			if not lone and cams == "" and t[2] == "m" and r <= float(LIMITS["speed_m"]):
				continue
			if lone or cams != "":
				hits.append(["jump", s[i]["f"], "%s %s" % [ch, s[i]["cam"]], "%.2f %s in one frame (%.2f the frame before, %.2f after)%s" % [b, u, a, c, cams]])
			else:
				hits.append(["speed", s[i]["f"], "%s %s" % [ch, s[i]["cam"]], "%.2f -> %.2f %s a frame (%.0f -> %.0f a second)" % [a, b, u, a * 60.0, b * 60.0]])
	for t in [[dp, "shiver_m", "m"], [dq, "shiver_deg", "deg"]]:
		var turns: Array = []
		for i in range(2, n):
			var x: Vector3 = (t[0] as PackedVector3Array)[i]
			var y: Vector3 = (t[0] as PackedVector3Array)[i - 1]
			if ok[i] and ok[i - 1] and x.dot(y) < 0.0 and minf(x.length(), y.length()) > float(LIMITS[t[1]]):
				turns.append(i)
				while turns[0] < i - SHIVER_WIN:
					turns.pop_front()
				if turns.size() >= int(LIMITS["shiver_n"]):
					hits.append(["shiver", s[i]["f"], "%s %s" % [ch, s[i]["cam"]], "%d reversals in %d frames, %.2f %s steps" % [turns.size(), SHIVER_WIN, x.length(), t[2]]])
					turns.clear()

func _around(r: PackedFloat32Array, i: int) -> float:  # the median of the 8 frames before and after (not next to it)
	var v: Array = []
	for j in range(maxi(2, i - 9), mini(r.size(), i + 10)):
		if absi(j - i) > 1:
			v.append(r[j])
	v.sort()
	return v[v.size() / 2] if not v.is_empty() else 0.0

func _judge_work(hits: Array) -> void:
	var ms := Array(_script_ms)
	ms.sort()
	var med: float = ms[ms.size() / 2] if not ms.is_empty() else 0.0
	for f in _nodes.size():
		if _cover[f] >= HID and (f == 0 or _cover[f - 1] >= HID or _cover_name[f].contains("ReelFreeze")):
			continue  # nobody sees the hitch (the reel's frozen frame is the frame before)
		if _nodes[f] > int(LIMITS["work_nodes"]):
			var kinds: Dictionary = _node_kinds[f]
			var top := kinds.keys()
			top.sort_custom(func(a, b): return kinds[a] > kinds[b])
			hits.append(["work", f, "nodes", "%d nodes created in one frame in view (%s); %.1f ms of script, median %.1f" % [_nodes[f],
				", ".join(top.slice(0, 4).map(func(k): return "%d %s" % [kinds[k], k])), _script_ms[f], med]])
		elif _script_ms[f] > maxf(float(LIMITS["work_ms"]), med * float(LIMITS["work_x"])):
			hits.append(["work", f, "script", "%.1f ms of script in one frame, median %.1f (%d nodes created)" % [_script_ms[f], med, _nodes[f]]])

## One finding per thing: the same kind on the same thing within 3 frames is one event, the first kept.
func _merge(hits: Array) -> Array:
	hits.sort_custom(func(a, b): return a[1] < b[1])
	var out: Array = []
	for h in hits:
		var dup := false
		for o in out:
			if o[2] == h[2] and h[1] - o[1] <= 3 and (o[0] == h[0] or o[0] in ["jump", "speed"] and h[0] in ["jump", "speed"]):
				if h[1] == o[1] and not String(o[3]).contains(h[3]):
					o[3] += "; " + h[3]
				dup = true
				break
		if not dup:
			out.append(h)
	return out

func _report(hits: Array) -> void:
	for h in hits:
		var mk := _marker_at(h[1])
		var line := "%-14s f%-4d %-22s %-7s %-28s %s" % [_seq, h[1], "%s+%d" % mk, h[0], h[2], h[3]]
		var why := ""
		for w in INTENDED:
			if _seq.match(w[0]) and String(mk[0]).match(w[1]) and String(h[0]).match(w[2]) and String(h[2]).match(w[3]) and (mk[1] <= 60 or String(w[1]).ends_with("*")):
				why = w[4]
				break
		if why != "":
			_known.append("%s  [%s]" % [line, why])
			continue
		var key := "%s|%s|%s|%s" % [mk[0], h[0], h[2], _seq if _seq.begins_with("reel") else ""]  # the same thing in an earlier sequence: said once
		if _told.has(key) and not _told[key][1].begins_with(_seq):
			_told[key][2] += (", " if _told[key][2] != "" else "") + _seq if not String(_told[key][2]).contains(_seq) else ""
		else:
			_told[key] = [_fails.size(), line, ""]
			_fails.append("FAIL " + line)
	var med := Array(_script_ms)
	med.sort()
	var top := 0
	for f in _nodes.size():
		top = f if _nodes[f] > _nodes[top] else top
	_lines.append("%-14s %4d frames, %d findings; script median %.1f ms; most nodes created in a frame: %s" % [_seq, _f, hits.size(),
		med[med.size() / 2] if not med.is_empty() else 0.0,
		"%d at f%d (%s+%d, behind %s), %.1f ms" % [_nodes[top], top, _marker_at(top)[0], _marker_at(top)[1], _cover_name[top] if _cover[top] >= HID else "nothing", _script_ms[top]] if _nodes.size() > 0 else "-"])

# ---------------------------------------------------------------- driving

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _until(cond: Callable, max_frames: int) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await get_tree().process_frame
	return cond.call()

func _mouse(px: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = px
	Input.parse_input_event(e)

func _tap(action: String) -> void:
	Input.action_press(action)
	await get_tree().process_frame
	Input.action_release(action)

const SQUAD := ["Pegasus", "Slip", "Kanchenjunga", "Hippogriff", "Everest"]

func _setup(map: String, team_size: int, mode := "beacons") -> void:
	Game.loadout["squad"] = SQUAD.map(func(n): return "res://resources/mechs/%s.tres" % n)
	Game.loadout["team_size"] = team_size
	Game.loadout["mode"] = mode
	Game.loadout["map_def"] = load("res://resources/maps/%s.tres" % map)
	Game.shoulder = 0.0
	Game.setup_sp_match()

func _arena(map: String, team_size: int, drops: bool, mode := "beacons") -> Node:
	_setup(map, team_size, mode)
	Game.force_drops = drops
	var a: Node = load("res://scenes/arena/Arena.tscn").instantiate()
	get_tree().root.add_child(a)
	get_tree().current_scene = a
	await _frames(3)
	Game.force_drops = false
	return a

func _leave(a: Node) -> void:
	get_tree().paused = false
	get_tree().current_scene = null
	if is_instance_valid(a):
		a.queue_free()
	await _frames(4)

func _still(a: Node) -> void:  # the other mechs and their pilots stand still: the runs repeat
	var me = a.get("player_mech")
	for m in get_tree().get_nodes_in_group("mechs"):
		if m != me and not m.get_meta("dropping", false):
			m.process_mode = Node.PROCESS_MODE_DISABLED
	for c in a.get_children():
		if String(c.name).begins_with("BotPlayer"):
			c.process_mode = Node.PROCESS_MODE_DISABLED

func _pick(a: Node, slot: int, spawn: int) -> void:
	var hud: Node = a.get("hud")
	_mark("mech_picked")
	hud.squad_slot_selected.emit(slot)
	await _frames(12)
	_mark("spawn_picked")
	hud.spawn_selected.emit(spawn)

## Rides `m`'s drop down to where its pilot has had control for `after` frames; compares the facing shown just before
## the landing with the pilot's own view after it (deg, flat).
func _ride(a: Node, after := 60, mouse := Vector2.ZERO) -> float:
	var m: Node3D = a.get("player_mech")
	await _until(func(): return m.get_meta("dropping", false), 30)
	var shown := Vector3.FORWARD
	var k := 0
	while m.get_meta("dropping", false) and k < 600:
		var c := get_viewport().get_camera_3d()
		if c != null:
			shown = -c.global_basis.z
		_img_ride = _img
		if mouse != Vector2.ZERO and k > 60 and k < 90:
			_mouse(mouse)
		k += 1
		await get_tree().process_frame
	_mark("landed")
	await _frames(after)
	var own := -(m.get("camera") as Camera3D).global_basis.z
	shown.y = 0.0
	own.y = 0.0
	return rad_to_deg(shown.normalized().angle_to(own.normalized()))

# ---------------------------------------------------------------- the sequences

const SEQUENCES := ["views", "start", "drop_mouse", "drop_first", "death", "last_death", "fight", "loading", "landings", "reel_data", "reel"]

## The checker checked: a straight walk with a steady turn is clean; five faults put in on purpose are all caught.
func _seq_selftest() -> bool:
	var a := await _arena("Factory", 1, false)
	await _pick(a, 0, 0)
	await _frames(3)
	_still(a)
	var me: Node3D = a.get("player_mech")
	me.set("invincible", true)
	await _frames(60)
	_begin("walk")
	Input.action_press("move_forward")
	for i in 150:
		if i > 60:
			_mouse(Vector2(3, 0))
		await get_tree().process_frame
	Input.action_release("move_forward")
	await _frames(30)
	var hits := _end(true)
	var good := hits.is_empty()
	_lines.append("selftest: a straight walk, then a steady turn: %s" % ("clean" if good else "NOT clean: %s" % str(hits)))
	var cam: Camera3D = me.get("camera")
	_begin("injected")
	await _frames(20)
	me.global_position += me.global_basis.x.normalized() * 0.6
	await _frames(30)
	(me.get("torso") as Node3D).rotate_y(deg_to_rad(8.0))
	await _frames(30)
	cam.fov += 5.0
	await _frames(30)
	var box := MeshInstance3D.new()
	box.mesh = BoxMesh.new()
	box.name = "InjectedBox"
	a.add_child(box)
	box.global_position = cam.global_position - cam.global_basis.z * 6.0
	await _frames(30)
	for i in 10:
		cam.h_offset = 0.0
		me.get("torso").rotate_y(deg_to_rad(0.6 if i % 2 == 0 else -0.6))
		await get_tree().process_frame
	await _frames(5)
	hits = _end(true)
	for want in [["jump", " m in"], ["jump", "deg in"], ["jump", "fov"], ["pop", "appears"], ["shiver", "reversals"]]:
		var got := hits.filter(func(h): return h[0] == want[0] and String(h[3]).contains(want[1]))
		_lines.append("selftest: injected %s (%s): %s" % [want[0], want[1].strip_edges(), ("caught -- f%d %s" % [got[0][1], got[0][3]]) if not got.is_empty() else "MISSED"])
		good = good and not got.is_empty()
	await _leave(a)
	return good

## V through the four views, standing; then twice quickly.
func _seq_views() -> void:
	var a := await _arena("Factory", 1, false)
	await _pick(a, 0, 0)
	await _frames(3)
	_still(a)
	(a.get("player_mech") as Node).set("invincible", true)
	await _frames(60)
	_begin("views")
	for v in ["right", "left", "first", "center"]:
		_mark("to_" + v)
		await _tap("swap_shoulder")
		await _frames(50)
	_mark("double_tap")
	await _tap("swap_shoulder")
	await _frames(6)
	await _tap("swap_shoulder")
	await _frames(50)
	_end()
	await _leave(a)

## A match as it opens: the picker, the launch bay, the ride, the landing, control.
func _seq_start(seq := "start", mouse := Vector2.ZERO, shoulder := 0.0) -> void:
	var a := await _arena("Factory", 3, true)
	Game.shoulder = shoulder
	await _frames(100)
	_begin(seq)
	await _pick(a, 1, 1)
	var off := await _ride(a, 150, mouse)
	_end()
	_facing(seq, off)
	Game.shoulder = 0.0
	await _leave(a)

func _facing(what: String, off: float) -> void:
	var line := "%-14s facing shown before the landing vs the pilot's: %.1f deg" % [what, off]
	if _draw and _img != null and _img_ride != null and _img.get_size() == _img_ride.get_size():
		_save_pair(_img_ride, _img, "%s_ride_vs_pilot" % what)
	if off > float(LIMITS["facing_deg"]):
		_fails.append("FAIL " + line)
	else:
		_lines.append(line)

## Killed while walking: up with the canister, the picker, the next mech's short drop.
func _seq_death() -> void:
	var a := await _arena("Factory", 1, true)
	await _pick(a, 0, 0)
	await _ride(a, 30)
	_still(a)
	_begin("death")
	Input.action_press("move_forward")
	await _frames(40)
	_mark("died")
	(a.get("player_mech") as Node).call("_apply_damage", 1e9)
	Input.action_release("move_forward")
	await _frames(20)
	_mark("pod_ride")
	await _until(func(): return a.get("hud").get("_squad_picker") != null, 120)
	await _frames(30)
	await _pick(a, 2, 2)
	var off := await _ride(a, 150)
	_end()
	_facing("death", off)
	await _leave(a)

## Out of mechs: the canister ride, then a teammate; TAB; the teammate dies.
func _seq_last_death() -> void:
	var a := await _arena("Factory", 4, false)
	await _pick(a, 0, 0)
	await _frames(60)
	(a.get("_player") as Node).set("lives", 1)
	_begin("last_death")
	await _frames(20)
	_mark("died")
	(a.get("player_mech") as Node).call("_apply_damage", 1e9)
	await _frames(100)
	_mark("tab")
	a.call("_cycle_spectator")
	await _frames(60)
	_mark("mate_died")
	(a.get("_spectated_mech") as Node).call("_apply_damage", 1e9)
	await _frames(90)
	_end()
	await _leave(a)

## 20 s of a 3v3 with a pilot who walks, turns and fires: the view, every mech in sight and the work per frame.
func _seq_fight() -> void:
	var a := await _arena("Quarry", 3, true)
	await _pick(a, 0, 0)
	await _ride(a, 10)
	var me: Node = a.get("player_mech")
	me.set("invincible", true)
	_begin("fight")
	Input.action_press("move_forward")
	for i in 1200:
		_mouse(Vector2(2.0 * signf(sin(i * 0.02)), 0.0))
		if i % 90 == 0:
			Input.action_press("fire_primary")
		elif i % 90 == 45:
			Input.action_release("fire_primary")
		await get_tree().process_frame
	Input.action_release("fire_primary")
	Input.action_release("move_forward")
	_end()
	await _leave(a)

## The loading screen into the picker, the whole real way (Game.load_arena), then the frigate's zoom from five points of
## its flight: it crosses every CROSS_S, so the zoom can start anywhere on it.
func _seq_loading() -> void:
	_setup("Factory", 3)
	var stand_in := Node.new()
	get_tree().root.add_child(stand_in)
	get_tree().current_scene = stand_in
	_begin("loading")
	Game.load_arena()
	await _until(func(): return get_tree().current_scene != null and get_tree().current_scene.name == "Arena", 3000)
	_mark("arena_in")
	await _until(func(): return not is_instance_valid(Game.loading), 1500)
	_mark("pick_shown")
	await _frames(60)
	_end()
	await _leave(get_tree().current_scene)
	for k in 5:
		var t: float = FrigateView.CROSS_S * (0.1 + 0.2 * k)
		var ls: Node = load("res://scripts/LoadingScreen.gd").new()
		Game.loading = ls
		get_tree().root.add_child(ls)
		await _frames(2)
		var fv: Node = ls.get("_frigate")
		fv.set("_t", t)
		await _frames(1)
		_begin("frigate_%.1fs" % t)
		await _frames(5)
		_mark("zoom")
		ls.call("hold_until", func(): return true, "")
		await _until(func(): return not is_instance_valid(ls) or float(ls.get("_stars").modulate.a) < 0.02, 200)
		_end()
		if is_instance_valid(ls):
			ls.queue_free()
		await _frames(3)

## Every map, both sides, every spawn point (rush: the five beacons too), a 5v5 line: which way the ride looks just
## before the landing and which way the pilot then faces.
func _seq_landings() -> void:
	var rows: Array = []
	for f in DirAccess.get_files_at("res://resources/maps"):
		var map := f.trim_suffix(".remap").get_basename()
		var a := await _arena(map, 5, true, "rush")
		await _pick(a, 0, 0)
		await _frames(3)
		for c in a.get_children():
			if c is DropPod:
				c.queue_free()
		_still(a)
		for m in get_tree().get_nodes_in_group("mechs"):
			m.process_mode = Node.PROCESS_MODE_DISABLED
		var home: int = a.get("_map").spawn_points(0).size()
		for team in 2:
			for s in a.call("spawn_points", team).size():
				for lane in [0, 4]:
					var at: Vector3 = a.call("spawn_position", team, lane, 5, s)
					var base: Vector3 = a.call("spawn_points", team)[s]
					var yaw: float = a.call("_spawn_facing", base)
					if s >= home:  # as Arena._spawn_one_mech turns it
						var foe: Vector3 = a.get("_map").spawn_points(1 - team)[0]
						yaw = rad_to_deg(atan2(-(foe.x - base.x), -(foe.z - base.z)))
					(a.get("player_mech") as Node3D).rotation.y = deg_to_rad(yaw)
					var pod := DropPod.new(a.get("player_mech"), 3.0, false, false)
					a.add_child(pod)
					pod.set("_land", at)
					var seen: Vector3 = pod.call("_ride_toward")
					pod.free()
					var face := Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3.FORWARD
					rows.append([rad_to_deg(seen.angle_to(face)), "%s team %d %s %d lane %d" % [map, team, "beacon" if s >= home else "spawn", s + 1 if s < home else s - home + 1, lane + 1], s >= home])
		await _leave(a)
	rows.sort_custom(func(x, y): return x[0] > y[0])
	var over := rows.filter(func(r): return r[0] > float(LIMITS["facing_deg"]))
	for kind in [false, true]:
		var mine := rows.filter(func(r): return r[2] == kind)
		var bad := mine.filter(func(r): return r[0] > float(LIMITS["facing_deg"]))
		var line := "%-14s %s: %d of %d landings turn the view more than %.0f deg (worst %.0f, median %.0f)" % ["landings",
			"beacon spawns" if kind else "home spawns", bad.size(), mine.size(), LIMITS["facing_deg"], mine[0][0], mine[mine.size() / 2][0]]
		if bad.is_empty():
			_lines.append(line)
		else:
			_fails.append("FAIL " + line)
	_lines.append("landings, the worst of %d over the limit:" % over.size())
	var per := {}
	for r in rows:
		var key := String(r[1]).get_slice(" ", 0) + (" beacon" if r[2] else " home")
		if not per.has(key):
			per[key] = "%.0f deg (%s)" % [r[0], r[1]]
	for k in per:
		_lines.append("    %-20s %s" % [k, per[k]])

## One landing with the whole drop played, from a beacon (rush), where the ride and the mech face differently.
func _seq_beacon_drop() -> void:
	var a := await _arena("Factory", 1, true, "rush")
	await _pick(a, 0, 0)
	await _ride(a, 10)
	_still(a)
	(a.get("player_mech") as Node).call("_apply_damage", 1e9)
	await _frames(80)
	var spawn: int = a.get("_map").spawn_points(0).size()
	_begin("beacon_drop")
	_mark("spawn_picked")
	a.call("_rpc_spawn_next_mech", 1, 1, 0, spawn)
	var off := await _ride(a, 90)
	_end()
	_facing("beacon_drop", off)
	await _leave(a)

## Only with --fixed-fps above 60 (a 120 / 144 Hz screen): the share of drawn frames in which the view of a walking,
## turning pilot didn't move at all. The match moves at 60 ticks a second, so without interpolation some don't.
func _seq_refresh() -> void:
	var a := await _arena("Factory", 1, false)
	await _pick(a, 0, 0)
	await _frames(10)
	_still(a)
	var cam: Camera3D = a.get("player_mech").get("camera")
	Input.action_press("move_forward")
	await _frames(120)
	var held := 0
	var last := cam.global_transform
	for i in 300:
		_mouse(Vector2(1, 0))
		await get_tree().process_frame
		if cam.global_transform.is_equal_approx(last):
			held += 1
		last = cam.global_transform
	Input.action_release("move_forward")
	var line := "refresh        walking and turning at %d frames a second: the view stood still in %d%% of the frames" % [roundi(1.0 / get_process_delta_time()), held / 3]
	if held > 30:
		_fails.append("FAIL " + line)
	else:
		_lines.append(line)
	await _leave(a)

## The title reel's recorded cameras (30 a second, played back interpolated): inside a shot nothing jumps.
func _seq_reel_data() -> void:
	for file in AttractReel._files():
		var fa := FileAccess.open_compressed("res://attract/%s" % file, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		var r: Dictionary = fa.get_var()
		var k := 0
		for sh in r["shots"]:
			_begin("reel_%s_%d" % [r["stage"]["map"], k])
			_on = false
			_ch["view"] = []
			for i in (sh["f"] as Array).size():
				var x: Transform3D = sh["f"][i][0]
				_ch["view"].append({"f": i, "cam": "recorded", "pos": x.origin, "q": x.basis.orthonormalized().get_rotation_quaternion(), "fov": 60.0, "ortho": false})
				_cover.append(0.0)
				_cover_name.append("")
				_dts.append(2.0)  # 30 fps: two of our frames
				_f += 1
			_end()
			k += 1

## The reel live, two stages: every camera cut must happen under the frozen frame, and the stage change too.
func _seq_reel() -> void:
	Game.settings["cinematics"] = true
	var t: Node = load("res://scenes/ui/TitleScreen.tscn").instantiate()
	get_tree().root.add_child(t)
	await get_tree().process_frame
	get_tree().current_scene = t
	var reel = t.get_node_or_null("AttractReel")
	if reel == null:
		_fails.append("FAIL reel: the title has no reel")
		return
	reel._load()
	reel._reels = [reel._reels[2], reel._reels[3]]
	_wall = true
	_begin("reel")
	reel.play()
	var shots := 0
	while reel.playing:
		if reel.shots_played.size() != shots:
			shots = reel.shots_played.size()
			_mark("shot%d" % shots)
		await get_tree().process_frame
	_mark("over")
	await _frames(30)
	_end()
	_wall = false
	await _leave(t)

# ----------------------------------------------------------------

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100000  # last: the HUD (1000) and every mech have moved
	if AudioServer.get_driver_name() != "Dummy":
		printerr("[motion] run with --audio-driver Dummy (it would play the match out loud)")
		get_tree().quit(2)
		return
	if DisplayServer.get_name() == "headless":
		printerr("[motion] run it under xvfb: headless skips the loading screen's outro and the reel's freeze")
		get_tree().quit(2)
		return
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--only":
				i += 1
				_only = args[i].split(",")
			"--draw":
				_draw = true
			"--list":
				print("[motion] selftest (always), %s, beacon_drop" % ", ".join(SEQUENCES))
				get_tree().quit(0)
				return
			_:
				_out = args[i]
		i += 1
	if _out == "":
		printerr("[motion] usage: -- <out dir> [--only a,b] [--draw] [--list]")
		get_tree().quit(2)
		return
	await get_tree().process_frame
	var hz := roundi(1.0 / get_process_delta_time())
	if hz != 60 and not _only == PackedStringArray(["refresh"]):
		printerr("[motion] run with --fixed-fps 60 (every sample is one sixtieth of a second); --only refresh takes 120 or 144")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	Game.has_profile = true
	Game.settings["cinematics"] = true
	Game.settings["camera_shake"] = false
	_head = Head.new()
	_head.set("owner_check", self)
	_head.process_mode = Node.PROCESS_MODE_ALWAYS
	_head.process_priority = -100000
	add_child(_head)
	get_tree().node_added.connect(_on_node_added)
	RenderingServer.frame_pre_draw.connect(_sample_frame)
	RenderingServer.frame_post_draw.connect(_after_draw)
	get_viewport().disable_3d = not _draw
	get_tree().current_scene = null  # change_scene must not free this driver
	if hz != 60:
		await _seq_refresh()
	elif not await _seq_selftest():
		_fails.append("FAIL selftest: the checker is blind (see below)")
	for s in SEQUENCES + ["beacon_drop"]:
		if not _only.is_empty() and not _only.has(s):
			continue
		match s:
			"drop_mouse":
				await _seq_start("drop_mouse", Vector2(12, 0))
			"drop_first":
				await _seq_start("drop_first", Vector2.ZERO, 2.0)
			_:
				await call("_seq_" + s)
	for k in _told:
		if _told[k][2] != "":
			_fails[_told[k][0]] += "  (also: %s)" % _told[k][2]
	var text := "\n".join(_fails + ["", "-- cuts decided on (INTENDED), %d --" % _known.size()] + _known + ["", "-- all --"] + _lines) + "\n"
	var f := FileAccess.open(_out.path_join("report.txt"), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	print("[motion] %s\n%s" % ["PASS" if _fails.is_empty() else "%d FAIL" % _fails.size(), text])
	get_tree().quit(0 if _fails.is_empty() else 1)
