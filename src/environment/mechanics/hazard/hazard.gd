@abstract class_name Hazard
extends Area3D

signal activate
signal deactivate

@export var attack: Attack
@export var hitbox_shape: CollisionShape3D

## Filtered on enter only, body may leave Groups.CONTROLLED while inside (entering vehicle)
var _bodies_inside: Array[Node3D] = []

@onready var _hitbox: Hitbox = %Hitbox


## Children should override this instead of _ready()
@abstract func _child_ready() -> void


func _ready() -> void:
	assert(attack, "Attack missing in " + name)
	assert(hitbox_shape, "Collision shape missing in " + name)
	if !attack.hitkill:
		assert(attack.damage > 0, "Attack property incorrect for " + name)
	_hitbox.attack = attack
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	_child_ready()


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(Groups.CONTROLLED) and not body.is_in_group(Groups.ENEMIES):
		return
	if body in _bodies_inside:
		return

	_bodies_inside.append(body)
	if _bodies_inside.size() == 1:
		hitbox_shape.set_deferred(&"disabled", false)
		activate.emit()


func _on_body_exited(body: Node3D) -> void:
	if body not in _bodies_inside:
		return

	_bodies_inside.erase(body)
	if _bodies_inside.is_empty():
		hitbox_shape.set_deferred(&"disabled", true)
		deactivate.emit()
