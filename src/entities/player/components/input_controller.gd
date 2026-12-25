@icon("uid://bcle4jlufep4u") # joystick.png
class_name InputController extends Node

## Player related inputs. Specific UI input is handled in respective feature [br]
## Only reader of [Input] for player, so press that closes menu never reaches gameplay

signal attack_pressed
signal interact_pressed
signal crouch_pressed
## Emitted for pressed actions of InputBindingManager.SKILL_ACTIONS
signal skill_pressed(action: StringName)
signal guard_pressed
signal guard_released

## Waits for physics tick, floor and coyote time are known only there
var _has_jump_press: bool = false


func _notification(what: int) -> void:
	# Popups pause without changing player state
	if what == NOTIFICATION_PAUSED:
		_has_jump_press = false


func set_gameplay_input_enabled(enabled: bool) -> void:
	set_process_input(enabled)
	set_process_unhandled_input(enabled)
	if not enabled:
		_has_jump_press = false


## True once per jump press, call every physics tick so press never waits for later one
func consume_jump_press() -> bool:
	var has_press: bool = _has_jump_press
	_has_jump_press = false
	return has_press


#region Held input
## Length 0..1, x is right and y is backward
func get_move_vector() -> Vector2:
	return Input.get_vector(InputActions.MOVE_LEFT, InputActions.MOVE_RIGHT, InputActions.MOVE_FORWARD, InputActions.MOVE_BACKWARD)


## Length 0..1, x is right and y is up
func get_look_vector() -> Vector2:
	return Input.get_vector(InputActions.LOOK_LEFT, InputActions.LOOK_RIGHT, InputActions.LOOK_DOWN, InputActions.LOOK_UP)
#endregion


func _is_ui_interacting() -> bool:
	return get_viewport().gui_get_focus_owner() != null


# Guard release needs to reach combat even when UI handles the event
func _input(event: InputEvent) -> void:
	# Trigger resting below deadzone also counts as released, other input may still hold guard
	if event.is_action_released(InputActions.GUARD) and not Input.is_action_pressed(InputActions.GUARD):
		guard_released.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton and _is_ui_interacting():
		return
	if InputActions.is_just_pressed_by_event(InputActions.JUMP, event):
		_has_jump_press = true
	if InputActions.is_just_pressed_by_event(InputActions.CROUCH, event):
		crouch_pressed.emit()
	if InputActions.is_just_pressed_by_event(InputActions.INTERACT, event):
		interact_pressed.emit()
	for action: StringName in InputBindingManager.SKILL_ACTIONS:
		if InputActions.is_just_pressed_by_event(action, event):
			skill_pressed.emit(action)

	var is_guard_press: bool = InputActions.is_just_pressed_by_event(InputActions.GUARD, event)
	if is_guard_press or InputActions.is_just_pressed_by_event(InputActions.ATTACK, event):
		MouseModeManager.capture_from_click(event)
		if is_guard_press:
			guard_pressed.emit()
		else:
			attack_pressed.emit()
		get_viewport().set_input_as_handled()
