class_name SpinnerHazard
extends StaticBody3D

## Shoves players away from nearest arm on quad spinner

@export_range(0.1, 20.0, 0.1, "or_greater", "suffix:m/s") var push_speed: float = 19.5

@onready var push_area: Area3D = %PushArea


func _ready() -> void:
	set_physics_process(false)
	push_area.body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if body is PlayerEntity:
		set_physics_process(true)


func _physics_process(_delta: float) -> void:
	var bodies: Array[Node3D] = push_area.get_overlapping_bodies()
	if bodies.is_empty():
		set_physics_process(false)
		return

	for body: Node3D in bodies:
		if body is PlayerEntity and body.state == PlayerEntity.PlayerState.ACTIVE and not body.is_respawning:
			var movement: PlayerMovementComponent = body.get_node(^"%PlayerMovementComponent")
			var offset: Vector3 = push_area.to_local(body.global_position)
			var arm_axis: Vector3 = Vector3.RIGHT if absf(offset.x) > absf(offset.z) else Vector3.BACK
			var side_axis: Vector3 = Vector3.UP.cross(arm_axis)
			var along_arm: float = 1.0 if offset.dot(arm_axis) >= 0.0 else -1.0
			var across_arm: float = 1.0 if offset.dot(side_axis) >= 0.0 else -1.0
			var direction: Vector3 = push_area.global_basis * (side_axis * across_arm + arm_axis * along_arm * 0.35)
			direction.y = 0.0
			movement.add_external_force(direction.normalized() * push_speed)
