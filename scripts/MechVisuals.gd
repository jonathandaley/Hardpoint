class_name MechVisuals

# Apply per-mech body geometry. Call after instantiate() but before add_child()
# so accessories are present when Mech._ready() builds _body_meshes.
static func apply(mech: Node3D, display_name: String) -> void:
	# T178/T181: every mech is a design-kit box model (tools/kit_port.py -> MechKit.gd)
	if MechKit.DATA.has(display_name):
		_kit(mech, MechKit.DATA[display_name], display_name.to_lower())


# ---- mesh setters ----

static func _bm(mi: MeshInstance3D, sz: Vector3) -> void:
	if mi == null:
		return
	var m := BoxMesh.new()
	m.size = sz
	mi.mesh = m

# ---- material helpers ----

# T179 (G25): lit, so box faces shade differently and forms read (unshaded mechs were
# flat silhouettes; the kit renders are Lambert-lit). Matte: no specular sheen.
static func _mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m

# T182: the kit's pixel tile (armor/detail, see tools/kit_tiles.gd) at the kit's constant
# texel size, TEX_REF 1.16 m per tile. Triplanar in the box's own space is a planar
# projection per face, so the BoxMeshes need no UVs.
const TEX_M := 1.16
const FineTexels := preload("res://scripts/FineTexels.gd")
static func _mat_tex(path: String) -> StandardMaterial3D:
	var m := _mat(Color.WHITE)
	m.albedo_texture = FineTexels.tile(path)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / TEX_M
	return m

# T178: unshaded draws albedo only, so a black albedo left every glow part black;
# the glow color is the albedo (emission still feeds glow/bloom where enabled).
static func _mat_e(emit: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = emit
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	return m

static func _paint(mi: MeshInstance3D, mat: StandardMaterial3D) -> void:
	if mi:
		mi.set_surface_override_material(0, mat)

# T255 / T310 (user: "slight variations in the glowing/emissive parts ... No adding anything
# new"; then on attempt 2's four flat shades: "each block of glow is the same color; I meant to
# texture it like the non-emissive parts of the mech (speckle?)"): the glow parts wear the
# mech's own armor speckle -- its tile's brightness squeezed into 0.7-1.0 and tinted the glow
# color -- with the armor's mapping and pixel size. Same boxes; nothing added.
const GLOW_FLOOR := 0.7
static var _speckles := {}

static func _glow_speckle(tex_path: String, emit: Color, energy: float) -> StandardMaterial3D:
	var key := "%s|%s|%d" % [tex_path, emit.to_html(), FineTexels.k()]
	if not _speckles.has(key):
		var img: Image = FineTexels.tile(tex_path).get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGB8)
		var lo := 1.0
		var hi := 0.0
		for y in img.get_height():
			for x in img.get_width():
				var l := img.get_pixel(x, y).get_luminance()
				lo = minf(lo, l)
				hi = maxf(hi, l)
		for y in img.get_height():
			for x in img.get_width():
				var t := (img.get_pixel(x, y).get_luminance() - lo) / maxf(hi - lo, 0.001)
				var k := GLOW_FLOOR + (1.0 - GLOW_FLOOR) * t
				img.set_pixel(x, y, Color(emit.r * k, emit.g * k, emit.b * k))
		var m := _mat_e(Color.WHITE, energy)
		var tex := ImageTexture.create_from_image(img)
		m.albedo_texture = tex
		m.emission = emit
		m.emission_texture = tex
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE / TEX_M
		_speckles[key] = m
	return _speckles[key]

## A display mech (hangar lineup, T323 in-match picker) carries `paths` (weapon scene per slot,
## "" = the slot's default), weapons frozen.
static func arm_display(m: Node, md: Resource, paths: Array) -> void:
	var slots: Array = []
	for i in md.weapon_slots.size():
		var sl: Resource = md.weapon_slots[i]
		if i < paths.size() and str(paths[i]) != "" and ResourceLoader.exists(str(paths[i])):
			sl = sl.duplicate()
			sl.weapon_scene = load(str(paths[i]))
		slots.append(sl)
	m.weapon_scale = md.weapon_scale
	m.configure_weapons(slots)
	for c in m.get("torso").get_children():
		if c.name.begins_with("Hardpoint"):
			c.process_mode = Node.PROCESS_MODE_DISABLED

