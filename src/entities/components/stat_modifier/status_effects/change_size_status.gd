class_name ChangeSizeStatus
extends StatusEffect

## Can be used for gigantify or shrink

@export_range(0.01, 100.0, 0.01) var scale_factor: float = 10.0

@export_range(0.01, 10.0, 0.01) var speed_multiplier: float = 1.0
@export_range(0.01, 10.0, 0.01) var jump_multiplier: float = 1.0


func get_id() -> StringName:
	return &"change_size"


func get_status_name() -> String:
	return "ChangeSize"


func on_apply(active_status: ActiveStatusEffect) -> void:
	var size: PlayerSizeController = active_status.target.get_node(^"%PlayerSizeController")
	size.set_size_factor(scale_factor)
	var movement: PlayerMovementComponent = active_status.target.get_node(^"%PlayerMovementComponent")
	movement.speed_multiplier *= speed_multiplier
	movement.jump_multiplier *= jump_multiplier


func on_remove(active_status: ActiveStatusEffect) -> void:
	var size: PlayerSizeController = active_status.target.get_node(^"%PlayerSizeController")
	size.set_size_factor(1.0)
	var movement: PlayerMovementComponent = active_status.target.get_node(^"%PlayerMovementComponent")
	movement.speed_multiplier /= speed_multiplier
	movement.jump_multiplier /= jump_multiplier
