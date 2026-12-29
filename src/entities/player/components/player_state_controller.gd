class_name PlayerStateController
extends Node

## Player activity state (menus, gameplay, vehicle) and every system toggled by it

signal control_disabled
## Emitted when on-foot control changed
signal local_control_changed(enabled: bool)

var state: PlayerEntity.PlayerState = PlayerEntity.PlayerState.INACTIVE

var _player: PlayerEntity
var _initialized: bool = false
var _gameplay_control_enabled: bool = false
var _has_local_control: bool = false

@onready var _input: InputController = %InputController
@onready var _skills: SkillsController = %SkillsController
@onready var _camera: CameraController = %CamRoot
@onready var _vehicle_rider: VehicleRider = %VehicleRider
@onready var _movement: PlayerMovementComponent = %MovementComponent


func initialize() -> void:
	_player = owner
	assert(_player, "PlayerEntity owner missing for " + name)
	assert(_input and _skills and _camera and _vehicle_rider, "State dependencies missing in " + name)
	_initialized = true
	ApplicationStateManager.state_changed.connect(_on_application_state_changed)
	PossessionManager.controlled_entity_changed.connect(_refresh_local_control.unbind(1))
	refresh_state()


func set_state(new_state: PlayerEntity.PlayerState) -> void:
	assert(_initialized, "PlayerStateController not initialized for " + name)

	state = new_state
	if new_state == PlayerEntity.PlayerState.IN_VEHICLE:
		_movement.clear_knockback()
	var is_active: bool = new_state == PlayerEntity.PlayerState.ACTIVE
	var is_alive: bool = _player.health.current_health > 0
	var simulate_physics: bool = is_active and is_alive
	var is_run_paused: bool = new_state == PlayerEntity.PlayerState.INACTIVE and ApplicationStateManager.has_active_run()
	# Demo ending fades last gameplay view out, losing player or camera before that would cut to empty background
	var keep_view: bool = is_active or (is_run_paused and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.DEMO_END))
	var keep_body_collidable: bool = is_alive and (is_active or is_run_paused)
	var can_control: bool = simulate_physics and not _player.is_respawning
	_gameplay_control_enabled = can_control
	if not can_control:
		control_disabled.emit()
	if is_active:
		if not _player.is_in_group(Groups.CONTROLLED):
			_player.add_to_group(Groups.CONTROLLED)
	else:
		_player.remove_from_group(Groups.CONTROLLED)
	_input.set_gameplay_input_enabled(can_control)
	_player.set_collision_layer_value(1, can_control)
	_player.collision_shape.set_deferred("disabled", not keep_body_collidable)
	_player.hurtbox.set_deferred("monitoring", can_control)
	_player.hurtbox.set_deferred("monitorable", can_control)
	_player.hitbox.set_deferred("monitoring", can_control)
	_player.hitbox.set_deferred("monitorable", can_control)
	_camera.set_active(keep_view)
	_camera.set_process_input(can_control)
	_camera.set_process_unhandled_input(can_control)
	_camera.set_process(can_control)
	_player.set_physics_process(simulate_physics)
	_player.visible = keep_view
	_skills.set_input_enabled(can_control)
	if is_active and PossessionManager.controlled_entity != _player:
		PossessionManager.set_controlled_player(_player)
	_refresh_local_control()


## Whether player currently owns local on-foot control
func has_local_control() -> bool:
	return _has_local_control


func _refresh_local_control() -> void:
	var enabled: bool = _gameplay_control_enabled and PossessionManager.controlled_entity == _player
	if enabled == _has_local_control:
		return
	_has_local_control = enabled
	local_control_changed.emit(enabled)


func refresh_state() -> void:
	if _vehicle_rider.is_in_vehicle:
		set_state(PlayerEntity.PlayerState.IN_VEHICLE)
	elif ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING):
		set_state(PlayerEntity.PlayerState.ACTIVE)
	else:
		set_state(PlayerEntity.PlayerState.INACTIVE)


func _on_application_state_changed(_new_state: ApplicationStateManager.GameState, _previous_state: ApplicationStateManager.GameState) -> void:
	# TODO Double check this
	refresh_state()
