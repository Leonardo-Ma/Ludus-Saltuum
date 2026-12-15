class_name PlaygroundSelector
extends CanvasLayer

## Presents fixture controls over production menus and gameplay

signal scenario_requested(index: int)
signal reset_requested

const PAUSE_SOURCE: String = "playground_selector"
const ROUTE_INDEX: int = -1

@export var fixture_buttons: Array[Button]

var _previous_focus: Control
var _open: bool = false

@onready var _panel: Control = %Panel
@onready var _route: Button = %Route
@onready var _reset: Button = %Reset
@onready var _close: Button = %Close


func _ready() -> void:
	for index: int in range(fixture_buttons.size()):
		fixture_buttons[index].pressed.connect(scenario_requested.emit.bind(index))
	_route.pressed.connect(scenario_requested.emit.bind(ROUTE_INDEX))
	_reset.pressed.connect(reset_requested.emit)
	_close.pressed.connect(present.bind(false))


#region Shortcuts
func _input(event: InputEvent) -> void:
	if _is_selector_shortcut(event) or (_open and event.is_action_pressed(&"ui_cancel")):
		get_viewport().set_input_as_handled()
		present(not _open)
	elif _open and (event.is_action(&"pause") or event.is_action_pressed(&"debug_chunk_history")):
		get_viewport().set_input_as_handled()


func _is_selector_shortcut(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.pressed and not event.echo and event.physical_keycode == KEY_F2
	if event is InputEventJoypadButton:
		return event.pressed and event.button_index == JOY_BUTTON_BACK
	return false
#endregion


#region Presentation
func present(open: bool) -> void:
	if _open == open:
		return
	if open and (ApplicationStateManager.is_in_overlay_menu() or UIManager.is_text_keyboard_open()):
		return
	_open = open
	_panel.visible = open
	if open:
		_previous_focus = get_viewport().gui_get_focus_owner()
		PauseManager.request_pause(PAUSE_SOURCE)
		MouseModeManager.request_mode(MouseModeManager.Source.DEBUG, Input.MOUSE_MODE_VISIBLE, PAUSE_SOURCE)
		fixture_buttons[0].grab_focus()
	else:
		_release_control()
		if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
			_previous_focus.grab_focus()


func _release_control() -> void:
	PauseManager.release_pause(PAUSE_SOURCE)
	MouseModeManager.release(MouseModeManager.Source.DEBUG, PAUSE_SOURCE)


func _exit_tree() -> void:
	if _open:
		_release_control()
#endregion
