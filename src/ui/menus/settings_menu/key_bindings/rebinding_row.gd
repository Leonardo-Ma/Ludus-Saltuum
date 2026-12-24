class_name RebindingRow
extends PanelContainer

## Icon row action label | one button per binding slot of active input scheme | per-row reset

signal rebind_requested(action: StringName, slot: int)
signal reset_requested(action: StringName)

const _ACTION_ICON_SCENE: PackedScene = preload("uid://bnp3oyipkidl1") # action_icon.tscn

var _action: StringName = &""
var _pulse_tween: Tween

@onready var _actions_icons_container: HBoxContainer = %ActionsIconsContainer
## In slot order, see [constant InputBindingCodec.BINDING_SLOTS]
@onready var _slot_buttons: Array[Button] = [%PrimaryButton, %SecondaryButton]
@onready var _reset_button: Button = %ResetButton

var _gamepad_icon_map: GamepadIconMap = GamepadIconMap.new()


func setup(action: StringName) -> void:
	for action_icon: CompressedTexture2D in InputBindingManager.REBINDABLE_ACTIONS[action]:
		var new_icon_scene: TextureRect = _ACTION_ICON_SCENE.instantiate()
		new_icon_scene.texture = action_icon

		_actions_icons_container.add_child(new_icon_scene)

	_action = action
	for slot: int in _slot_buttons.size():
		_slot_buttons[slot].pressed.connect(
			func() -> void:
				rebind_requested.emit(_action, slot),
		)
	_reset_button.pressed.connect(
		func() -> void:
			reset_requested.emit(_action),
	)
	_gamepad_icon_map.map_changed.connect(_refresh_icons)
	InputBindingManager.binding_changed.connect(_on_binding_changed)
	InputDeviceManager.device_changed.connect(_on_device_changed)
	_on_device_changed(InputDeviceManager.active_device)


## Exposes actions that reveal this row when focused
func get_focus_controls() -> Array[Control]:
	var controls: Array[Control] = []
	controls.assign(_slot_buttons)
	controls.append(_reset_button)
	return controls


## Pulses button of [param slot] while whole row is locked
func start_listening(slot: int) -> void:
	_set_buttons_disabled(true)
	var button: Button = _slot_buttons[slot]
	_pulse_tween = create_tween().set_loops()
	_pulse_tween.tween_property(button, "modulate", Color(0.4, 0.8, 1.0, 1.0), 0.5)
	_pulse_tween.tween_property(button, "modulate", Color.WHITE, 0.5)


## Pulse color is left on button until next [method set_conflict]
func stop_listening() -> void:
	_set_buttons_disabled(false)
	if _pulse_tween != null:
		_pulse_tween.kill()


## Called by KeyBindingsPanel after any rebind or capture
func set_conflict(slot: int, has_conflict: bool) -> void:
	_slot_buttons[slot].modulate = Color.RED if has_conflict else Color.WHITE


func _set_buttons_disabled(disabled: bool) -> void:
	for button: Button in _slot_buttons:
		button.disabled = disabled
	_reset_button.disabled = disabled


func _on_binding_changed(action: StringName) -> void:
	if action == _action:
		_refresh_icons()


## Icon map emits map_changed for every device, keyboard and mouse included
func _on_device_changed(device: InputDeviceManager.Device) -> void:
	_gamepad_icon_map.set_device(device)


func _refresh_icons() -> void:
	var events: Array[InputEvent] = InputBindingManager.get_events(_action, InputDeviceManager.get_active_scheme())
	for slot: int in _slot_buttons.size():
		_slot_buttons[slot].icon = _get_event_icon(events[slot]) if slot < events.size() else null


func _get_event_icon(event: InputEvent) -> Texture2D:
	if event is InputEventKey:
		return KeyboardIconMap.get_key_event_icon(event)
	if event is InputEventMouseButton:
		return KeyboardIconMap.get_mouse_icon(event.button_index)
	return _gamepad_icon_map.get_icon_for_event(event)
