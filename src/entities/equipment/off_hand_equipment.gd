@tool
class_name OffHandEquipment
extends Resource

## Held scene and grip for the left hand, with guard available for shields

@export var held_scene: PackedScene:
	set(value):
		held_scene = value
		emit_changed()
@export var grip: Transform3D = Transform3D.IDENTITY:
	set(value):
		grip = value
		emit_changed()
@export var guard: ShieldGuardProfile


func validate(item_name: String) -> void:
	assert(held_scene, "Off-hand scene missing in " + item_name)
	if guard:
		guard.validate(item_name)
