class_name MapScene
extends Node3D
# T210: a map is its own scene: geometry, the 5 beacons (V18), spawn points, minimap
# shape. Arena instantiates MapDef.scene_path as its "Map" child, calls build() after the
# mechs spawn (match-start order as before), and asks the map for the rest. The map's
# static colliders bake into the navmesh through Arena's nav_source group (V55).

var center := Vector2.ZERO   # world XZ: spawns face it, minimap center
var minimap_half := 100.0    # meters from center to the minimap edge
var spawn_spacing := 8.0     # T358: meters between mechs in a team's spawn line
var nav_agent_radius := 0.75 # T488: the navmesh's wall margin (Arena bake); a map of tight corners can ask for more

func build() -> void:
	pass

## T782: anything a map changes outside itself -- the arena's WorldEnvironment (own_environment / own_sky) and Sun.
## Arena calls it once the map is its child; build() must not reach outside the map (a real match builds it off the
## tree on a worker thread behind the loading screen, Game.load_arena).
func dress() -> void:
	pass

## T690: ground that kills (Caldera's lava): bots don't jump / dash / leap onto it.
func hazard_at(_x: float, _z: float) -> bool:
	return false

func _enter_tree() -> void:
	add_to_group("map_scene")

## World positions of `team`'s spawn points (y = ground_y there).
func spawn_points(_team: int) -> Array:
	return []

## T358: a spot in a team's spawn line, kept somewhere a mech fits (maps with tight spawn rooms
## override it; pure geometry, so every peer places the mech alike).
func clamp_spawn(p: Vector3) -> Vector3:
	return p

## T709 (handoff s6): what a spot's floor is made of, for footsteps, wall debris and impacts.
## A collider tagged set_meta("floor", name) says so itself; make_terrain tags its ground with
## terrain_floor; any other static collider is solid_floor. Maps set both in _init.
## ponytail: one default per map for untagged props; tag a body where that reads wrong.
const FLOORS := ["concrete", "dirt", "metal", "sand", "snow", "ice", "rock", "mud", "water"]
var terrain_floor := "dirt"
var solid_floor := "concrete"

## Raycast down from `pos` (up to `depth` m); "" over nothing. Physics thread only.
func floor_at(pos: Vector3, depth := 6.0, exclude: Array[RID] = []) -> String:
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.5, pos + Vector3.DOWN * depth)
	q.exclude = exclude
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return ""
	var body := hit["collider"] as Node
	if body.has_meta("floor"):
		return _floor_here(hit["position"], String(body.get_meta("floor")))
	return _floor_here(hit["position"], solid_floor if body is StaticBody3D else "")

## Maps override for floors no collider tells apart (Swamp's water over the mud, Glacier's lake).
func _floor_here(_p: Vector3, f: String) -> String:
	return f

## Floor height before the floor colliders exist (the match-start spawn runs first).
func ground_y(_x: float, _z: float) -> float:
	return 0.0

## T439: the lowest floor under a footprint of radius r around (x, z). Props set on this don't
## hang an edge off a slope (setting them at the center's height did; probe floating_parts).
func ground_min(x: float, z: float, r: float) -> float:
	var g := ground_y(x, z)
	for k in 8:
		var d := Vector2.from_angle(k * PI * 0.25) * r
		g = minf(g, ground_y(x + d.x, z + d.y))
	return g

## Lowest corner (y) of a box of this size turned by this euler rotation, relative to its center.
static func box_low(size: Vector3, rot: Vector3) -> float:
	var b := Basis.from_euler(rot)
	var low := INF
	for k in 8:
		var c := Vector3(size.x * (0.5 if k & 1 else -0.5), size.y * (0.5 if k & 2 else -0.5), size.z * (0.5 if k & 4 else -0.5))
		low = minf(low, (b * c).y)
	return low

## Map boundary for the minimap, world XZ.
func minimap_outline() -> PackedVector2Array:
	return PackedVector2Array()

## T223: a terrain mesh + trimesh collision over [-half, half]^2 (around `center`) from
## this map's ground_y, every `cell` m; `color_at(x, z, y) -> Color` paints the vertices.
## Godot's front faces wind clockwise seen from above (T211: the other way round and every
## mech fell through).
func make_terrain(half: float, cell: float, color_at: Callable, detail_seed := 0, soft := false, shades: Array = FLOOR_SHADES) -> void:
	var n := int(half * 2.0 / cell) + 1
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for j in n:
		for i in n:
			var x := center.x - half + i * cell
			var z := center.y - half + j * cell
			var y := ground_y(x, z)
			verts.append(Vector3(x, y, z))
			cols.append(color_at.call(x, z, y))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			for k in [a, a + 1, a + n, a + 1, a + n + 1, a + n]:
				st.set_color(cols[k])
				st.add_vertex(verts[k])
	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.95
	mat.detail_enabled = true
	mat.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	mat.uv1_triplanar = true
	if soft:  # Redwood's floor (user 2026-11-05: "Redwood's floor is great"): the soft noise
		var grain := NoiseTexture2D.new()
		var fn := FastNoiseLite.new()
		fn.frequency = 0.08
		fn.seed = detail_seed
		grain.noise = fn
		grain.seamless = true
		mat.detail_albedo = grain
		mat.uv1_scale = Vector3(0.15, 0.15, 0.15)
	else:
		pixelate(mat, detail_seed, FLOOR_TEXEL_M, shades)  # T459: snow wants a lighter grain
	mi.material_override = mat
	add_child(mi)
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	col.shape = mesh.create_trimesh_shape()
	body.add_child(col)
	body.set_meta("floor", terrain_floor)
	add_child(body)

