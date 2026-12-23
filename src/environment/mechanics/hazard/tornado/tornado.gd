class_name WindTube
extends Area3D

## Continuous directional wind push for bodies inside its area, push direction is local +Z

## Constant speed added by horizontal wind, tilted wind adds only its horizontal share
@export_range(0.0, 20.0, 0.01, "suffix:m/s") var push_speed: float = 0.33
## Acceleration from vertical wind, tilted wind adds only its vertical share
@export_range(0.0, 100.0, 0.5, "suffix:m/s²") var lift_acceleration: float = 20.0
@export_range(1.0, 100.0, 0.5, "suffix:m/s") var max_wind_speed: float = 25.0
## Exponential velocity decay rate, 3.08 matches former 0.95 per tick at 60 ticks
@export_range(0.0, 20.0, 0.01, "suffix:1/s") var velocity_damping: float = 3.08

var _bodies_inside: Array[CharacterBody3D] = []


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


#region Wind application
func _physics_process(delta: float) -> void:
	if _bodies_inside.is_empty():
		return

	var wind_direction: Vector3 = global_transform.basis.z.normalized()
	for body: CharacterBody3D in _bodies_inside.duplicate():
		if not is_instance_valid(body):
			_bodies_inside.erase(body)
			continue

		if body.is_in_group(Groups.PLAYERS):
			var movement: PlayerMovementComponent = body.get_node(^"%PlayerMovementComponent")
			_blow(movement, wind_direction, delta)
		elif body is NPCEntity:
			var npc: NPCEntity = body
			_blow(npc.npc_movement_controller, wind_direction, delta)


## Vertical wind lifts body with growing speed, horizontal wind is constant push that steering can work against
func _blow(movement: MovementComponent, wind_direction: Vector3, delta: float) -> void:
	# Apply damping to prevent excessive speed
	movement.add_drag(velocity_damping, max_wind_speed)
	# Always apply upward force
	movement.add_acceleration(Vector3.UP * wind_direction.y * lift_acceleration, delta)
	movement.add_push_velocity(wind_direction * push_speed)
#endregion


#region Body tracking
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		_bodies_inside.append(body)


func _on_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D:
		_bodies_inside.erase(body)
#endregion
