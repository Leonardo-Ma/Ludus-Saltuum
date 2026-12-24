class_name InputBindingCodec

## Closed set of inputs players can bind, converted to and from names stored in settings file [br]
## Pause button is absent because it cancels rebinding

enum Scheme {
	KEYBOARD_MOUSE = 0,
	GAMEPAD = 1,
}

## Inputs one action can hold per scheme, each rebindable on its own
const BINDING_SLOTS: int = 2

## Captured events carry their own device ID and would bind to that device only
const _ALL_DEVICES: int = -1

# Names are the file's public format, renaming one drops that binding for players
const _MOUSE_BUTTONS: Dictionary[String, MouseButton] = {
	"Mouse Left": MOUSE_BUTTON_LEFT,
	"Mouse Right": MOUSE_BUTTON_RIGHT,
	"Mouse Middle": MOUSE_BUTTON_MIDDLE,
	"Mouse Wheel Up": MOUSE_BUTTON_WHEEL_UP,
	"Mouse Wheel Down": MOUSE_BUTTON_WHEEL_DOWN,
}
const _GAMEPAD_BUTTONS: Dictionary[String, JoyButton] = {
	"A": JOY_BUTTON_A,
	"B": JOY_BUTTON_B,
	"X": JOY_BUTTON_X,
	"Y": JOY_BUTTON_Y,
	"Left Shoulder": JOY_BUTTON_LEFT_SHOULDER,
	"Right Shoulder": JOY_BUTTON_RIGHT_SHOULDER,
	"Left Stick Press": JOY_BUTTON_LEFT_STICK,
	"Right Stick Press": JOY_BUTTON_RIGHT_STICK,
	"Back": JOY_BUTTON_BACK,
	"D-pad Up": JOY_BUTTON_DPAD_UP,
	"D-pad Down": JOY_BUTTON_DPAD_DOWN,
	"D-pad Left": JOY_BUTTON_DPAD_LEFT,
	"D-pad Right": JOY_BUTTON_DPAD_RIGHT,
}
const _GAMEPAD_NEGATIVE_AXES: Dictionary[String, JoyAxis] = {
	"Left Stick Left": JOY_AXIS_LEFT_X,
	"Left Stick Up": JOY_AXIS_LEFT_Y,
	"Right Stick Left": JOY_AXIS_RIGHT_X,
	"Right Stick Up": JOY_AXIS_RIGHT_Y,
}
const _GAMEPAD_POSITIVE_AXES: Dictionary[String, JoyAxis] = {
	"Left Stick Right": JOY_AXIS_LEFT_X,
	"Left Stick Down": JOY_AXIS_LEFT_Y,
	"Right Stick Right": JOY_AXIS_RIGHT_X,
	"Right Stick Down": JOY_AXIS_RIGHT_Y,
	"Left Trigger": JOY_AXIS_TRIGGER_LEFT,
	"Right Trigger": JOY_AXIS_TRIGGER_RIGHT,
}


static func get_scheme(event: InputEvent) -> Scheme:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return Scheme.GAMEPAD
	return Scheme.KEYBOARD_MOUSE


## Returns empty text when [param event] can't be bound
static func encode(event: InputEvent) -> String:
	if event is InputEventKey:
		return _encode_key(event.physical_keycode)
	if event is InputEventMouseButton:
		return _find_name(_MOUSE_BUTTONS, event.button_index)
	if event is InputEventJoypadButton:
		return _find_name(_GAMEPAD_BUTTONS, event.button_index)
	if event is InputEventJoypadMotion:
		return _find_name(_GAMEPAD_NEGATIVE_AXES if event.axis_value < 0.0 else _GAMEPAD_POSITIVE_AXES, event.axis)
	return ""


## Returns null when [param input_name] isn't a bindable input of [param scheme]
static func decode(input_name: String, scheme: Scheme) -> InputEvent:
	var event: InputEvent = _decode_gamepad(input_name) if scheme == Scheme.GAMEPAD else _decode_keyboard_mouse(input_name)
	if event != null:
		event.device = _ALL_DEVICES
	return event


## Keys without a readable name would be rejected on next read
static func _encode_key(physical_key: Key) -> String:
	if physical_key == KEY_NONE:
		return ""
	var key_name: String = OS.get_keycode_string(physical_key)
	return key_name if OS.find_keycode_from_string(key_name) == physical_key else ""


static func _find_name(inputs: Dictionary, input: int) -> String:
	var input_name: Variant = inputs.find_key(input)
	return input_name if input_name != null else ""


static func _decode_keyboard_mouse(input_name: String) -> InputEvent:
	if _MOUSE_BUTTONS.has(input_name):
		var mouse_event: InputEventMouseButton = InputEventMouseButton.new()
		mouse_event.button_index = _MOUSE_BUTTONS[input_name]
		return mouse_event

	var physical_key: Key = OS.find_keycode_from_string(input_name)
	if physical_key == KEY_NONE:
		return null
	var key_event: InputEventKey = InputEventKey.new()
	key_event.physical_keycode = physical_key
	return key_event


static func _decode_gamepad(input_name: String) -> InputEvent:
	if _GAMEPAD_BUTTONS.has(input_name):
		var button_event: InputEventJoypadButton = InputEventJoypadButton.new()
		button_event.button_index = _GAMEPAD_BUTTONS[input_name]
		return button_event
	if _GAMEPAD_NEGATIVE_AXES.has(input_name):
		return _create_axis_event(_GAMEPAD_NEGATIVE_AXES[input_name], -1.0)
	if _GAMEPAD_POSITIVE_AXES.has(input_name):
		return _create_axis_event(_GAMEPAD_POSITIVE_AXES[input_name], 1.0)
	return null


static func _create_axis_event(axis: JoyAxis, axis_value: float) -> InputEventJoypadMotion:
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = axis_value
	return event
