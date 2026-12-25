extends ProjectTest

## Verifies switch ordering, controller disconnects, and device presentation in HUD and Settings
## Verifies that mouse buttons reach combat only after GUI dispatch

const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const TEST_JOYPAD: int = 15
const OTHER_JOYPAD: int = 14


func run_tests() -> void:
	assert(
		ProjectSettings.get_setting_with_override("display/window/subwindows/embed_subwindows"),
		"Enable Embed Subwindows in Project Settings to keep gamepad input within open dropdowns in " + name,
	)
	_test_physical_gamepads_ignored()
	var keyboard_was_navigating: bool = InputDeviceManager._keyboard_navigating
	await _test_detection()
	await _test_disconnect_pause()
	InputDeviceManager._keyboard_navigating = keyboard_was_navigating
	_test_mouse_input_dispatch()
	print("Input device detection test completed")


## Vibration shares engine guard with physical buttons and sticks, so it shows guard state without real gamepad
func _test_physical_gamepads_ignored() -> void:
	Input.start_joy_vibration(TEST_JOYPAD, 0.5, 0.5, 0.1)
	var is_ignored: bool = Input.get_joy_vibration_strength(TEST_JOYPAD).is_zero_approx()
	Input.stop_joy_vibration(TEST_JOYPAD)
	assert(is_ignored, "Physical gamepads can reach suites, isolated profile did not block them in " + name)


func _test_ui() -> void:
	var logical_key: InputEventKey = InputEventKey.new()
	logical_key.keycode = KEY_Z
	InputMap.action_add_event(InputActions.JUMP, logical_key)

	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var hud: HUDView = ui.get_node(^"%HUD")
	var jump: PromptIcon = hud.get_node(^"%JumpInstructions/PromptsPanel/JumpKey")
	var playstation_icon: Texture2D = PlaystationMap.new().get_button_icon(JOY_BUTTON_A)
	assert(jump.texture == playstation_icon, "New HUD did not show PlayStation glyph in " + name)

	var menus: MenusView = ui.get_node(^"%Menus")
	var settings: MenuScreen = menus.get_node(^"%SettingsMenu")
	var tab: SettingsTabButton = settings.get_node(^"RootContainer/SettingsContainer/TabMarginContainer/TabContainer/KeyBindingsTab")
	var panel: KeyBindingsPanel = tab.panel
	var row: RebindingRow = panel._rows[InputActions.JUMP]
	var binding_button: Button = row.get_node(^"%PrimaryButton")
	var secondary_button: Button = row.get_node(^"%SecondaryButton")
	var reset_button: Button = row.get_node(^"%ResetButton")
	ApplicationStateManager.request_open_menu(ApplicationStateManager.GameState.SETTINGS)
	assert(
		binding_button.is_visible_in_tree() and binding_button.icon == playstation_icon,
		"Settings opened with incorrect controller glyph in " + name,
	)
	assert(secondary_button.icon == null, "Gamepad bindings showed keyboard glyph in " + name)
	assert(tab.get_active_section() == SettingsManager.SettingsSection.GAMEPAD_BINDINGS, "Reset would not target visible gamepad bindings in " + name)
	binding_button.pressed.emit()
	assert(binding_button.disabled and secondary_button.disabled and reset_button.disabled, "Rebinding did not start in " + name)
	ApplicationStateManager.request_close_menu()
	assert(
		not binding_button.disabled and not secondary_button.disabled and not reset_button.disabled,
		"Hidden settings retained rebinding capture in " + name,
	)
	await get_tree().process_frame
	ui.free()
	InputMap.action_erase_event(InputActions.JUMP, logical_key)


