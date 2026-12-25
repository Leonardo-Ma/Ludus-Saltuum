class_name VehicleRespawnController
extends RespawnController

## Holds driving controls until recovery fade ends [br]
## Unattended vehicle returns to authored placement at once

@onready var _car: PlayerCar = owner


## Unattended vehicle recovers without respawn sequence, nobody watches or waits for it
func recover_from_fall(delay: float) -> void:
	if not _car.is_driven:
		# TODO Verify that pushed cars can always recover before they softlock a route
		_car.recover_unattended()
		return
	super(delay)


func can_recover() -> bool:
	return not is_respawning()


func get_player() -> PlayerEntity:
	return _car.get_driver()


func get_respawn_transform() -> Transform3D:
	return CheckpointManager.get_respawn_transform() if _car.is_driven else _car.get_authored_transform()


func _on_started() -> void:
	_car.suspend_driving()


func _on_arrived(target_transform: Transform3D) -> void:
	_car.place_at(target_transform)


func _on_finished() -> void:
	_car.resume_driving()


func _on_cancelled() -> void:
	_car.resume_driving()
