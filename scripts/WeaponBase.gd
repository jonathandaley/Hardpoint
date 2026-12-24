class_name WeaponBase
extends Node3D
# Base weapon. Attach as a child of a hardpoint on a Mech.
# Override _do_fire() in subclasses.

signal hit_confirmed   # emitted when a shot lands on a valid target
signal reload_done     # T717: a FIXED magazine is full again (the local player's HUD plays the clunk)

enum MagazineType { FIXED, REFILLING }

# 0 = Light, 1 = Heavy -- must match the slot this weapon is placed in
@export var slot_size: int = 0
@export var damage: float = 10.0
@export var fire_rate: float = 2.0      # shots per second
@export var range: float = 100.0
@export var max_ammo: int = -1          # -1 = infinite; ignored by magazine logic
@export var magazine_type: MagazineType = MagazineType.FIXED
@export var reload_time: float = 1.5   # FIXED: seconds to reload full magazine
@export var refill_rate: float = 5.0   # REFILLING: ammo per second
@export var shake_magnitude: float = 0.0  # radians; 0 = no shake
@export var requires_lock: bool = false
@export var near_miss: float = 0.0  # T596 / T605 (every ray / projectile weapon): < 0 off; else a miss through an enemy's visible body (boxes grown by this, m) hits
@export var fire_sound_key: String = ""
@export var reload_start_sound_key: String = ""
@export var reload_done_sound_key: String = ""
@export var muzzle_flash_enabled: bool = true
var visual_scale := 1.0  # T191: set by WeaponVisuals (mech weapon_scale); flash at the barrel end
var muzzle_local := Vector3.ZERO  # T317: the kit model's barrel tip (WeaponVisuals); ZERO = no kit model
var barrel_w := 0.0               # T317: its barrel width (m), sizes the flash

## T317: the flash at the real barrel tip, sized to the barrel (falls back to the old spot / size).
# ---- T538: what a hit does, for the hangar tips / stat bars / weapon table (Hangar.weapon_tip) ----
# (user 2026-11-20: "A few weapons don't show their damage correctly; Patience, for example, should show
# a range. Arc, too."): each weapon that deals damage its own way says so here.

## Damage of one shot (trigger pull), lowest to highest case.
func damage_range() -> Vector2:
	return Vector2(damage, damage)

## The tip's DAMAGE line.
func damage_text() -> String:
	return num(damage)

static func num(v: float) -> String:
	return ("%d" % roundi(v)) if absf(v - roundf(v)) < 0.05 or v >= 20.0 else ("%.1f" % v)

func _muzzle_flash(bc: bool) -> void:
	var pos := to_global(muzzle_local) if muzzle_local != Vector3.ZERO \
		else global_position - global_transform.basis.z * 0.4 * visual_scale
	VFX.muzzle_flash(pos, muzzle_color, bc, barrel_w * 1.2 if barrel_w > 0.0 else 0.26)
@export var impact_sound_enabled: bool = true
@export var muzzle_color: Color = Color(1.0, 0.80, 0.30)

var owner_mech: Node3D = null   # set by Mech._setup_weapon_owners() at ready time

## T462: an unreliable server -> clients RPC on this weapon, held while its mech has just respawned
## (Mech.rpc_fx: a respawned mech's gunfire can overtake its reliable spawn on a lossy link).
func rpc_fx(method: StringName, args: Array) -> void:
	if owner_mech != null and owner_mech.has_method("rpc_fx"):
		owner_mech.call("rpc_fx", self, method, args)
	else:
		callv("rpc", [method] + args)
var ammo: int = -1
var _cooldown: float = 0.0
var _reloading: bool = false
var _reload_timer: float = 0.0
var _refill_accum: float = 0.0

func _ready() -> void:
	ammo = max_ammo

# Cooldown / reload / refill run at the fixed physics rate (not render rate):
# fire() is triggered from Mech._physics_process, so timing these on _process
# made fire cadence, reload, and refill frame-rate dependent (caught by the MP
# autodebug determinism self-test; same fix family as the MachineGun ramp #9 and
# AI turn-speed #22). Subclasses that override _physics_process must call
# super._physics_process(delta); purely visual/audio timers stay in their _process.
func _physics_process(delta: float) -> void:
	if not Game.prof_on:  # T165 profiling shim (base weapon tick; subclasses' super calls land here)
		_physics_process_impl(delta)
		return
	var t0 := Time.get_ticks_usec()
	_physics_process_impl(delta)
	Game.prof_add("weapon_base", Time.get_ticks_usec() - t0)

