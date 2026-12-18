class_name TextKeyboardTrigger
extends Node

## Opens a text field's on-screen keyboard on activation

signal keyboard_opened

@export var field: Control
@export var placement_anchor: Control

var _enter_opens_keyboard: bool = true


func _ready() -> void:
	if not is_instance_valid(field):
		return

	field.gui_input.connect(_on_field_gui_input)
	field.focus_exited.connect(_on_field_focus_exited)


## Requests the keyboard without submitting the field
func open_keyboard() -> bool:
	if not UIManager.open_text_keyboard(field, placement_anchor):
		return false
	_enter_opens_keyboard = false
	keyboard_opened.emit()
	return true


func _on_field_gui_input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.is_action_pressed(InputActions.UI_ACCEPT, false, true):
		if open_keyboard():
			field.accept_event()
	elif event is InputEventKey and event.is_pressed():
		if _enter_opens_keyboard and event.is_action_pressed(InputActions.UI_TEXT_SUBMIT, false, true) and _can_begin_keyboard_editing():
			if open_keyboard():
				field.accept_event()
		elif event.unicode >= 32:
			_enter_opens_keyboard = false
	elif event is InputEventMouseButton and event.is_pressed():
		_enter_opens_keyboard = false


func _can_begin_keyboard_editing() -> bool:
	if field is LineEdit:
		return field.editable and not field.is_editing() and not field.has_ime_text()
	if field is TextEdit:
		return field.editable and not field.has_ime_text()
	return false


func _on_field_focus_exited() -> void:
	_enter_opens_keyboard = true
