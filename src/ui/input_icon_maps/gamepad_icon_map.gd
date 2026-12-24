class_name GamepadIconMap
extends RefCounted

## Maps gamepad input events to icon textures
## Views pass InputDeviceManager.device_changed values to swap the active map
## Emits map_changed on device change

signal map_changed

var _gamepad_map: GamepadMap = XboxMap.new()


## Returns null for unmapped events, should fall back to text
func get_icon_for_event(event: InputEvent) -> Texture2D:
	if event is InputEventJoypadButton:
		return _gamepad_map.get_button_icon(event.button_index)
	if event is InputEventJoypadMotion:
		var dir: int = 1 if event.axis_value > 0.0 else -1
		return _gamepad_map.get_axis_icon(event.axis, dir)
	return null


## Same stick icon for all of its directions, null for unmapped axis
func get_whole_axis_icon(axis: JoyAxis) -> Texture2D:
	return _gamepad_map.get_whole_axis_icon(axis)


func set_device(device: InputDeviceManager.Device) -> void:
	match device:
		InputDeviceManager.Device.GAMEPAD_PLAYSTATION:
			_gamepad_map = PlaystationMap.new()
		InputDeviceManager.Device.GAMEPAD_XBOX, InputDeviceManager.Device.GAMEPAD_GENERIC:
			_gamepad_map = XboxMap.new()
	map_changed.emit()