## T241 (HUMAN_FOUND_ISSUES 2026-11-04: floors look textured, "the trees and obstacles are
## plain ... add some surface detail, just to break up the silhouette a bit"): after build(),
## every plain opaque material on the map (no texture, no detail yet, not emissive, not
## transparent) gets a soft triplanar noise detail layer -- gray 0.72..1.0 multiplied in, so
## surfaces vary without going darker overall. Shared materials are touched once.
func add_surface_detail() -> void:
	var grain := pixel_grain(241)
	var done := {}
	for mi in find_children("*", "MeshInstance3D", true, false):
		for mm in surface_materials(mi as MeshInstance3D):
			var m := mm as StandardMaterial3D
			if m == null or done.has(m) or not plain_material(m):
				continue
			done[m] = true
			_dress(m, grain)

func _dress(m: StandardMaterial3D, grain: Texture2D) -> void:
	m.detail_enabled = true
	m.detail_albedo = grain
	m.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / (GRAIN_N * OBSTACLE_TEXEL_M)

## T440 (user 2026-11-17: "I prefer chunky-pixel over blurry -- the mechs are currently great,
## sharpening many of the other textures would be fabulous"; T305 2026-11-05: "make the
## pixels/texels bigger... like the bot texture, sharp bigger pixels"): map detail is a small
## tileable grain of 4 flat shades, drawn with nearest filtering, so each texel is a visible
## square like the mechs' (their armor: ~10 cm blocks; Redwood bark 15 cm, user T355). Was a
## 128 px smooth noise at ~1.6 cm a texel, filtered: a blur.
const GRAIN_N := 32
const FineTexels := preload("res://scripts/FineTexels.gd")
const OBSTACLE_TEXEL_M := 0.12
const FLOOR_TEXEL_M := 0.25
const GRAIN_SHADES := [0.74, 0.83, 0.92, 1.0]  # obstacles: the old grain's 0.72-1 ramp
const FLOOR_SHADES := [0.38, 0.48, 0.58, 0.68]  # floors / stone: the old full-range noise averaged ~0.5

## GRAIN_N^2 texels: a coarse random lattice (every 4 texels), wrapped and blended so blotches
## run across texels and the tile repeats seamlessly, + a little per-texel jitter, snapped to
## GRAIN_SHADES. Mipmapped (nearest within a level) so distant surfaces don't sparkle.
static func pixel_grain(seed: int, shades: Array = GRAIN_SHADES) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var cells := GRAIN_N / 4
	var lattice: Array[float] = []
	for k in cells * cells:
		lattice.append(rng.randf())
	var img := Image.create(GRAIN_N, GRAIN_N, false, Image.FORMAT_RGB8)
	for y in GRAIN_N:
		for x in GRAIN_N:
			var fx := x / 4.0
			var fy := y / 4.0
			var x0 := int(fx) % cells
			var y0 := int(fy) % cells
			var tx := fx - floorf(fx)
			var ty := fy - floorf(fy)
			var top := lerpf(lattice[y0 * cells + x0], lattice[y0 * cells + (x0 + 1) % cells], tx)
			var bot := lerpf(lattice[((y0 + 1) % cells) * cells + x0], lattice[((y0 + 1) % cells) * cells + (x0 + 1) % cells], tx)
			var v := clampf(lerpf(top, bot, ty) + rng.randf_range(-0.18, 0.18), 0.0, 0.999)
			var k: float = shades[int(v * shades.size())]
			img.set_pixel(x, y, Color(k, k, k))
	img = FineTexels.refine(img, seed)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## A floor / stone material gets the grain as its detail at texel_m meters a texel, nearest.
static func pixelate(m: StandardMaterial3D, seed: int, texel_m: float, shades: Array = FLOOR_SHADES) -> void:
	m.detail_enabled = true
	m.detail_albedo = pixel_grain(seed, shades)
	m.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / (GRAIN_N * texel_m)

