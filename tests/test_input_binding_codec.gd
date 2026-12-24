extends ProjectTest

## Verifies every bindable input keeps its identity through settings names and has an icon, game shows no text to fall back to


func run_tests() -> void:
	_test_mouse_inputs()
	_test_gamepad_buttons()
	_test_gamepad_axes()
	_test_stick_directions_have_own_icons()
	_test_unbindable_inputs()
	print("InputBindingCodec test completed.")


func _test_mouse_inputs() -> void:
	for input_name: String in InputBindingCodec._MOUSE_BUTTONS:
		var event: InputEventMouseButton = InputBindingCodec.decode(input_name, InputBindingCodec.Scheme.KEYBOARD_MOUSE)
		_check_round_trip(event, input_name, InputBindingCodec.Scheme.KEYBOARD_MOUSE)
		assert(KeyboardIconMap.get_mouse_icon(event.button_index) != null, "'%s' has no icon in %s" % [input_name, name])


func _test_gamepad_buttons() -> void:
	for input_name: String in InputBindingCodec._GAMEPAD_BUTTONS:
		var event: InputEventJoypadButton = InputBindingCodec.decode(input_name, InputBindingCodec.Scheme.GAMEPAD)
		_check_round_trip(event, input_name, InputBindingCodec.Scheme.GAMEPAD)
		for gamepad_map: GamepadMap in _get_gamepad_maps():
			assert(gamepad_map.get_button_icon(event.button_index) != null, "'%s' has no icon in %s" % [input_name, name])


func _test_gamepad_axes() -> void:
	var input_names: Array[String] = []
	input_names.append_array(InputBindingCodec._GAMEPAD_NEGATIVE_AXES.keys())
	input_names.append_array(InputBindingCodec._GAMEPAD_POSITIVE_AXES.keys())
	for input_name: String in input_names:
		var event: InputEventJoypadMotion = InputBindingCodec.decode(input_name, InputBindingCodec.Scheme.GAMEPAD)
		_check_round_trip(event, input_name, InputBindingCodec.Scheme.GAMEPAD)
		for gamepad_map: GamepadMap in _get_gamepad_maps():
			assert(gamepad_map.get_axis_icon(event.axis, int(signf(event.axis_value))) != null, "'%s' has no icon in %s" % [input_name, name])


func _test_stick_directions_have_own_icons() -> void:
	for gamepad_map: GamepadMap in _get_gamepad_maps():
		var icons: Array[Texture2D] = []
		for axis: JoyAxis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
			for direction: int in [-1, 1]:
				var icon: Texture2D = gamepad_map.get_axis_icon(axis, direction)
				assert(not icons.has(icon), "Axis %d direction %d shares its icon in %s" % [axis, direction, name])
				assert(icon != gamepad_map.get_whole_axis_icon(axis), "Axis %d direction %d shows whole stick in %s" % [axis, direction, name])
				icons.append(icon)


func _test_unbindable_inputs() -> void:
	var start: InputEventJoypadButton = InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	assert(InputBindingCodec.encode(start).is_empty(), "Start is bindable although it cancels rebinding in " + name)
	assert(InputBindingCodec.encode(InputEventKey.new()).is_empty(), "Key without physical keycode is bindable in " + name)
	assert(InputBindingCodec.encode(InputEventMouseMotion.new()).is_empty(), "Mouse motion is bindable in " + name)


func _check_round_trip(event: InputEvent, input_name: String, scheme: InputBindingCodec.Scheme) -> void:
	assert(event != null and InputBindingCodec.encode(event) == input_name, "'%s' changed through round trip in %s" % [input_name, name])
	assert(InputBindingCodec.get_scheme(event) == scheme, "'%s' decoded into other scheme in %s" % [input_name, name])
	assert(event.device == -1, "'%s' is limited to one device in %s" % [input_name, name])


func _get_gamepad_maps() -> Array[GamepadMap]:
	return [XboxMap.new(), PlaystationMap.new()]
