class_name PhysicalShield
extends StaticBody3D

signal shield_broken

@export var max_shield_hp: float = 300.0
var shield_hp: float = 0.0

func activate(max_hp: float) -> void:
	max_shield_hp = max_hp
	shield_hp = max_hp
	visible = true
	$CollisionShape3D.disabled = false

func take_damage(amount: float, _source: Node3D = null) -> void:
	# _source unused; signature matches Mech.take_damage for uniform caller surface.
	if shield_hp <= 0.0:
		return
	var m := get_parent()
	while m != null and not m.is_in_group("mechs"):
		m = m.get_parent()
	if m != null and m.get_meta("staged", false):
		return  # its mech is still in the drop pod (Mech.request_damage)
	if m != null:
		m.shield_blocked_total += minf(amount, shield_hp)  # T679 balance log
	shield_hp -= amount
	if shield_hp <= 0.0:
		shield_hp = 0.0
		_break()

func _break() -> void:
	$CollisionShape3D.disabled = true
	if visible:  # T714: the kit shield buckles into plates (cosmetic, every peer runs _break)
		var m := get_parent()
		while m != null and not m.is_in_group("mechs"):
			m = m.get_parent()
		VFX.shield_plates(self, (m as Node3D).global_position if m is Node3D else global_position - global_basis.z)
	visible = false
	shield_broken.emit()
