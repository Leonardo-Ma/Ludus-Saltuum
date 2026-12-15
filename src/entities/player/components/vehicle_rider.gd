@icon("uid://cnh3cb7j05iq7") # classic_car_side.png
class_name VehicleRider
extends Node

## TODO Consider moving this to be instantiated by vehicle logic instead of being a player controller
## Handles vehicle entry/exit logic [br]
## Makes player follow vehicle global transform

signal vehicle_entered
signal vehicle_exited(exit_position: Vector3)

var is_in_vehicle: bool = false

var vehicle: PlayerCar:
	get:
		return _vehicle

var _vehicle: PlayerCar = null

@onready var _player: PlayerEntity = owner
@onready var _state: PlayerStateController = %PlayerStateController


func _ready() -> void:
	assert(_player and _state, "VehicleRider dependencies missing in " + name)
	_setup_component_connections()


func _physics_process(_delta: float) -> void:
	assert(_player, "PlayerEntity missing in " + name)
	if not is_in_vehicle:
		return
	if not is_instance_valid(_vehicle):
		_exit_vehicle_on_invalid()
		return
	# TODO Maybe route this to movement controller?
	_player.global_position = _vehicle.global_position


func _setup_component_connections() -> void:
	vehicle_entered.connect(_on_vehicle_entered)
	vehicle_exited.connect(_on_vehicle_exited)


#region Public API
func enter_vehicle(player_car: PlayerCar) -> void:
	assert(player_car != null, "VehicleRider: vehicle missing in " + name)
	if is_in_vehicle:
		return
	_vehicle = player_car
	is_in_vehicle = true
	player_car.tree_exiting.connect(_on_vehicle_tree_exiting, CONNECT_ONE_SHOT)
	vehicle_entered.emit()


func exit_vehicle(exit_position: Vector3) -> void:
	if not is_in_vehicle:
		return
	if is_instance_valid(_vehicle):
		_vehicle.tree_exiting.disconnect(_on_vehicle_tree_exiting)
	_player.global_position = exit_position
	_player.velocity = Vector3.ZERO
	_vehicle = null
	is_in_vehicle = false
	vehicle_exited.emit(exit_position)

#endregion


#region Private API
func _on_vehicle_entered() -> void:
	_state.refresh_state()


func _on_vehicle_exited(_exit_position: Vector3) -> void:
	_state.refresh_state()


func _on_vehicle_tree_exiting() -> void:
	_exit_vehicle_on_invalid()


func _exit_vehicle_on_invalid() -> void:
	_vehicle = null
	is_in_vehicle = false
	vehicle_exited.emit(_player.global_position)
#endregion