# ---- T529: 3D previews at the window's real pixels ----
# (user 2026-11-20: "increased resolution in mech preview and hangar ... chunky is good and blurry is to be
# avoided"): the UI is laid out on a 640x360 canvas stretched to the window (canvas_items), so a SubViewport
# sized in UI units was rendered small and smoothed up (the hangar preview: 214x236 shown at 2x on a 1280x720
# window, 3x at 1080p). These render at the window's pixels and show 1:1, nearest-filtered.

## Window pixels per UI unit (1280x720 window over the 640x360 base = 2).
static func ui_px_scale(n: Node) -> float:
	var root := n.get_tree().root
	return maxf(1.0, float(root.size.y) / root.get_visible_rect().size.y)

## `vp` renders at the window's pixels for a `ui_size` (UI units) box, shown 1:1 by `box` (a SubViewportContainer
## placed by offsets, stretch off) -- call again when the window size changes.
static func fit_pixels(box: Control, vp: SubViewport, ui_size: Vector2) -> void:
	vp.size = Vector2i((ui_size * ui_px_scale(box)).round())
	box.size = Vector2(vp.size)
	box.scale = ui_size / Vector2(vp.size)
	box.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

# ---- accessory factories (added as Torso or Legs children) ----

static func _add_box(parent: Node3D, pos: Vector3, sz: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = sz
	mi.mesh = m
	mi.position = pos
	parent.add_child(mi)
	return mi

# ==== T178: design-kit mechs ====

const MechKit := preload("res://scripts/MechKit.gd")  # generated data (tools/kit_port.py)

const _KIT_MOUNT  := Color(0.169, 0.169, 0.204)  # kit NEUTRAL_MOUNT 0x2b2b34
const _KIT_SOCKET := Color(0.078, 0.078, 0.102)  # kit NEUTRAL_SOCKET 0x14141a
const _REST_HIP   := 0.524  # BipedLegs.REST_HIP: the shin end sits at this pitch; the foot undoes it
# T583 / T587 (HUMAN_FOUND 2026-11-28: Kanchenjunga's gun base and "hip to thigh joint also fights visually"):
# kit boxes in different meshes (materials, torso vs legs, a leg segment vs the next) that share a face plane
# z-fight. Each box grows by its material's rank x GROW_M a side, torso boxes LAYER_M more than the legs', and
# the animated leg segments inset LAYER_M more each down the leg -- no two meshes meet in one plane
# (probe mech_zfight). Millimeters: the silhouette doesn't change.
const GROW_M := 0.0035  # not a multiple of the kit's 5 mm grid: a grown face must not land on a neighbour's
const LAYER_M := 0.0015
const _RANK := {"A": 0, "D": 1, "MO": 1, "SO": 2, "E": 2}

static func _grow(sz: Vector3, key: String, layer: float) -> Vector3:
	return sz + Vector3.ONE * 2.0 * (GROW_M * float(_RANK.get(key, 0)) + LAYER_M * layer)

# T427: the boxes are merged per material per moving part at the end (_merge_parts).
# Torso boxes as authored. Legs keep the game's animated rig (BipedLegs gait needs its
# 0.55 m segments): kit span thickness/depth, hip blocks at the kit's hip spacing, the
# pelvis, a level toe pad at each shin end, and leg lights on the nearest joint.
static func _kit(mech: Node3D, k: Dictionary, tex: String) -> void:
	var detail := _mat_tex("res://assets/hardpoint/textures/%s-detail.png" % tex)
	var mats := {
		"A": _mat_tex("res://assets/hardpoint/textures/%s-armor.png" % tex), "D": detail,
		"MO": _mat(_KIT_MOUNT), "SO": _mat(_KIT_SOCKET),
		"E": _mat_e(k["emis"], k["energy"]) if k["energy"] > 0.0 else detail,
	}
	if k["energy"] > 0.0:  # T310: glow parts speckled like the armor
		mats["E"] = _glow_speckle("res://assets/hardpoint/textures/%s-armor.png" % tex, k["emis"], k["energy"])
	var pick := func(key: String) -> StandardMaterial3D:
		return mats[key]
	var t := mech.get_node_or_null("Torso") as Node3D
	if t:
		# T218: the physical shield's placeholder too -- the kit model carries its own shield;
		# the blue box showed inside it while the shield was up (Everest, until it broke)
		for n in ["Waist", "Body", "Head", "ShoulderLeft", "ShoulderRight", "PhysicalShield/ShieldMesh"]:
			var old := t.get_node_or_null(n) as MeshInstance3D
			if old:
				old.mesh = null
		for b in k["torso"]:
			var mi := _add_box(t, Vector3(b[3], b[4], b[5]), _grow(Vector3(b[0], b[1], b[2]), b[9], 1.0))
			mi.rotation = Vector3(b[6], b[7], b[8])
			_paint(mi, pick.call(b[9]))
	var l := mech.get_node_or_null("Legs") as Node3D
	if l == null:
		return
	var pv: Array = k["pelvis"]
	var hips := l.get_node_or_null("Hips") as MeshInstance3D
	if hips:
		_bm(hips, _grow(Vector3(pv[0], pv[1], pv[2]), pv[6], 0.0))
		hips.position = Vector3(pv[3], pv[4], pv[5])
		_paint(hips, pick.call(pv[6]))
	for e in k["pelvis_extra"]:
		_paint(_add_box(l, Vector3(e[3], e[4], e[5]), _grow(Vector3(e[0], e[1], e[2]), e[6], 0.0)), pick.call(e[6]))
	var hb: Array = k["hip"]
	var segs: Array = k["segs"]
	var tp: Array = k["toe"]
	var pad := Vector3(0.0, tp[1] * 0.5 - 0.04, -0.04)  # pad sits on the ground, shin end inside it
	for side in [["Left", -1.0], ["Right", 1.0]]:
		var hip := l.get_node_or_null(side[0] + "Hip") as Node3D
		if hip == null:
			continue
		hip.position.x = side[1] * k["hip_x"]
		_paint(_add_box(l, hip.position, _grow(Vector3(hb[0], hb[1], hb[2]), hb[3], 0.0)), pick.call(hb[3]))
		var k1 := hip.get_node(side[0] + "Knee1") as Node3D
		var k2 := k1.get_node(side[0] + "Knee2") as Node3D
		var seg_nodes: Array = [hip.get_node("Upper" + side[0]), k1.get_node("Mid" + side[0]), k2.get_node("Lower" + side[0])]
		for i in 3:
			var inset := 2.0 * LAYER_M * float(i + 1)  # T587: each segment inside the one above / the hip block
			_bm(seg_nodes[i], Vector3(segs[i][0] - inset, 0.55, segs[i][1] - inset))
			_paint(seg_nodes[i], pick.call(segs[i][2]))
		var foot := Node3D.new()
		foot.name = "Foot"
		foot.position = Vector3(0.0, -0.55, 0.0)
		foot.rotation.x = -_REST_HIP
		k2.add_child(foot)
		_paint(_add_box(foot, pad, _grow(Vector3(tp[0], tp[1], tp[2]), tp[3], 0.0)), pick.call(tp[3]))
		for e in k["leg_extra"]:
			var at: Node3D = {"knee1": k1, "knee2": k2, "foot": foot}[e[0]]
			var off := Vector3(e[4], e[5], e[6]) + (pad if e[0] == "foot" else Vector3.ZERO)
			_paint(_add_box(at, off, _grow(Vector3(e[1], e[2], e[3]), e[7], 0.0)), pick.call(e[7]))
	_merge_parts(mech, tex)

# T427 (draw calls: ~40 boxes a mech = ~40 draw calls, ~550 a 5v5 frame): the unnamed kit boxes
# (_add_box) that share a parent and a material become ONE mesh, so a moving part draws once per
# material. Named boxes (Hips, the leg segments) stay: code finds them by name. The kit's tiles
# are triplanar in each box's own space; merged boxes would share one space and the tiles would
# slide, so the projection is baked into UVs first: per face, exactly the coordinates Godot's
# triplanar picks (box faces are axis-aligned, so one plane wins outright), and the merged mesh
# draws with a copy of the material that reads those UVs. Same texels, same mip level.
#
# T825 (user 2026-12-30: "Starfield is a little laggy"): merging took 18-37 ms for EVERY mech -- ~1 s of the loading
# screen's freeze, and a dropped frame or two at each respawn. A design's boxes never change, so its merged meshes are
# made once and shared (materials stay each mech's own).
static var _merged := {}  # "denali|3" (design, group) -> ArrayMesh

static func _merge_parts(mech: Node3D, design: String) -> void:
	var groups := {}  # [parent, material] -> [MeshInstance3D]
	var torso := mech.get_node_or_null("Torso") as Node3D
	var shield := torso.get_node_or_null("PhysicalShield") as Node3D if torso != null else null
	for n in mech.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not (mi.mesh is BoxMesh) or not String(mi.name).begins_with("@") or mi.get_child_count() > 0:
			continue
		# Everest's kit shield: Mech._adopt_shield_meshes moves these under the shield (T242) -- merged on their
		# own (T583: its two crossed glow bars were two meshes drawing one face), placed at their center
		var in_shield := mi.get_parent() == torso and Mech.in_shield_volume(shield, mi.position)
		var key := [mi.get_parent(), mi.get_surface_override_material(0), in_shield]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(mi)
	var baked := {}  # triplanar material -> its UV copy
	var gi := -1
	for key in groups:
		gi += 1
		var parts: Array = groups[key]
		if parts.size() < 2:
			continue
		var mat := key[1] as StandardMaterial3D
		var tri := mat != null and mat.uv1_triplanar
		var at := Vector3.ZERO  # shield parts: the merged mesh sits at their center (adoption tests its position)
		if key[2]:
			for mi in parts:
				at += (mi as Node3D).position / float(parts.size())
		var ck := "%s|%d" % [design, gi]
		if not _merged.has(ck):
			var boxes: Array = []
			for mi: MeshInstance3D in parts:
				var arr := box_arrays((mi.mesh as BoxMesh).size)
				if tri:
					var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
					var uv := PackedVector2Array()
					for i in v.size():
						uv.append(_triplanar_uv(v[i], n[i], mat.uv1_scale, mat.uv1_offset))
					arr[Mesh.ARRAY_TEX_UV] = uv
				boxes.append([arr, Transform3D(mi.transform.basis, mi.transform.origin - at)])
			_merged[ck] = merge_boxes(boxes)
		var out := MeshInstance3D.new()
		out.mesh = _merged[ck]
		out.position = at
		if tri:
			if not baked.has(mat):
				var m2 := mat.duplicate() as StandardMaterial3D
				m2.uv1_triplanar = false
				m2.uv1_scale = Vector3.ONE
				m2.uv1_offset = Vector3.ZERO
				baked[mat] = m2
			out.set_surface_override_material(0, baked[mat])
		else:
			out.set_surface_override_material(0, mat)
		(key[0] as Node).add_child(out)
		for mi in parts:
			(mi as Node).free()

## T825: a BoxMesh's arrays without making it -- the engine takes ~0.9 ms for each new one (measured: BoxMesh's first
## get_mesh_arrays), and a mech is ~40 boxes, a map up to 2700. The unit cube's, stretched; UVs don't depend on size.
static var _cube: Array = BoxMesh.new().get_mesh_arrays()
static func box_arrays(size: Vector3) -> Array:
	var a := _cube.duplicate()
	a[Mesh.ARRAY_VERTEX] = Transform3D(Basis.from_scale(size), Vector3.ZERO) * (_cube[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	return a

## One mesh of many (mechs, guns, maps): `boxes` = [mesh arrays, transform (scaled evenly at most)]; no tangents.
static func merge_boxes(boxes: Array) -> ArrayMesh:
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for b in boxes:
		var arr: Array = b[0]
		var xf: Transform3D = b[1]
		for i: int in arr[Mesh.ARRAY_INDEX]:
			idx.append(vs.size() + i)
		vs.append_array(xf * (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array))
		ns.append_array(Transform3D(xf.basis, Vector3.ZERO) * (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array))
		uvs.append_array(arr[Mesh.ARRAY_TEX_UV])
	out[Mesh.ARRAY_VERTEX] = vs
	out[Mesh.ARRAY_NORMAL] = ns
	out[Mesh.ARRAY_TEX_UV] = uvs
	out[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return am

## Godot's triplanar lookup (BaseMaterial3D, object space): pos = (VERTEX * scale + offset) with
## y flipped; z faces read pos.xy, y faces pos.xz, x faces pos.zy * (-1, 1).
static func _triplanar_uv(v: Vector3, n: Vector3, scale: Vector3, offset: Vector3) -> Vector2:
	var p := (v * scale + offset) * Vector3(1.0, -1.0, 1.0)
	var a := n.abs()
	if a.z >= a.x and a.z >= a.y:
		return Vector2(p.x, p.y)
	if a.y >= a.x:
		return Vector2(p.x, p.z)
	return Vector2(-p.z, p.y)
