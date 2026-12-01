class_name ConveyorBelt
extends StaticBody3D

## Surface carrying touching bodies along local -Z via constant_linear_velocity

@export_range(-50.0, 50.0, 0.1, "suffix:m/s") var speed: float = 2.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_WORLD or what == NOTIFICATION_TRANSFORM_CHANGED:
		constant_linear_velocity = -global_basis.z.normalized() * speed
