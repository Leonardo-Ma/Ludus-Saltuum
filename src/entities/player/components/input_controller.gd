@icon("uid://bcle4jlufep4u") # joystick.png
class_name InputController extends Node

## Player related inputs. Specific UI input is handled in respective feature

signal attack_pressed
signal interact_pressed
signal guard_pressed
signal guard_released


func set_gameplay_input_enabled(enabled: bool) -> void:
	set_process_input(enabled)
	set_process_unhandled_input(enabled)


func _is_ui_interacting() -> bool:
	return get_viewport().gui_get_focus_owner() != null


# Guard release needs to reach combat even when UI handles the event
func _input(event: InputEvent) -> void:
	if event.is_action_released(InputActions.GUARD):
		guard_released.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton and _is_ui_interacting():
		return
	var is_guard_press: bool = event.is_action_pressed(InputActions.GUARD)
	if is_guard_press or event.is_action_pressed(InputActions.ATTACK):
		MouseModeManager.capture_from_click(event)
		if is_guard_press:
			guard_pressed.emit()
		else:
			attack_pressed.emit()
		get_viewport().set_input_as_handled()
	elif Input.is_action_just_pressed_by_event(InputActions.INTERACT, event):
		interact_pressed.emit()
