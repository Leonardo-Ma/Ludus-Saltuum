extends ProjectTest

## Verifies input capture of key bindings panel for keyboard, mouse and gamepad

const _PANEL_SCENE: PackedScene = preload("uid://2hl38t107acd") # key_bindings_panel.tscn
const _DASH: SkillDefinition = preload("uid://dq338q84ai7to") # dash.tres
const _TEST_ACTION: StringName = InputActions.JUMP
const _TEST_JOYPAD: int = 15
const _KEYBOARD_MOUSE_ID: int = -1

var _viewport: SubViewport
var _panel: KeyBindingsPanel
var _button: Button
var _secondary_button: Button


func run_tests() -> void:
	var key_overrides: Dictionary[StringName, Array] = SettingsManager.settings.key_bindings.overrides.duplicate()
	var gamepad_overrides: Dictionary[StringName, Array] = SettingsManager.settings.gamepad_bindings.overrides.duplicate()
	var previous_device: int = InputDeviceManager._active_device_id
	InputDeviceManager._connected_gamepads[_TEST_JOYPAD] = InputDeviceManager.Device.GAMEPAD_XBOX
	InputBindingManager.reset_all()
	_create_panel()

	_test_bindings_follow_device()
	_test_gamepad_button_binds_on_release()
	_test_gamepad_stick_binds_after_returning_to_center()
	_test_pause_cancels()
	_test_other_device_is_ignored()
	_test_device_change_cancels()
	_test_keyboard_and_mouse()
	_test_slots_rebind_independently()
	_test_skill_rows_follow_unlocks()

	_viewport.free()
	InputDeviceManager._set_active_device(previous_device)
	InputDeviceManager._connected_gamepads.erase(_TEST_JOYPAD)
	SettingsManager.settings.key_bindings.overrides.assign(key_overrides)
	SettingsManager.settings.gamepad_bindings.overrides.assign(gamepad_overrides)
	SettingsManager.apply_key_bindings()
	SettingsManager.save()
	print("Key bindings panel test completed.")


func _create_panel() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(800, 600)
	_viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_viewport)
	_panel = _PANEL_SCENE.instantiate()
	_viewport.add_child(_panel)
	var row: RebindingRow = _panel._rows[_TEST_ACTION]
	_button = row.get_node(^"%PrimaryButton")
	_secondary_button = row.get_node(^"%SecondaryButton")


func _test_bindings_follow_device() -> void:
	InputDeviceManager._set_active_device(_KEYBOARD_MOUSE_ID)
	assert(_button.icon == KeyboardIconMap.get_keyboard_icon(KEY_SPACE), "Keyboard binding not shown for keyboard in " + name)
	assert(_secondary_button.icon == null, "Empty slot shows an icon in " + name)
	InputDeviceManager._set_active_device(_TEST_JOYPAD)
	assert(_button.icon == XboxMap.new().get_button_icon(JOY_BUTTON_A), "Gamepad binding not shown for gamepad in " + name)


## Real accept press opens capture, D-pad would also move focus and B would also close menu
func _test_gamepad_button_binds_on_release() -> void:
	InputDeviceManager._set_active_device(_TEST_JOYPAD)
	for button: JoyButton in [JOY_BUTTON_B, JOY_BUTTON_DPAD_DOWN]:
		_button.grab_focus()
		_send_button(JOY_BUTTON_A, true)
		_send_button(JOY_BUTTON_A, false)
		assert(_button.disabled, "Accept did not start capture in " + name)

		_send_button(button, true)
		assert(_viewport.is_input_handled(), "Captured press reached menu in " + name)
		assert(_button.disabled, "Input bound before release in " + name)
		_send_button(button, false)
		assert(_viewport.is_input_handled(), "Captured release reached menu in " + name)
		assert(not _button.disabled, "Capture did not end on release in " + name)
		assert(
			_get_binding(InputBindingCodec.Scheme.GAMEPAD) == InputBindingCodec.encode(_create_button(button, true)),
			"Wrong gamepad button bound in " + name,
		)
		assert(_viewport.gui_get_focus_owner() == _button, "Captured input moved focus in " + name)


func _test_gamepad_stick_binds_after_returning_to_center() -> void:
	InputDeviceManager._set_active_device(_TEST_JOYPAD)
	_button.pressed.emit()
	_send_axis(JOY_AXIS_RIGHT_X, 0.2)
	_send_axis(JOY_AXIS_RIGHT_X, -0.7)
	_send_axis(JOY_AXIS_RIGHT_Y, 0.6)
	_send_axis(JOY_AXIS_RIGHT_X, -1.0)
	_send_axis(JOY_AXIS_RIGHT_Y, 0.1)
	assert(_button.disabled, "Stick bound before returning to center in " + name)
	_send_axis(JOY_AXIS_RIGHT_X, -0.1)
	assert(_get_binding(InputBindingCodec.Scheme.GAMEPAD) == "Right Stick Left", "First pushed direction not bound in " + name)

	_button.pressed.emit()
	_send_axis(JOY_AXIS_TRIGGER_RIGHT, 0.9)
	_send_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	assert(_get_binding(InputBindingCodec.Scheme.GAMEPAD) == "Right Trigger", "Trigger not bound in " + name)


