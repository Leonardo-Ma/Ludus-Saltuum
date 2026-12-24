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
const _KEYBOARD_MOUSE_ID: int = -1

var active_device: Device = Device.KEYBOARD_MOUSE
var _active_device_id: int = _KEYBOARD_MOUSE_ID
var _pending_device_id: int = _KEYBOARD_MOUSE_ID
var _device_switch_queued: bool = false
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
	if _pending_device_id == device_id:
		_pending_device_id = _active_device_id if _active_device_id != device_id else _KEYBOARD_MOUSE_ID
	if _active_device_id == device_id:
		_set_active_device(_pending_device_id)
		ApplicationStateManager.request_pause_if_playing()

	push_warning("Gamepad %d disconnected" % device_id)


func _input(event: InputEvent) -> void:
	var device_id: int = _KEYBOARD_MOUSE_ID
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if event is InputEventJoypadMotion and absf(event.axis_value) < AXIS_DEAD_ZONE:
			return
		if event is InputEventJoypadButton and not event.is_pressed():
			return
		device_id = event.device
		if not _connected_gamepads.has(device_id):
			# First input can arrive before the deferred connection signal
			if not Input.get_connected_joypads().has(device_id):
				return
			_connected_gamepads[device_id] = _get_gamepad_device_type(device_id)
	elif event is InputEventKey:
		if not event.is_pressed() or event.is_echo():
			return
		_keyboard_navigating = true
	elif event is InputEventMouseButton or event is InputEventMouseMotion:
		if event is InputEventMouseButton and not event.is_pressed():
			return
		if event is InputEventMouseMotion and event.relative.is_zero_approx():
			return
		_keyboard_navigating = false
	else:
		return

	_pending_device_id = device_id
	if _pending_device_id == _active_device_id or _device_switch_queued:
		return

	_device_switch_queued = true
	# Apply only latest input after dispatch, without delaying UI focus and prompts
	_apply_device_switch.call_deferred()


func _apply_device_switch() -> void:
	_device_switch_queued = false
	_set_active_device(_pending_device_id)


func is_gamepad_active() -> bool:
	return active_device != Device.KEYBOARD_MOUSE


func get_active_scheme() -> InputBindingCodec.Scheme:
	return InputBindingCodec.Scheme.GAMEPAD if is_gamepad_active() else InputBindingCodec.Scheme.KEYBOARD_MOUSE


## Joypad device ID for per-device APIs (vibration...), -1 while keyboard/mouse active
func get_active_gamepad_id() -> int:
	return _active_device_id if is_gamepad_active() else _KEYBOARD_MOUSE_ID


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


func _set_active_device(device_id: int) -> void:
	_active_device_id = device_id
	var device: Device = _connected_gamepads.get(device_id, Device.KEYBOARD_MOUSE)
	if device == active_device:
		return

	active_device = device
	_apply_mouse_mode()
	device_changed.emit(active_device)
	print_debug("Device input changed to ", Device.keys()[active_device])


func _apply_mouse_mode() -> void:
	if active_device != Device.KEYBOARD_MOUSE:
		MouseModeManager.request_mode(MouseModeManager.Source.DEVICE, Input.MOUSE_MODE_HIDDEN, self)
	else:
		MouseModeManager.release(MouseModeManager.Source.DEVICE, self)
