class_name CheckpointReturnInput
extends Node

## Handles checkpoint return while owning body is under local control

signal hold_started
signal hold_ended

const HOLD_DURATION: float = 1.5

var _hold_timer: Timer

@onready var _body: Node3D = owner


func _ready() -> void:
	assert(_body != null, "Controlled body missing in " + name)
	_hold_timer = Timer.new()
	_hold_timer.one_shot = true
	_hold_timer.wait_time = HOLD_DURATION
	_hold_timer.timeout.connect(_on_hold_timeout)
	add_child(_hold_timer)

	CheckpointManager.checkpoint_cleared.connect(_cancel_hold)
	ControlledEntityEvents.controlled_entity_changed.connect(_on_controlled_entity_changed)
	ControlledEntityEvents.player_respawning.connect(_cancel_hold.unbind(1))
	_on_controlled_entity_changed(ControlledEntityEvents.controlled_entity)


func _exit_tree() -> void:
	_cancel_hold()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_hold()


func _input(event: InputEvent) -> void:
	if event.is_action_released(&"return_to_checkpoint"):
		_cancel_hold()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"return_to_checkpoint") or not _hold_timer.is_stopped():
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
		ControlledEntityEvents.controlled_entity == _body and ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING)
		and CheckpointManager.has_active_checkpoint() and ControlledEntityEvents.can_request_checkpoint_return()
	)


func _on_controlled_entity_changed(entity: Node3D) -> void:
	var has_control: bool = entity == _body
	set_process_input(has_control)
	set_process_unhandled_input(has_control)
	if not has_control:
		_cancel_hold()


func _on_hold_timeout() -> void:
	if _can_start_return():
		CheckpointManager.respawn_at_required_checkpoint()
	hold_ended.emit()


func _cancel_hold() -> void:
	if _hold_timer != null and not _hold_timer.is_stopped():
		_hold_timer.stop()
		hold_ended.emit()
