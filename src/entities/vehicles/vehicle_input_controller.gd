@icon("uid://bcle4jlufep4u") # joystick.png
class_name VehicleInputController
extends Node

## Only reader of [Input] for vehicle, asked by vehicle while it is driven


func is_accelerating() -> bool:
	return Input.is_action_pressed(InputActions.MOVE_FORWARD) or Input.is_action_pressed(InputActions.VEHICLE_ACCELERATE)


func is_reversing() -> bool:
	return Input.is_action_pressed(InputActions.MOVE_BACKWARD) or Input.is_action_pressed(InputActions.VEHICLE_BRAKE)


## From -1 at full right to 1 at full left
func get_steering() -> float:
	return Input.get_axis(InputActions.MOVE_RIGHT, InputActions.MOVE_LEFT)
