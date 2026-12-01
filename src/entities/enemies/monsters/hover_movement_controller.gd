class_name HoverMovementController
extends NPCMovementController

## Follows ground navigation routes while keeping body above terrain

@export var ground_probe: RayCast3D
@export_range(0.1, 1.0, 0.05, "suffix:m") var hover_height: float = 0.8
@export_range(0.1, 10.0, 0.1, "suffix:m/s") var climb_speed: float = 3.0


func _child_ready() -> void:
	super._child_ready()
	assert(ground_probe, "Ground probe missing in " + name)


func get_vertical_velocity(delta: float) -> float:
	if not ground_probe.is_colliding():
		return 0.0

	var height_error: float = ground_probe.get_collision_point().y + hover_height - _character_owner.global_position.y
	return clampf(height_error / delta, -climb_speed, climb_speed)


func _get_route_height_offset() -> float:
	return hover_height