func _physics_process_impl(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta

	if max_ammo < 0:
		return  # infinite - no magazine logic

	# V38: clients don't simulate ammo; it arrives via Mech._sync_ammo. The FIXED
	# reload timer still ticks client-side (cosmetic: HUD reload bar, seeded by
	# _sync_reload_started); ammo refill and REFILLING regen stay server-only.
	var _client: bool = multiplayer.has_multiplayer_peer() and not multiplayer.is_server()

	match magazine_type:
		MagazineType.FIXED:
			if _reloading:
				_reload_timer -= delta
				if _reload_timer <= 0.0:
					_reloading = false
					if not _client:
						ammo = max_ammo
					if reload_done_sound_key != "":
						SoundManager.play_sfx(reload_done_sound_key, global_position)
					reload_done.emit()
		MagazineType.REFILLING:
			if not _client and ammo < max_ammo:
				_refill_accum += refill_rate * delta
				var add: int = int(_refill_accum)
				if add > 0:
					ammo = mini(max_ammo, ammo + add)
					_refill_accum -= float(add)

func fire() -> void:
	if _cooldown > 0.0:
		return
	if _reloading:
		return
	if max_ammo >= 0 and ammo <= 0:
		if magazine_type == MagazineType.FIXED:
			_start_reload()
		return
	_cooldown = 1.0 / fire_rate
	_do_fire()
	var _bc: bool = multiplayer.has_multiplayer_peer() and multiplayer.is_server()
	if fire_sound_key != "":
		SoundManager.play_sfx(fire_sound_key, global_position, _bc)
	if muzzle_flash_enabled:
		_muzzle_flash(_bc)
	if shake_magnitude > 0.0 and owner_mech != null and owner_mech.has_method("apply_camera_shake"):
		owner_mech.apply_camera_shake(shake_magnitude)
	if max_ammo >= 0:
		ammo -= 1
		if ammo <= 0 and magazine_type == MagazineType.FIXED:
			_start_reload()

func try_reload() -> void:
	if magazine_type != MagazineType.FIXED:
		return
	if _reloading or max_ammo < 0 or ammo == max_ammo:
		return
	_start_reload()

func is_reloading() -> bool:
	return _reloading

func get_cooldown_fraction() -> float:
	if fire_rate <= 0.0:
		return 0.0
	return clampf(_cooldown * fire_rate, 0.0, 1.0)

func get_reload_progress() -> float:
	if not _reloading or reload_time <= 0.0:
		return 1.0
	return clampf(1.0 - _reload_timer / reload_time, 0.0, 1.0)

func _start_reload() -> void:
	start_reload_cosmetic()
	# B35/V44: reload runs server-side only; broadcast the start so clients tick
	# a cosmetic timer for the HUD reload bar (refill itself arrives via _sync_ammo).
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and owner_mech != null:
		owner_mech.rpc(&"_sync_reload_started", owner_mech.get_weapons().find(self))

# Shared by the server reload path and the client-side _sync_reload_started seam.
func start_reload_cosmetic() -> void:
	_reloading = true
	_reload_timer = reload_time
	if reload_start_sound_key != "":
		SoundManager.play_sfx(reload_start_sound_key, global_position)

# T316 (user 2026-11-05: the bullet impact sound "should not play for laser, arc, or patience. Any
# raycast weapons added in the future, either"): only a projectile's hit plays it -- projectile
# weapons pass by_projectile from their on_hit; any raycast weapon is silent by default.
# T330 (user: three heavy shotguns point-blank lagged the game): one impact sound + spark burst per
# CUE_GAP physics ticks per weapon, so a 25-pellet blast makes one, not 25 (657 extra nodes for
# three blasts before). The hit confirm + its owner RPC stay per hit (hit_confirm oracle, B32).
const CUE_GAP := 3
var _last_cue_tick := -CUE_GAP

## T392: what an instant weapon's ray hit (an `intersect_ray` result, {} = nothing): anything
## damageable on another team takes `amount` and the shooter gets its hit marker. The one
## place the team check lives for RaycastGun, LaserCannon, ArcWeapon and Patience (B27).
func _hit(result: Dictionary, amount: float) -> void:
	if not result.is_empty() and result.collider.has_method("note_block"):
		result.collider.note_block(int(owner_mech.get("team")))  # T679: a WALL stopped it
	if result.is_empty() or not result.collider.has_method("take_damage"):
		return
	var target_team: int = result.collider.get("team") if "team" in result.collider else -1
	var own_team: int = owner_mech.get("team") if "team" in owner_mech else -2
	if target_team != own_team:
		result.collider.take_damage(amount, self)
		_emit_hit_if_visible(result.collider, result.position)

## T801 (user 2026-12-22: "Laser can shoot through its own Eiger shield" + "I think weapons want to consistently
## trace their fire from the weapon location, not along the camera."): the camera's ray only finds the aim point
## (`aim`, its intersect_ray result -- a near-miss's mech included -- and `aim_pos`); the shot leaves the gun for it,
## and whatever it meets first on that line takes it instead (a wall the camera, ~6 m back and up, saw over; a mech
## in front of the muzzle). Projectile guns already fly from the gun.
func muzzle_trace(aim: Dictionary, aim_pos: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(shot_origin(), aim_pos)
	q.exclude = owner_mech.get_exclude_rids()
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	if h.is_empty() or (not aim.is_empty() and h.collider == aim.collider) or (h.position as Vector3).distance_to(aim_pos) < 0.05:
		return aim  # a clear line to the aim point (or to its own surface)
	return h

## Where a shot starts: `at` (the gun, unless given), or just short of whatever solid is between the mech and it. Guns
## sit outside the hit capsule, so against a wall they are inside it -- and a ray that starts inside a body never hits
## that body, so the shot went through any thickness (T801 only covered a gun standing clear of the wall). Followed
## out to the shoulder, then forward along the barrel, so a gun past the wall's edge or over its top still fires
## clear, and one in a wall at the mech's side fires along it. Teammates don't count: a shot passes the one it is in.
func shot_origin(at := Vector3.INF) -> Vector3:
	if at == Vector3.INF:
		at = global_position
	var mid := Vector3(owner_mech.global_position.x, at.y, owner_mech.global_position.z)
	var fwd: Vector3 = -(owner_mech.call("get_aim_basis") as Basis).z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var shoulder := at - fwd * fwd.dot(at - mid)
	var ex: Array = []
	for m in get_tree().get_nodes_in_group("mechs"):
		if m.has_method("get_exclude_rids") and (m == owner_mech or m.get("team") == owner_mech.get("team")):
			ex.append_array(m.call("get_exclude_rids"))
	for leg: Array in [[mid, shoulder], [shoulder, at]]:
		var q := PhysicsRayQueryParameters3D.create(leg[0], leg[1])
		q.exclude = ex
		var h := get_world_3d().direct_space_state.intersect_ray(q)
		if not h.is_empty():
			return (h.position as Vector3).move_toward(leg[0], SHOT_BACK_M)
	return at

const SHOT_BACK_M := 0.02  # m short of the wall, so the shot's own ray meets it

## T596 (user 2026-12-02: near-misses "Fit to visible, lasers are fine to be a bit wider but not much, and don't
## ever count weapons in hitbox"): a shot whose ray met nothing damageable still lands on an enemy whose VISIBLE BODY
## it passed through -- the box of each of its body meshes (grown by `grow` m) -- short of whatever the ray did hit,
## so walls still block. `ray` is intersect_ray's result for from -> to; returns that shape or `ray` unchanged.
## The capsule stays the movement body; only these near-misses use the boxes.
## T605: every round in flight asks this each step, so the living mechs (team, spot, reach) are gathered once per
## physics frame, and a mech's body meshes + their world bounds once per frame it is passed near; a segment that
## misses the bounds skips the per-mesh tests (all-MG 5v5 native: +0.8 ms a tick uncached, ~+0.2 ms now).
## ponytail: rounds x living mechs per tick; a spatial grid if the browser bench shows it
static var _nm_frame := -1
static var _nm_mechs: Array = []  # [mech, position, reach, team, [body meshes, world AABB] or null until needed]

static func near_miss_hit(tree: SceneTree, from: Vector3, to: Vector3, ray: Dictionary, own_team: int, grow: float = 0.0) -> Dictionary:
	if not ray.is_empty() and ray.collider != null and ray.collider.has_method("take_damage"):
		return ray
	if Engine.get_physics_frames() != _nm_frame:
		_nm_frame = Engine.get_physics_frames()
		_nm_mechs.clear()
		for m in tree.get_nodes_in_group("mechs"):
			if is_instance_valid(m) and not m.get("is_dead"):
				_nm_mechs.append([m, (m as Node3D).global_position, 6.0 * maxf(1.0, (m as Node3D).scale.x), int(m.get("team")), null])
	var end: Vector3 = ray.position if not ray.is_empty() else to
	var best := {}
	var best_d := INF
	for e in _nm_mechs:
		if e[3] == own_team:
			continue
		var c: Vector3 = e[1]
		if Geometry3D.get_closest_point_to_segment(c, from, end).distance_to(c) > e[2]:
			continue  # nowhere near it
		if not is_instance_valid(e[0]) or e[0].get("is_dead"):
			continue  # freed or killed earlier this frame
		var m: Node = e[0]
		if e[4] == null:
			var ms := body_meshes(m)
			var wb := AABB()
			for i in ms.size():
				var w: AABB = (ms[i] as MeshInstance3D).global_transform * (ms[i] as MeshInstance3D).get_aabb()
				wb = w if i == 0 else wb.merge(w)
			e[4] = [ms, wb]
		if (e[4][1] as AABB).grow(grow + 0.5).intersects_segment(from, end) == null:
			continue  # misses the whole body (+0.5 m: the bounds can be a frame old; the mesh tests below are live)
		for mi in e[4][0]:
			var xf: Transform3D = (mi as MeshInstance3D).global_transform
			var box: AABB = (mi as MeshInstance3D).get_aabb()
			if grow > 0.0:
				box = box.grow(grow / maxf(xf.basis.get_scale().x, 0.001))  # meters in the world, not the mesh
			var p: Variant = box.intersects_segment(xf.affine_inverse() * from, xf.affine_inverse() * end)
			if p != null:
				var g: Vector3 = xf * (p as Vector3)
				if from.distance_to(g) < best_d:
					best_d = from.distance_to(g)
					best = {"collider": m, "position": g}
	return best if not best.is_empty() else ray

## T596: what a mech looks like -- every shown mesh under its Torso and Legs, never a weapon (a WeaponBase on a
## hardpoint) or the physical shield (a body of its own); effects hang off the mech root, outside both.
static func body_meshes(mech: Node) -> Array:
	var out: Array = []
	for part in ["Torso", "Legs"]:
		var root := mech.get_node_or_null(part)
		if root != null:
			_collect_body(root, out)
	return out

static func _collect_body(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is WeaponBase or c is PhysicsBody3D:
			continue
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and (c as MeshInstance3D).is_visible_in_tree():
			out.append(c)
		_collect_body(c, out)

func _emit_hit_if_visible(target: Node, hit_pos: Vector3 = Vector3.ZERO, by_projectile := false) -> void:
	if target != null and target.get("is_stealthy"):
		return
	hit_confirmed.emit()
	var _bc: bool = multiplayer.has_multiplayer_peer() and multiplayer.is_server()
	# B32/V44: hits land server-side (V38), so a remote peer's own hit-X never
	# flashed; forward the confirm to the owning peer, which re-emits its local
	# weapon signal so existing HUD connections work unchanged.
	if _bc and owner_mech != null and "owner_peer_id" in owner_mech:
		var owner_peer: int = owner_mech.owner_peer_id
		if owner_peer > 1 and owner_peer in multiplayer.get_peers():
			var slot: int = owner_mech.get_weapons().find(self)
			owner_mech.rpc_id(owner_peer, &"_sync_hit_confirmed", slot)
	var tick := Engine.get_physics_frames()
	if tick - _last_cue_tick < CUE_GAP:
		return
	_last_cue_tick = tick
	if impact_sound_enabled and by_projectile:
		var sfx_pos := hit_pos if hit_pos != Vector3.ZERO else (target as Node3D).global_position
		SoundManager.play_sfx("hit_impact", sfx_pos, _bc)
	var spark_pos := hit_pos if hit_pos != Vector3.ZERO \
		else (target as Node3D).global_position + Vector3(0, 1.0, 0)
	VFX.hit_sparks(spark_pos, Color(1.0, 0.55, 0.15), _bc)

func on_fire_release() -> void:
	pass

func _do_fire() -> void:
	push_warning("[WeaponBase] _do_fire() not overridden in %s" % get_script().resource_path)