func _test_pause_cancels() -> void:
	InputDeviceManager._set_active_device(_TEST_JOYPAD)
	var binding: String = _get_binding(InputBindingCodec.Scheme.GAMEPAD)
	_button.pressed.emit()
	_send_button(JOY_BUTTON_START, true)
	assert(_viewport.is_input_handled() and not _button.disabled, "Start did not cancel capture in " + name)
	_button.pressed.emit()
	_send_key(KEY_ESCAPE, true)
	assert(_viewport.is_input_handled() and not _button.disabled, "Escape did not cancel gamepad capture in " + name)
	assert(_get_binding(InputBindingCodec.Scheme.GAMEPAD) == binding, "Cancelled capture changed binding in " + name)


func _test_other_device_is_ignored() -> void:
	InputDeviceManager._set_active_device(_TEST_JOYPAD)
	var key_binding: String = _get_binding(InputBindingCodec.Scheme.KEYBOARD_MOUSE)
	_button.pressed.emit()
	_send_key(KEY_Y, true)
	_send_key(KEY_Y, false)
	assert(_button.disabled, "Keyboard input ended gamepad capture in " + name)
	assert(_get_binding(InputBindingCodec.Scheme.KEYBOARD_MOUSE) == key_binding, "Gamepad capture bound keyboard input in " + name)
	_send_button(JOY_BUTTON_START, true)


func _test_device_change_cancels() -> void:
	InputDeviceManager._set_active_device(_TEST_JOYPAD)
	_button.pressed.emit()
	InputDeviceManager._set_active_device(_KEYBOARD_MOUSE_ID)
	assert(not _button.disabled, "Device change kept capture running in " + name)


func _test_keyboard_and_mouse() -> void:
	InputDeviceManager._set_active_device(_KEYBOARD_MOUSE_ID)
	_button.pressed.emit()
	_send_key(KEY_Y, true)
	_send_key(KEY_Y, true, true)
	_send_key(KEY_Y, false)
	assert(_get_binding(InputBindingCodec.Scheme.KEYBOARD_MOUSE) == "Y", "Key not bound in " + name)

	_button.pressed.emit()
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true)
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false)
	assert(_get_binding(InputBindingCodec.Scheme.KEYBOARD_MOUSE) == "Mouse Right", "Mouse button not bound in " + name)
	assert(_button.modulate == Color.RED, "Mouse button shared with guard not marked in " + name)


func _test_slots_rebind_independently() -> void:
	InputBindingManager.reset_all()
	InputDeviceManager._set_active_device(_KEYBOARD_MOUSE_ID)
	_secondary_button.pressed.emit()
	assert(_button.disabled and _secondary_button.disabled, "Row stayed editable during capture in " + name)
	_send_mouse_button(MOUSE_BUTTON_RIGHT, true)
	_send_mouse_button(MOUSE_BUTTON_RIGHT, false)
	assert(_button.icon == KeyboardIconMap.get_keyboard_icon(KEY_SPACE), "Second slot capture replaced first slot in " + name)
	assert(_secondary_button.icon == KeyboardIconMap.get_mouse_icon(MOUSE_BUTTON_RIGHT), "Second slot capture not shown in " + name)
	assert(_button.modulate == Color.WHITE and _secondary_button.modulate == Color.RED, "Conflict not limited to its slot in " + name)
	InputBindingManager.reset_all()


## Locked skill rows are hidden and never mark a visible row as shared
func _test_skill_rows_follow_unlocks() -> void:
	InputDeviceManager._set_active_device(_TEST_JOYPAD)
	var dash_row: RebindingRow = _panel._rows[InputActions.DASH]
	var fireball_row: RebindingRow = _panel._rows[InputActions.FIREBALL]
	assert(not dash_row.visible and not fireball_row.visible, "Skill rows shown without player in " + name)
	InputBindingManager.rebind(_TEST_ACTION, InputBindingManager.get_events(InputActions.DASH, InputBindingCodec.Scheme.GAMEPAD)[0], 0)
	assert(_button.modulate == Color.WHITE, "Hidden skill row marked visible one as shared in " + name)

	var skills: SkillsController = SkillsController.new()
	_panel.bind_skills(skills)
	assert(not dash_row.visible, "Locked skill row shown in " + name)
	skills._skills[_DASH] = null
	skills.skill_unlocked.emit(_DASH)
	assert(dash_row.visible and not fireball_row.visible, "Unlock did not show only its own row in " + name)
	assert(_button.modulate == Color.RED, "Input shared with unlocked skill not marked in " + name)

	skills._skills.clear()
	skills.resetted_skills.emit()
	assert(not dash_row.visible, "Skill reset kept row in " + name)
	assert(_panel._rows[_TEST_ACTION].visible, "Jump row hidden with skills in " + name)
	_panel.bind_skills(null)
	assert(not skills.skill_unlocked.has_connections(), "Unbound panel kept listening to skills in " + name)
	skills.free()


func _get_binding(scheme: InputBindingCodec.Scheme) -> String:
	var events: Array[InputEvent] = InputBindingManager.get_events(_TEST_ACTION, scheme)
	assert(events.size() == 1, "Expected single binding in " + name)
	return InputBindingCodec.encode(events[0])


func _create_button(button: JoyButton, pressed: bool) -> InputEventJoypadButton:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.device = _TEST_JOYPAD
	event.button_index = button
	event.pressed = pressed
	return event


func _send_button(button: JoyButton, pressed: bool) -> void:
	_viewport.push_input(_create_button(button, pressed), true)


func _send_axis(axis: JoyAxis, axis_value: float) -> void:
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.device = _TEST_JOYPAD
	event.axis = axis
	event.axis_value = axis_value
	_viewport.push_input(event, true)


func _send_key(key: Key, pressed: bool, echo: bool = false) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	event.echo = echo
	_viewport.push_input(event, true)


func _send_mouse_button(button: MouseButton, pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	_viewport.push_input(event, true)