## T424 (browser / potato target): every separate mesh is a draw call (~0.02 ms each in a
## browser; Badlands had 611 rocks). After build(), each plain static mesh is folded into one
## mesh per material. Collision stays per obstacle -- only the drawing merges. Left alone: anything
## scripted or under a scripted / moving node (beacons, water, fog), transparent or shader
## materials, flat planes, meshes with children, squashed meshes, textures in object space.
## Not run headless (Arena): probe map_merge calls it directly.
const _MERGE_TYPES := ["BoxMesh", "CylinderMesh", "PrismMesh", "SphereMesh", "CapsuleMesh"]  # not ArrayMesh: terrain + MathTemple's baked walls are one draw already
var merged_count := 0

func merge_static_meshes() -> void:
	merged_count += merge_under(self)

## T784: the same fold under any root (LaunchBay's bay); how many meshes it folded. Static parts only: what's merged
## no longer moves with its old parent.
static func merge_under(root: Node3D) -> int:
	var groups := {}  # [material, cast_shadow, layers] -> its meshes' [arrays, transform]
	var count := 0
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var n := node as MeshInstance3D
		if not _mergeable_in(root, n):
			continue
		var mats := surface_materials(n)
		var key := [mats[0], n.cast_shadow, n.layers]  # (_MERGE_TYPES: primitives, one surface)
		if not groups.has(key):
			groups[key] = []
		var box := n.mesh as BoxMesh
		var plain := box != null and box.subdivide_width + box.subdivide_height + box.subdivide_depth == 0
		groups[key].append([MechVisuals.box_arrays(box.size) if plain else (n.mesh as PrimitiveMesh).get_mesh_arrays(), xform_in(root, n)])
		count += 1
		n.free()
	for key in groups:
		var out := MeshInstance3D.new()
		out.name = "Merged"
		out.mesh = MechVisuals.merge_boxes(groups[key])
		out.material_override = key[0]
		out.cast_shadow = key[1]
		out.layers = key[2]
		root.add_child(out)
	return count

## T782: a node's transform in the map's own space, in the tree or not -- a real match builds its map off the tree on a
## worker thread behind the loading screen (Game.load_arena), where global transforms don't exist.
func map_xform(n: Node3D) -> Transform3D:
	return xform_in(self, n)

static func xform_in(root: Node, n: Node3D) -> Transform3D:
	var xf := n.transform
	var p := n.get_parent()
	while p != null and p != root:
		xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf

static func _mergeable_in(root: Node, n: MeshInstance3D) -> bool:
	if n.mesh == null or not n.mesh.get_class() in _MERGE_TYPES or n.get_script() != null or not n.visible \
			or n.get_child_count() > 0 or n.material_overlay != null or n.visibility_range_end > 0.0 \
			or n.skeleton != NodePath("..") and n.skeleton != NodePath(""):
		return false
	var sc := xform_in(root, n).basis.get_scale()
	if absf(sc.x - sc.y) > 0.001 or absf(sc.x - sc.z) > 0.001:
		return false  # merged normals would be wrong under a squash
	for m in surface_materials(n):
		var sm := m as StandardMaterial3D
		if sm == null or sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
				or sm.albedo_texture != null and sm.uv1_triplanar and not sm.uv1_world_triplanar:
			return false  # a texture laid out in the mesh's own space would slide (City's windows)
	var p := n.get_parent()
	while p != root:  # only plain holders and static bodies up to the map
		if p == null or p.get_script() != null or not (p.get_class() in ["Node3D", "StaticBody3D"]) or not (p as Node3D).visible:
			return false
		p = p.get_parent()
	return true

## What each surface of a mesh draws with: override, else surface override, else the mesh's.
static func surface_materials(n: MeshInstance3D) -> Array:
	if n.material_override != null:
		return [n.material_override]
	var out: Array = []
	if n.mesh != null:
		for i in n.mesh.get_surface_count():
			out.append(n.get_surface_override_material(i) if n.get_surface_override_material(i) != null else n.mesh.surface_get_material(i))
	return out

## A flat color with nothing on it yet, made in code (a material loaded from a file may be
## shared with mechs or the UI; those are left alone).
static func plain_material(m: StandardMaterial3D) -> bool:
	return m.resource_path == "" and m.albedo_texture == null and not m.detail_enabled and not m.emission_enabled \
		and m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not m.vertex_color_use_as_albedo

## T223: invisible boundary walls around a square of side 2*half (+ center).
## T374 (HUMAN_FOUND 2026-11-09: a bot walked off the back of Redwood Forest): the walls reach
## BOUNDARY_DEPTH m below y 0 -- a rolling floor dips under 0 at the edge, which left a gap.
const BOUNDARY_DEPTH := 30.0

