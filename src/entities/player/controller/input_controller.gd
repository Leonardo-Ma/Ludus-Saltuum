@icon("uid://bcle4jlufep4u") # joystick.png
class_name InputController extends Node

## Player related inputs. Specific UI input is handled in respective feature

signal attack_pressed
signal interact_pressed
signal guard_pressed
signal guard_released

@onready var _camera: CameraController = %CamRoot


func _ready() -> void:
	assert(_camera, "CameraController missing in " + name)
	_camera.capture_mouse_requested.connect(_on_capture_mouse_requested)
	_camera.release_mouse_requested.connect(_on_release_mouse_requested)


func _on_capture_mouse_requested() -> void:
	if _is_ui_interacting() and not PauseManager.is_paused():
		print_debug(name + " failed to capture mouse")
		return

	MouseModeManager.request_mode(MouseModeManager.Source.GAMEPLAY, Input.MOUSE_MODE_CAPTURED)
	print_debug("Mouse captured by " + name)


func _on_release_mouse_requested() -> void:
	MouseModeManager.release(MouseModeManager.Source.GAMEPLAY)
	print_debug("Mouse released by " + name)


func set_gameplay_input_enabled(enabled: bool) -> void:
	set_process_input(enabled)
	set_process_unhandled_input(enabled)


func _is_ui_interacting() -> bool:
	var viewport: Viewport = get_viewport()
	var focus_owner: Control = viewport.gui_get_focus_owner()
	if focus_owner:
		return true
	return false


# This may be better as _unhandled_input but camera controller keeps overriding
func _input(event: InputEvent) -> void:
	if event.is_action_released(&"guard"):
		guard_released.emit()
		return
	if _is_ui_interacting():
		return
	if event.is_action_pressed(&"guard"):
		guard_pressed.emit()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("attack"):
		attack_pressed.emit()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not _is_ui_interacting() and Input.is_action_just_pressed_by_event(&"interact", event):
		interact_pressed.emit()
