extends MeshInstance3D
# T193 (user 2026-11-02: blob shadows, vanilla-Minecraft style): a soft dark disc on the
# ground under its parent mech, used when Settings -> Shadows is BLOB (the sun casts no
# shadows then). Follows the mech in plan view, lies on whatever is below it, shrinks and
# fades with height (jumps), hides with the mech (death) and while it is stealthed.

const MAX_DROP := 12.0  # m below the mech's feet that still gets a shadow
const LIFT := 0.07      # m over the collider: clear of what is drawn flush on it (Glacier's ice sheet, 0.04, the same height as the disc before: they flickered; Factory's pads, 0.06)
const FADE_H := 8.0     # m of height over which the disc shrinks/fades to its minimum

var radius := 1.0

static var _mat: StandardMaterial3D
# T698 (user 2026-12-11: "check for easy draw call wins again"): every disc is one instance of a shared
# MultiMesh -- one draw for all mechs (was one each). This node still keeps the disc's transform, visible and
# transparency (what the probes read); it just has no mesh of its own.
const MAX_DISCS := 64
static var _mmi: MultiMeshInstance3D
static var _host_id := 0  # the arena it draws in
static var _slots: Array = []
var _slot := -1

func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# one per arena: the title reel builds the next one in the frame the last is freed, so the old node was still
	# valid here -- and gone a moment later, with every disc drawing into it
	var host := get_parent().get_parent()
	if _mmi == null or not is_instance_valid(_mmi) or _host_id != host.get_instance_id():
		_host_id = host.get_instance_id()
		var q := QuadMesh.new()
		q.orientation = PlaneMesh.FACE_Y
		q.material = _material()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = q
		mm.instance_count = MAX_DISCS
		mm.visible_instance_count = 0
		_mmi = MultiMeshInstance3D.new()
		_mmi.multimesh = mm
		_mmi.top_level = true
		_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_mmi.custom_aabb = AABB(Vector3(-5000, -1000, -5000), Vector3(10000, 2000, 10000))  # never culled as a whole
		host.add_child.call_deferred(_mmi)
		_slots.clear()
	_slot = _slots.find(null)
	if _slot < 0 and _slots.size() < MAX_DISCS:
		_slot = _slots.size()
		_slots.append(null)
	if _slot >= 0:
		_slots[_slot] = self
		_mmi.multimesh.visible_instance_count = maxi(_mmi.multimesh.visible_instance_count, _slot + 1)

func _exit_tree() -> void:
	_put(false)
	if _slot >= 0 and _slot < _slots.size() and _slots[_slot] == self:
		_slots[_slot] = null

## Writes this disc into its MultiMesh instance (shown = its transform and fade; hidden = scaled to nothing).
func _put(shown: bool) -> void:
	if _slot < 0 or _mmi == null or not is_instance_valid(_mmi):
		return
	var mm := _mmi.multimesh
	mm.set_instance_transform(_slot, global_transform if shown else Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	mm.set_instance_color(_slot, Color(1, 1, 1, 1.0 - transparency))

static func _material() -> StandardMaterial3D:
	if _mat == null:
		var g := Gradient.new()
		g.set_color(0, Color(0, 0, 0, 0.55))
		g.set_color(1, Color(0, 0, 0, 0))
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.albedo_texture = tex
		_mat.vertex_color_use_as_albedo = true  # T698: the instance color's alpha is the fade
	return _mat

func _process(_delta: float) -> void:
	var m := get_parent() as Node3D
	if m == null or not m.visible or m.get("is_stealthy"):
		visible = false
		_put(false)
		return
	var from := m.global_position + Vector3.UP * 0.5
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (MAX_DROP + 0.5), 1)
	q.exclude = [(m as CollisionObject3D).get_rid()] if m is CollisionObject3D else []
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		visible = false
		_put(false)
		return
	var n: Vector3 = hit.normal
	var x := n.cross(Vector3.FORWARD) if absf(n.dot(Vector3.FORWARD)) < 0.99 else Vector3.RIGHT
	x = x.normalized()
	var k := clampf(1.0 - (m.global_position.y - hit.position.y) / FADE_H, 0.3, 1.0)
	visible = true
	var d := 2.0 * radius * k
	global_transform = Transform3D(Basis(x * d, n, x.cross(n) * d), hit.position + n * LIFT)
	transparency = 1.0 - k
	_put(true)