## T405 (HUMAN_FOUND: "Make the edges of the maps disappear into fog, so the hard world border isn't
## as jarring. The physical edges are good where they are now, just visual needs an upgrade."): the
## Compatibility renderer has no volumetric fog, so a square map's edge (make_boundary, or a map that
## sets edge_half) gets FOG_LAYERS see-through curtains in the map's fog color, thickening toward the
## wall (the last one opaque: the void beyond is gone) and fading out with height. Arena calls it after
## build(), once the map has set its environment's fog.
## T676 (HUMAN_FOUND 2026-12-09: "Giza has some of the fog curtains on the map, instead of off the edge, so it's
## weird near the back edge"): they stood 0-18 m INSIDE the walls (a pilot walked through them); now all stand
## past the wall, thickening outward, the opaque one last.
var edge_half := 0.0
const FOG_LAYERS := [[1.0, 0.12], [6.0, 0.22], [12.0, 0.35], [19.0, 1.0]]  # [meters outside the wall, opacity]
const FOG_FADE := Vector2(6.0, 45.0)  # full up to 6 m, gone by 45 m
const _FOG_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color;
uniform vec2 fade = vec2(6.0, 45.0);
uniform float soft = 14.0;  // meters over which a curtain fades in behind the ground it cuts (no bands)
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying float wy;
void vertex() { wy = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }
void fragment() {
	ALBEDO = tint.rgb;
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d * 2.0 - 1.0, 1.0);
	float behind = (-v.z / v.w) - (-VERTEX.z);  // scene depth past this curtain
	ALPHA = COLOR.a * (1.0 - smoothstep(fade.x, fade.y, wy)) * clamp(behind / soft, 0.0, 1.0);  // T698: each curtain's opacity
}
"""

func add_fog_edges() -> void:
	if edge_half <= 0.0:
		return
	var we := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	var env: Environment = we.environment if we != null else null
	var col := Color(0.45, 0.52, 0.70)  # the arena sky's horizon
	if env != null and env.fog_enabled:
		col = env.fog_light_color
	elif env != null and env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
		col = (env.sky.sky_material as ProceduralSkyMaterial).sky_horizon_color
	# T698: one mesh, one draw (was 16 quads, 4 materials): each curtain's opacity rides its vertex color; the
	# outermost are written first, so inside one draw the nearer ones blend over them as before
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := FOG_FADE.y + 20.0
	var layers := FOG_LAYERS.duplicate()
	layers.reverse()
	for layer in layers:
		var d: float = layer[0]
		var r := edge_half + d
		st.set_color(Color(col.r, col.g, col.b, layer[1]))
		for side in 4:
			var a := side * PI * 0.5
			var out := Vector3(sin(a), 0.0, cos(a))
			var along := Vector3(cos(a), 0.0, -sin(a)) * r
			var c := Vector3(center.x, 0.0, center.y) + out * r
			var lo := Vector3.UP * -20.0
			var hi := Vector3.UP * (h - 20.0)
			for v in [c - along + lo, c + along + lo, c + along + hi, c - along + lo, c + along + hi, c - along + hi]:
				st.add_vertex(v)
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = _FOG_SHADER
	mat.shader = sh
	mat.set_shader_parameter("tint", Color(col.r, col.g, col.b, 1.0))
	mat.set_shader_parameter("fade", FOG_FADE)
	var mi := MeshInstance3D.new()
	mi.name = "FogEdges"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func make_boundary(half: float, height := 40.0) -> void:
	edge_half = half  # T405: fog curtains go along these walls
	var tall := height + BOUNDARY_DEPTH
	for side in [[Vector3(0, 0, -half), Vector3(half * 2.0, tall, 2)], [Vector3(0, 0, half), Vector3(half * 2.0, tall, 2)],
			[Vector3(-half, 0, 0), Vector3(2, tall, half * 2.0)], [Vector3(half, 0, 0), Vector3(2, tall, half * 2.0)]]:
		var body := StaticBody3D.new()
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = side[1]
		col.shape = box
		body.add_child(col)
		body.position = side[0] + Vector3(center.x, (height - BOUNDARY_DEPTH) * 0.5, center.y)
		add_child(body)

## T223: the arena's environment, made this map's own (a copy) so changes (fog, sky) don't
## leak into the next match on another map.
## A Sky of this map's own on env (T346). Holds on to the Sky it replaces while the map lives:
## Godot 4.6's compatibility renderer doesn't unlink a freed Sky from its list of skies to build,
## so dropping one in the frame it was loaded or changed (the arena's, just instanced) leaks two
## radiance maps at exit. Later, it has drawn once and frees cleanly with the map.
var _replaced_sky: Sky
func own_sky(env: Environment) -> Sky:
	_replaced_sky = env.sky
	env.sky = Sky.new()
	return env.sky

func own_environment() -> Environment:
	var we := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we == null or we.environment == null:
		return null
	we.environment = we.environment.duplicate()
	return we.environment
