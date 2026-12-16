extends StaticBody3D
# T663: Eiger's WALL -- up to two per Eiger (T674), each on its own timer; Mech._rpc_wall builds it on every peer from the
# server's numbers (see "Eiger WALL" in Mech.gd). A static box on the world's layer, not under any mech: every ray
# (hitscan, beams, a projectile's step, a homing missile's look-ahead, bots' sight and muzzle lines, the lock-on ray)
# and every mech's movement meets it the way they meet terrain, from both sides (a ray hitting a mech's own child
# would count as hitting that mech: _los_to, HomingProjectile._clear). Not damageable: no take_damage.
# Two draws: the slab (the Eiger's own armor tile) and the team-colored glowing frame (one merged mesh).

const EDGE := 0.2     # m, the frame's width
const LIP := 0.03     # m the frame stands proud of the slab (no shared face planes: no z-fighting)
const RISE_S := 0.25  # cosmetic: the slab rises out of the ground (and T675 sinks back into it at the end); the collision is whole from the start, gone at the sink's start
const ARMOR_TILE := "res://assets/hardpoint/textures/eiger-armor.png"

## s left: T674 the wall's own timer on every peer (its owner's death drops it sooner).
var life := 0.0
var owner_mech: Node = null  # T679: the Eiger whose wall it is (its wall_blocks count)

## T679 balance log: a hitscan shot / projectile from `shooter_team` stopped here (beams aren't counted).
func note_block(shooter_team: int) -> void:
	if owner_mech != null and is_instance_valid(owner_mech):
		owner_mech.wall_blocks[1 if shooter_team == int(owner_mech.get("team")) else 0] += 1
var _rise: Tween = null  # T675: a sink that starts mid-rise stops it

static var _slab_mat: StandardMaterial3D = null
static var _edge_mats := {}  # team color (html) -> material

var wall_size := Vector3.ZERO  # T732: bots round its ends on the way into its shadow

func setup(size: Vector3, secs: float, color: Color) -> void:
	life = secs
	wall_size = size
	add_to_group("walls")
	collision_layer = 1
	collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	add_child(cs)
	var vis := Node3D.new()  # pivot on the bottom edge: the meshes grow up from the ground
	vis.name = "Vis"
	vis.position.y = -0.5 * size.y
	add_child(vis)
	var slab := MeshInstance3D.new()
	slab.name = "Slab"
	var bm := BoxMesh.new()
	bm.size = size
	slab.mesh = bm
	slab.material_override = _slab_material()
	var edge := MeshInstance3D.new()
	edge.name = "Edge"
	edge.mesh = _frame(size)
	edge.material_override = _edge_material(color)
	for mi in [slab, edge]:
		(mi as MeshInstance3D).position.y = 0.5 * size.y
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vis.add_child(mi)
	vis.scale.y = 0.05
	_rise = vis.create_tween()
	_rise.tween_property(vis, "scale:y", 1.0, RISE_S).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_grind(size, true)

## T715 (handoff s8; decoration only): it grinds -- a sideways shudder while it moves -- and throws dust and chunks of
## the floor (VFX.wall_debris; the chunks stay as a rubble ring).
const GRIND_M := 0.05
var _grind_left := 0.0

func _grind(size: Vector3, rising: bool) -> void:
	_grind_left = RISE_S + 0.15
	set_process(true)
	if not is_inside_tree():
		return
	# the ground under it (its foot is sunk below): a ray down from its middle, not counting itself
	var q := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * size.y)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var ground: Vector3 = hit.position if not hit.is_empty() else global_position - Vector3.UP * 0.5 * size.y
	var ex: Array[RID] = [get_rid()]
	VFX.wall_debris(ground, global_basis, size.x, size.y, rising, ex)

func _process(delta: float) -> void:
	var vis := get_node_or_null("Vis") as Node3D
	_grind_left -= delta
	if vis == null or _grind_left <= 0.0:
		if vis != null:
			vis.position.x = 0.0
		set_process(false)
		return
	vis.position.x = randf_range(-GRIND_M, GRIND_M)

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		sink()

## T675 (HUMAN_FOUND 2026-12-09: "make the wall sink into the ground, reversing the startup animation"): its time up
## or its owner dead -- it blocks nothing from now on (out of every ray and move this tick, not at frame end: B72),
## isn't a standing wall any more (the walls group: placement, the late state, the sync log), and lowers into the
## ground over the rise's RISE_S, then frees itself. Every peer runs it from its own timer / the death.
func sink() -> void:
	if not is_in_group("walls"):
		return
	remove_from_group("walls")
	SoundManager.play_sfx("wall_sink", global_position, false, 1.0, -6.0)  # T713
	collision_layer = 0
	set_physics_process(false)
	var vis := get_node_or_null("Vis") as Node3D
	if vis == null:
		queue_free()
		return
	if _rise != null and _rise.is_valid():
		_rise.kill()
	var cs := get_child(0) as CollisionShape3D
	if cs != null and cs.shape is BoxShape3D:
		_grind((cs.shape as BoxShape3D).size, false)
	var tw := vis.create_tween()
	tw.tween_property(vis, "scale:y", 0.05, RISE_S).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(queue_free)

## The frame: a strip along the top and down both ends, standing LIP proud of the slab on every side.
static func _frame(size: Vector3) -> Mesh:
	var st := SurfaceTool.new()
	var d := size.z + 2.0 * LIP
	var top := BoxMesh.new()
	top.size = Vector3(size.x + 2.0 * LIP, EDGE, d)
	st.append_from(top, 0, Transform3D(Basis(), Vector3(0.0, 0.5 * size.y + LIP - 0.5 * EDGE, 0.0)))
	var post := BoxMesh.new()
	post.size = Vector3(EDGE, size.y, d)
	for s in [-1.0, 1.0]:
		st.append_from(post, 0, Transform3D(Basis(), Vector3(s * (0.5 * size.x + LIP - 0.5 * EDGE), 0.0, 0.0)))
	return st.commit()

static func _slab_material() -> StandardMaterial3D:
	if _slab_mat == null:
		_slab_mat = MechVisuals._mat_tex(ARMOR_TILE)  # chunky pixels, nearest (the Eiger's own plates)
	return _slab_mat

## Unshaded in the team color: own side blue, the other red, on every screen (Game.team_color).
static func _edge_material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _edge_mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = color
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 2.0
		_edge_mats[key] = m
	return _edge_mats[key]
