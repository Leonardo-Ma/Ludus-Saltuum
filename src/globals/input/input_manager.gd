extends Node

## Detects active input device and switches between keyboard/mouse and gamepad brands
## Defaults to keyboard/mouse and only switches on first gamepad input event

signal device_changed(device: Device)

enum Device {
	KEYBOARD_MOUSE = 0,
	GAMEPAD_XBOX = 1,
	GAMEPAD_PLAYSTATION = 2,
	GAMEPAD_GENERIC = 3,
}

const AXIS_DEAD_ZONE: float = 0.4
const DEVICE_SWITCH_DELAY: float = 0.2

var active_device: Device = Device.KEYBOARD_MOUSE
var _pending_device: Device = Device.KEYBOARD_MOUSE
var _switch_timer: SceneTreeTimer
var _connected_gamepads: Dictionary[int, Device] = { }
var _keyboard_navigating: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.joy_connection_changed.connect(_on_joy_connection_changed)

	for device_id: int in Input.get_connected_joypads():
		_connected_gamepads[device_id] = _get_gamepad_device_type(device_id)


func _on_joy_connection_changed(device_id: int, connected: bool) -> void:
	if connected:
		_connected_gamepads[device_id] = _get_gamepad_device_type(device_id)
		return

	_connected_gamepads.erase(device_id)

	if _connected_gamepads.is_empty() and active_device != Device.KEYBOARD_MOUSE:
		active_device = Device.KEYBOARD_MOUSE
		_apply_mouse_mode()
		device_changed.emit(active_device)
		print_debug("Last gamepad disconnected, switching to KEYBOARD_MOUSE")

	ApplicationStateManager.request_pause_if_playing()
	push_warning("Game paused due to gamepad disconnect")


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed():
		_keyboard_navigating = true
	elif event is InputEventMouseButton or event is InputEventMouseMotion:
		_keyboard_navigating = false

	var new_device: Device = active_device

	if event is InputEventJoypadButton:
		new_device = _connected_gamepads.get(event.device, Device.GAMEPAD_GENERIC)
	elif event is InputEventJoypadMotion:
		if absf(event.axis_value) < AXIS_DEAD_ZONE:
			return
		new_device = _connected_gamepads.get(event.device, Device.GAMEPAD_GENERIC)
	elif event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion:
		new_device = Device.KEYBOARD_MOUSE
	else:
		return

	if new_device == active_device:
		return

	_pending_device = new_device
	if _switch_timer != null:
		return

	_switch_timer = get_tree().create_timer(DEVICE_SWITCH_DELAY)
	_switch_timer.timeout.connect(_apply_device_switch)


func _apply_device_switch() -> void:
	_switch_timer = null

	if _pending_device == active_device:
		return

	active_device = _pending_device
	_apply_mouse_mode()
	device_changed.emit(active_device)
	print_debug("Device input changed to ", Device.keys()[active_device])


func is_gamepad_active() -> bool:
	return active_device != Device.KEYBOARD_MOUSE


## True for gamepad or after last keyboard/mouse input was a key press
func is_focus_navigation_active() -> bool:
	return is_gamepad_active() or _keyboard_navigating


func _get_gamepad_device_type(device_id: int) -> Device:
	var joy_name: String = Input.get_joy_name(device_id).to_lower()

	if "xbox" in joy_name or "xinput" in joy_name or "x360" in joy_name:
		return Device.GAMEPAD_XBOX
	if "dualsense" in joy_name or "dualshock" in joy_name or "ps3" in joy_name or "ps4" in joy_name or "ps5" in joy_name or "playstation" in joy_name:
		return Device.GAMEPAD_PLAYSTATION
	return Device.GAMEPAD_GENERIC


func _apply_mouse_mode() -> void:
	if active_device != Device.KEYBOARD_MOUSE:
		MouseModeManager.request_mode(MouseModeManager.Source.DEVICE, Input.MOUSE_MODE_HIDDEN)
	else:
		MouseModeManager.release(MouseModeManager.Source.DEVICE)