func _test_detection() -> void:
	Input.joy_connection_changed.emit(TEST_JOYPAD, true)
	InputDeviceManager._connected_gamepads[TEST_JOYPAD] = InputDeviceManager.Device.GAMEPAD_PLAYSTATION
	Input.joy_connection_changed.emit(OTHER_JOYPAD, true)
	_press_gamepad_button(TEST_JOYPAD)
	_send_key(true)
	_send_key(false)
	await get_tree().process_frame
	assert(
		InputDeviceManager.active_device == InputDeviceManager.Device.KEYBOARD_MOUSE,
		"Earlier queued gamepad input overrode newer keyboard input in " + name,
	)

	_send_key(true)
	_press_gamepad_button(TEST_JOYPAD)
	_send_key(true, true)
	_send_key(false)
	InputDeviceManager._input(InputEventMouseMotion.new())
	await get_tree().process_frame
	assert(
		InputDeviceManager.active_device == InputDeviceManager.Device.GAMEPAD_PLAYSTATION,
		"Gamepad did not take over by next frame after incidental events in " + name,
	)
	await _test_ui()

	_press_gamepad_button(OTHER_JOYPAD)
	Input.joy_connection_changed.emit(OTHER_JOYPAD, false)
	await get_tree().process_frame
	assert(
		InputDeviceManager.active_device == InputDeviceManager.Device.GAMEPAD_PLAYSTATION,
		"Disconnected pending gamepad displaced connected device in " + name,
	)

	Input.joy_connection_changed.emit(OTHER_JOYPAD, true)
	Input.joy_connection_changed.emit(TEST_JOYPAD, false)
	assert(InputDeviceManager.active_device == InputDeviceManager.Device.KEYBOARD_MOUSE, "Active device stayed on unplugged controller in " + name)

	_press_gamepad_button(OTHER_JOYPAD)
	Input.joy_connection_changed.emit(OTHER_JOYPAD, false)
	await get_tree().process_frame
	assert(InputDeviceManager.active_device == InputDeviceManager.Device.KEYBOARD_MOUSE, "Queued detection restored disconnected device in " + name)


func _test_disconnect_pause() -> void:
	var was_paused: bool = get_tree().paused
	ApplicationStateManager.request_play_from_save()
	Input.joy_connection_changed.emit(TEST_JOYPAD, true)
	Input.joy_connection_changed.emit(OTHER_JOYPAD, true)
	Input.joy_connection_changed.emit(OTHER_JOYPAD, false)
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PLAYING), "Unused gamepad paused keyboard play in " + name)

	_press_gamepad_button(TEST_JOYPAD)
	await get_tree().process_frame
	Input.joy_connection_changed.emit(TEST_JOYPAD, false)
	assert(ApplicationStateManager.is_in_state(ApplicationStateManager.GameState.PAUSED), "Losing active gamepad did not pause in " + name)
	ApplicationStateManager.request_main_menu()
	if not was_paused:
		release_main_menu_pause()


func _send_key(pressed: bool, echo: bool = false) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = KEY_Z
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _press_gamepad_button(device_id: int) -> void:
	_send_gamepad_button(device_id, true)
	_send_gamepad_button(device_id, false)


func _send_gamepad_button(device_id: int, pressed: bool) -> void:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.device = device_id
	event.button_index = JOY_BUTTON_RIGHT_STICK
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _test_mouse_input_dispatch() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(64, 64)
	viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(viewport)

	var panel: Panel = Panel.new()
	panel.size = Vector2(viewport.size)
	viewport.add_child(panel)

	var controller: InputController = InputController.new()
	var actions: Array[StringName] = []
	controller.attack_pressed.connect(
		func() -> void:
			actions.append(&"attack"),
	)
	controller.guard_pressed.connect(
		func() -> void:
			actions.append(&"guard"),
	)
	controller.guard_released.connect(
		func() -> void:
			actions.append(&"guard_released"),
	)
	viewport.add_child(controller)

	viewport.notify_mouse_entered()
	_send_mouse_button(viewport, MOUSE_BUTTON_LEFT, true)
	_send_mouse_button(viewport, MOUSE_BUTTON_LEFT, false)
	_send_mouse_button(viewport, MOUSE_BUTTON_RIGHT, true)
	_send_mouse_button(viewport, MOUSE_BUTTON_RIGHT, false)
	assert(actions == [&"guard_released"], "Unfocused GUI leaked a combat press or swallowed guard release in " + name)

	panel.hide()
	_send_mouse_button(viewport, MOUSE_BUTTON_LEFT, true)
	_send_mouse_button(viewport, MOUSE_BUTTON_LEFT, false)
	_send_mouse_button(viewport, MOUSE_BUTTON_RIGHT, true)
	_send_mouse_button(viewport, MOUSE_BUTTON_RIGHT, false)
	assert(actions == [&"guard_released", &"attack", &"guard", &"guard_released"], "Gameplay missed a mouse action in " + name)
	viewport.free()


func _send_mouse_button(viewport: SubViewport, button: MouseButton, pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = Vector2(16.0, 16.0)
	viewport.push_input(event, true)
