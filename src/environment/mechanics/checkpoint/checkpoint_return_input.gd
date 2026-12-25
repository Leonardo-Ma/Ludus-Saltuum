class_name CheckpointReturnInput
extends Node

## Handles checkpoint return while owning body is under local control

signal hold_started
signal hold_ended

const HOLD_DURATION: float = 1.5

var _hold_timer: Timer

@onready var _body: Node3D = owner
@onready var _respawn_controller: RespawnController = %RespawnController


func _ready() -> void:
	assert(_body != null, "Controlled body missing in " + name)
	_hold_timer = Timer.new()
	_hold_timer.one_shot = true
	_hold_timer.wait_time = HOLD_DURATION
	_hold_timer.timeout.connect(_on_hold_timeout)
	add_child(_hold_timer)

	CheckpointManager.checkpoint_cleared.connect(_cancel_hold)
	PossessionManager.controlled_entity_changed.connect(_on_controlled_entity_changed)
	PlayerEvents.respawn_started.connect(_on_respawn_started)
	_on_controlled_entity_changed(PossessionManager.controlled_entity)


func _exit_tree() -> void:
	_cancel_hold()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_hold()


func _input(event: InputEvent) -> void:
	if event.is_action_released(InputActions.RETURN_TO_CHECKPOINT):
		_cancel_hold()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(InputActions.RETURN_TO_CHECKPOINT) or not _hold_timer.is_stopped():
		return
	if get_viewport().gui_get_focus_owner() != null or not _can_start_return():
		return
	_hold_timer.start()
	hold_started.emit()
	get_viewport().set_input_as_handled()


## Returns remaining hold time in seconds, or zero when idle
func get_hold_time_left() -> float:
	return _hold_timer.time_left if _hold_timer != null else 0.0


func _can_start_return() -> bool:
	return (
		PossessionManager.controlled_entity == _body and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING)
		and CheckpointManager.has_active_checkpoint() and _respawn_controller.can_recover()
	)


func _on_controlled_entity_changed(entity: Node3D) -> void:
	var has_control: bool = entity == _body
	set_process_input(has_control)
	set_process_unhandled_input(has_control)
	if not has_control:
		_cancel_hold()


func _on_hold_timeout() -> void:
	if _can_start_return():
		CheckpointManager.respawn_at_required_checkpoint(_respawn_controller)
	hold_ended.emit()


func _on_respawn_started(body: Node3D, _player: PlayerEntity, _duration: float) -> void:
	if body == _body:
		_cancel_hold()


func _cancel_hold() -> void:
	if _hold_timer != null and not _hold_timer.is_stopped():
		_hold_timer.stop()
		hold_ended.emit()
