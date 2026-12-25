extends ProjectTest

## Verifies InputBindingManager rebind, conflict detection, reset defaults, signal, and cleanup

const _TEST_ACTION: StringName = InputActions.JUMP
const _OTHER_ACTION: StringName = InputActions.ATTACK
## Deliberately absent from InputMap
const _UNKNOWN_ACTION: StringName = &"not_an_action"
const _SKILL_CATALOGUE: SkillCatalogue = preload("uid://6ygr0ieawafb") # skill_catalogue.tres
## Names used by [InputBindingCodec], rebindable actions absent here have no gamepad default
const _DEFAULT_GAMEPAD_LAYOUT: Dictionary[StringName, Array] = {
	InputActions.MOVE_LEFT: ["Left Stick Left"],
	InputActions.MOVE_RIGHT: ["Left Stick Right"],
	InputActions.MOVE_FORWARD: ["Left Stick Up"],
	InputActions.MOVE_BACKWARD: ["Left Stick Down"],
	InputActions.LOOK_LEFT: ["Right Stick Left"],
	InputActions.LOOK_RIGHT: ["Right Stick Right"],
	InputActions.LOOK_UP: ["Right Stick Up"],
	InputActions.LOOK_DOWN: ["Right Stick Down"],
	InputActions.JUMP: ["A"],
	InputActions.DASH: ["B"],
	InputActions.ATTACK: ["X"],
	InputActions.INTERACT: ["Y"],
	InputActions.FEATHER_FALL: ["Left Shoulder"],
	InputActions.GUARD: ["Left Trigger"],
	InputActions.FIREBALL: ["Right Trigger"],
	InputActions.CROUCH: ["Left Stick Press"],
	InputActions.RETURN_TO_CHECKPOINT: ["D-pad Down"],
	InputActions.SKIP_LEVEL: ["D-pad Right"],
}

var _original_events: Array[InputEvent] = []
var _original_other_events: Array[InputEvent] = []

var _config_backup: PackedByteArray = PackedByteArray()
var _had_config_file: bool = false
var _overrides_backup: Dictionary[StringName, Array] = { }
var _gamepad_overrides_backup: Dictionary[StringName, Array] = { }
## reset_to_default replaces settings groups, originals are reassigned afterwards
var _hud_backup: HUDSettings
var _key_bindings_backup: KeyBindingsSettings
var _gamepad_bindings_backup: KeyBindingsSettings

var _binding_changed_actions: Array[StringName] = []
var _hud_changed_count: int = 0


func run_tests() -> void:
	# Snapshot the original InputMap state before any test modifies it.
	assert(InputMap.has_action(_TEST_ACTION), "InputBindingManager test: missing test action '%s'" % _TEST_ACTION)

	assert(InputMap.has_action(_OTHER_ACTION), "InputBindingManager test: missing test action '%s'" % _OTHER_ACTION)

	_original_events = InputMap.action_get_events(_TEST_ACTION).duplicate()
	_original_other_events = InputMap.action_get_events(_OTHER_ACTION).duplicate()

	# Snapshot the persisted configuration so the tests cannot permanently
	# modify the user's saved key bindings.
	_had_config_file = FileAccess.file_exists(SettingsManager.SETTINGS_PATH)
	_overrides_backup = SettingsManager.settings.key_bindings.overrides.duplicate()
	_hud_backup = SettingsManager.settings.hud
	_key_bindings_backup = SettingsManager.settings.key_bindings
	_gamepad_overrides_backup = SettingsManager.settings.gamepad_bindings.overrides.duplicate()
	_gamepad_bindings_backup = SettingsManager.settings.gamepad_bindings

	if _had_config_file:
		_config_backup = FileAccess.get_file_as_bytes(SettingsManager.SETTINGS_PATH)

	# Listen to the public signal so the test verifies the UI notification
	# contract used by the key-binding UI.
	InputBindingManager.binding_changed.connect(_on_binding_changed)

	_test_rebind_replaces_keyboard_binding_only()
	_test_has_conflict_detects_shared_keyboard_binding()
	_test_reset_action_restores_default()
	_test_binding_changed_signal()
	_test_rebind_replaces_mouse_binding()
	_test_unrelated_reset_keeps_bindings()
	_test_key_bindings_reset_clears_overrides()
	_test_non_rebindable_override_pruned()
	_test_defaults_have_no_conflicts()
	_test_default_gamepad_layout()
	_test_gamepad_rebind_keeps_keyboard()
	_test_gamepad_rebind_matches_every_device()
	_test_gamepad_axis_rebind_keeps_direction()
	_test_mouse_rebind()
	_test_conflicts_and_resets_are_per_scheme()
	_test_default_rebind_stores_nothing()
	_test_slots_rebind_independently()
	_test_same_input_in_both_slots_merges()
	_test_skill_actions_match_catalogue()

	_restore_original_bindings()

	_restore_config_file()

	if InputBindingManager.binding_changed.is_connected(_on_binding_changed):
		InputBindingManager.binding_changed.disconnect(_on_binding_changed)

	print("InputBindingManager test completed.")


func _on_binding_changed(action: StringName) -> void:
	_binding_changed_actions.append(action)


func _on_hud_settings_changed() -> void:
	_hud_changed_count += 1


func _restore_config_file() -> void:
	SettingsManager.settings.hud = _hud_backup
	SettingsManager.settings.key_bindings = _key_bindings_backup
	_key_bindings_backup.overrides.assign(_overrides_backup)
	SettingsManager.settings.gamepad_bindings = _gamepad_bindings_backup
	_gamepad_bindings_backup.overrides.assign(_gamepad_overrides_backup)
	SettingsManager.apply_hud()
	# Rebuilds every rebindable action from restored overrides, not only the two test actions
	SettingsManager.apply_key_bindings()
	if _had_config_file:
		var file: FileAccess = FileAccess.open(SettingsManager.SETTINGS_PATH, FileAccess.WRITE)

		assert(file != null, "InputBindingManager test: could not restore saved config")

		if file != null:
			file.store_buffer(_config_backup)

	elif FileAccess.file_exists(SettingsManager.SETTINGS_PATH):
		DirAccess.remove_absolute(SettingsManager.SETTINGS_PATH)


func _test_rebind_replaces_keyboard_binding_only() -> void:
	var gamepad_before: Array[InputEvent] = (
		InputMap.action_get_events(_TEST_ACTION).filter(
			func(event: InputEvent) -> bool:
				return event is InputEventJoypadButton,
		)
	)

	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y

	_binding_changed_actions.clear()

	InputBindingManager.rebind(_TEST_ACTION, new_key, 0)

	var keyboard_event: InputEventKey = _get_keyboard_event(_TEST_ACTION)

	var gamepad_after: Array[InputEvent] = (
		InputMap.action_get_events(_TEST_ACTION).filter(
			func(event: InputEvent) -> bool:
				return event is InputEventJoypadButton,
		)
	)

	assert(keyboard_event != null, "InputBindingManager: rebind did not add keyboard event")

	if keyboard_event != null:
		assert(keyboard_event.physical_keycode == KEY_Y, "InputBindingManager: rebind did not apply new keycode")

	assert(gamepad_after.size() == gamepad_before.size(), "InputBindingManager: rebind altered gamepad bindings")

	assert(_binding_changed_actions.has(_TEST_ACTION), "InputBindingManager: rebind did not emit binding_changed for '%s'" % _TEST_ACTION)

	_restore_action(_TEST_ACTION)


func _test_rebind_replaces_mouse_binding() -> void:
	var mouse_event: InputEventMouseButton = InputEventMouseButton.new()
	mouse_event.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event(_OTHER_ACTION, mouse_event)

	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y

	InputBindingManager.rebind(_OTHER_ACTION, new_key, 0)

	for event: InputEvent in InputBindingManager.get_events(_OTHER_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE):
		assert(not event is InputEventMouseButton, "InputBindingManager: rebind left mouse binding on '%s'" % _OTHER_ACTION)

	_restore_action(_OTHER_ACTION)


func _get_keyboard_event(action: StringName) -> InputEventKey:
	for event: InputEvent in InputBindingManager.get_events(action, InputBindingCodec.Scheme.KEYBOARD_MOUSE):
		if event is InputEventKey:
			return event
	return null


func _restore_action(action: StringName) -> void:
	InputMap.action_erase_events(action)

	var source: Array[InputEvent] = (_original_events
		if action == _TEST_ACTION
		else _original_other_events)

	for event: InputEvent in source:
		InputMap.action_add_event(action, event)


func _test_has_conflict_detects_shared_keyboard_binding() -> void:
	var shared_key: InputEventKey = InputEventKey.new()
	shared_key.physical_keycode = KEY_Y

	InputBindingManager.rebind(_TEST_ACTION, shared_key, 0)

	InputBindingManager.rebind(_OTHER_ACTION, shared_key, 0)

	assert(_has_conflict(_TEST_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE), "InputBindingManager: expected conflict on '%s'" % _TEST_ACTION)

	assert(_has_conflict(_OTHER_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE), "InputBindingManager: conflict should be symmetric")

	assert(
		not InputBindingManager.has_conflict(_TEST_ACTION, shared_key, [_TEST_ACTION]),
		"InputBindingManager: conflict reported with action outside of given ones",
	)

	_restore_action(_TEST_ACTION)
	_restore_action(_OTHER_ACTION)


func _test_reset_action_restores_default() -> void:
	var default_key: InputEventKey = null

	for event: InputEvent in _original_events:
		if event is InputEventKey:
			default_key = event
			break

	assert(default_key != null, "InputBindingManager test: '%s' has no default keyboard binding" % _TEST_ACTION)

	if default_key == null:
		return

	var different_key: InputEventKey = InputEventKey.new()
	different_key.physical_keycode = KEY_Z

	_binding_changed_actions.clear()

	InputBindingManager.rebind(_TEST_ACTION, different_key, 0)

	assert(_binding_changed_actions.has(_TEST_ACTION), "InputBindingManager: rebind did not emit binding_changed before reset")

	_binding_changed_actions.clear()

	InputBindingManager.reset_action(_TEST_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE)

	var restored: InputEventKey = _get_keyboard_event(_TEST_ACTION)

	assert(restored != null, "InputBindingManager: reset_action left no keyboard event")

	if restored != null:
		assert(restored.physical_keycode == default_key.physical_keycode, "InputBindingManager: reset_action did not restore default keycode")

	assert(_binding_changed_actions.has(_TEST_ACTION), "InputBindingManager: reset_action did not emit binding_changed for '%s'" % _TEST_ACTION)

	_restore_action(_TEST_ACTION)


func _test_binding_changed_signal() -> void:
	_binding_changed_actions.clear()

	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y

	InputBindingManager.rebind(_TEST_ACTION, new_key, 0)

	assert(_binding_changed_actions.size() == 1, "InputBindingManager: rebind should emit exactly one binding_changed signal")

	if _binding_changed_actions.size() == 1:
		assert(_binding_changed_actions[0] == _TEST_ACTION, "InputBindingManager: binding_changed emitted for wrong action")

	_binding_changed_actions.clear()

	InputBindingManager.reset_action(_TEST_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE)

	assert(_binding_changed_actions.size() == 1, "InputBindingManager: reset_action should emit exactly one binding_changed signal")

	if _binding_changed_actions.size() == 1:
		assert(_binding_changed_actions[0] == _TEST_ACTION, "InputBindingManager: reset_action emitted binding_changed for wrong action")

	_restore_action(_TEST_ACTION)


## Real reset path emits settings_reset, which bindings once listened to
func _test_unrelated_reset_keeps_bindings() -> void:
	var hidden_hud: HUDSettings = HUDSettings.new()
	hidden_hud.hud_visible = false
	SettingsManager.settings.hud = hidden_hud
	_binding_changed_actions.clear()
	_hud_changed_count = 0
	SettingsManager.hud_settings_changed.connect(_on_hud_settings_changed)

	SettingsManager.reset_to_default(SettingsManager.SettingsSection.HUD)

	SettingsManager.hud_settings_changed.disconnect(_on_hud_settings_changed)
	assert(_hud_changed_count == 1, "SettingsManager: HUD reset emitted hud_settings_changed %d times" % _hud_changed_count)
	assert(SettingsManager.settings.hud.hud_visible, "SettingsManager: HUD reset kept hidden HUD")
	assert(_binding_changed_actions.is_empty(), "InputBindingManager: unrelated settings reset rebuilt bindings")


func _test_key_bindings_reset_clears_overrides() -> void:
	# Project default, live InputMap may hold player's own override
	var default_key: InputEventKey = null
	for event: InputEvent in InputBindingManager._defaults[_TEST_ACTION]:
		if event is InputEventKey:
			default_key = event
			break
	assert(default_key != null, "InputBindingManager test: '%s' has no default keyboard binding" % _TEST_ACTION)
	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y
	InputBindingManager.rebind(_TEST_ACTION, new_key, 0)
	assert(SettingsManager.settings.key_bindings.overrides.has(_TEST_ACTION), "InputBindingManager: rebind did not store override")
	_binding_changed_actions.clear()

	SettingsManager.reset_to_default(SettingsManager.SettingsSection.KEY_BINDINGS)

	assert(SettingsManager.settings.key_bindings.overrides.is_empty(), "SettingsManager: key bindings reset kept overrides")
	var restored: InputEventKey = _get_keyboard_event(_TEST_ACTION)
	assert(restored != null and restored.physical_keycode == default_key.physical_keycode, "InputBindingManager: key bindings reset kept rebound key")
	for action: StringName in InputBindingManager.REBINDABLE_ACTIONS:
		assert(_binding_changed_actions.has(action), "InputBindingManager: key bindings reset missed '%s'" % action)


func _test_non_rebindable_override_pruned() -> void:
	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y
	var unknown_action_events: Array[InputEvent] = [new_key]
	SettingsManager.settings.key_bindings.overrides[_UNKNOWN_ACTION] = unknown_action_events
	SettingsManager.apply_key_bindings()
	assert(not InputMap.has_action(_UNKNOWN_ACTION), "InputBindingManager: override created unknown action")

	InputBindingManager.rebind(_TEST_ACTION, new_key, 0)
	assert(not SettingsManager.settings.key_bindings.overrides.has(_UNKNOWN_ACTION), "InputBindingManager: save kept unknown action override")
	InputBindingManager.reset_action(_TEST_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE)


func _test_defaults_have_no_conflicts() -> void:
	InputBindingManager.reset_all()
	for scheme: InputBindingCodec.Scheme in InputBindingCodec.Scheme.values():
		for action: StringName in InputBindingManager.REBINDABLE_ACTIONS:
			assert(not _has_conflict(action, scheme), "InputBindingManager: default '%s' conflicts in scheme %d" % [action, scheme])


func _test_default_gamepad_layout() -> void:
	InputBindingManager.reset_all()
	for action: StringName in InputBindingManager.REBINDABLE_ACTIONS:
		var input_names: Array = InputBindingManager.get_events(action, InputBindingCodec.Scheme.GAMEPAD).map(InputBindingCodec.encode)
		assert(
			input_names == _DEFAULT_GAMEPAD_LAYOUT.get(action, []),
			"InputBindingManager: unexpected gamepad default %s for '%s'" % [input_names, action],
		)


func _test_gamepad_rebind_keeps_keyboard() -> void:
	InputBindingManager.reset_all()
	var default_key: InputEventKey = _get_keyboard_event(_TEST_ACTION)

	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_button(JOY_BUTTON_B, 0), 0)

	var gamepad_events: Array[InputEvent] = InputBindingManager.get_events(_TEST_ACTION, InputBindingCodec.Scheme.GAMEPAD)
	assert(gamepad_events.size() == 1, "InputBindingManager: gamepad rebind kept previous gamepad binding")
	assert(gamepad_events[0].is_match(_create_gamepad_button(JOY_BUTTON_B, 0)), "InputBindingManager: gamepad rebind applied wrong button")
	assert(_get_keyboard_event(_TEST_ACTION) == default_key, "InputBindingManager: gamepad rebind altered keyboard binding")
	assert(SettingsManager.settings.gamepad_bindings.overrides.has(_TEST_ACTION), "InputBindingManager: gamepad rebind not stored")
	assert(SettingsManager.settings.key_bindings.overrides.is_empty(), "InputBindingManager: gamepad rebind stored as keyboard override")


## Rebinding with one gamepad must work on every other one
func _test_gamepad_rebind_matches_every_device() -> void:
	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_button(JOY_BUTTON_B, 3), 0)
	for device: int in [0, 3, 7]:
		assert(
			_create_gamepad_button(JOY_BUTTON_B, device).is_action(_TEST_ACTION),
			"InputBindingManager: rebound button ignored on gamepad %d" % device,
		)
	for action: StringName in InputBindingManager.REBINDABLE_ACTIONS:
		for event: InputEvent in InputBindingManager.get_events(action, InputBindingCodec.Scheme.GAMEPAD):
			assert(event.device == -1, "InputBindingManager: '%s' is bound to a single gamepad" % action)


func _test_gamepad_axis_rebind_keeps_direction() -> void:
	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_axis(JOY_AXIS_RIGHT_Y, -0.8), 0)
	assert(_create_gamepad_axis(JOY_AXIS_RIGHT_Y, -1.0).is_action_pressed(_TEST_ACTION), "InputBindingManager: rebound stick direction ignored")
	assert(
		not _create_gamepad_axis(JOY_AXIS_RIGHT_Y, 1.0).is_action_pressed(_TEST_ACTION),
		"InputBindingManager: opposite stick direction triggers action",
	)

	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_axis(JOY_AXIS_TRIGGER_LEFT, 0.7), 0)
	assert(_create_gamepad_axis(JOY_AXIS_TRIGGER_LEFT, 1.0).is_action_pressed(_TEST_ACTION), "InputBindingManager: rebound trigger ignored")
	assert(_has_conflict(_TEST_ACTION, InputBindingCodec.Scheme.GAMEPAD), "InputBindingManager: trigger shared with guard not flagged")


func _test_mouse_rebind() -> void:
	InputBindingManager.reset_all()
	var middle_button: InputEventMouseButton = InputEventMouseButton.new()
	middle_button.button_index = MOUSE_BUTTON_MIDDLE

	InputBindingManager.rebind(_TEST_ACTION, middle_button, 0)

	var events: Array[InputEvent] = InputBindingManager.get_events(_TEST_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE)
	assert(events.size() == 1 and events[0].is_match(middle_button), "InputBindingManager: mouse button did not replace key")


func _test_conflicts_and_resets_are_per_scheme() -> void:
	InputBindingManager.reset_all()
	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y
	InputBindingManager.rebind(_TEST_ACTION, new_key, 0)
	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_button(JOY_BUTTON_X, 0), 0)
	assert(_has_conflict(_TEST_ACTION, InputBindingCodec.Scheme.GAMEPAD), "InputBindingManager: shared gamepad button not flagged")
	assert(not _has_conflict(_TEST_ACTION, InputBindingCodec.Scheme.KEYBOARD_MOUSE), "InputBindingManager: gamepad conflict flagged on keyboard")

	InputBindingManager.reset_action(_TEST_ACTION, InputBindingCodec.Scheme.GAMEPAD)
	assert(_get_keyboard_event(_TEST_ACTION).physical_keycode == KEY_Y, "InputBindingManager: gamepad reset altered keyboard binding")

	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_button(JOY_BUTTON_X, 0), 0)
	SettingsManager.reset_to_default(SettingsManager.SettingsSection.GAMEPAD_BINDINGS)
	assert(SettingsManager.settings.gamepad_bindings.overrides.is_empty(), "SettingsManager: gamepad bindings reset kept overrides")
	assert(
		SettingsManager.settings.gamepad_bindings.scheme == InputBindingCodec.Scheme.GAMEPAD,
		"SettingsManager: gamepad bindings reset lost scheme",
	)
	assert(_get_keyboard_event(_TEST_ACTION).physical_keycode == KEY_Y, "SettingsManager: gamepad bindings reset altered keyboard binding")


func _test_default_rebind_stores_nothing() -> void:
	InputBindingManager.reset_all()
	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_button(JOY_BUTTON_B, 0), 0)
	InputBindingManager.rebind(_TEST_ACTION, _create_gamepad_button(JOY_BUTTON_A, 0), 0)
	assert(SettingsManager.settings.gamepad_bindings.overrides.is_empty(), "InputBindingManager: default binding stored as override")


func _test_slots_rebind_independently() -> void:
	InputBindingManager.reset_all()
	assert(_get_keyboard_names(InputActions.MOVE_LEFT) == ["A", "Left"], "InputBindingManager test: unexpected move_left defaults")

	InputBindingManager.rebind(InputActions.MOVE_LEFT, _create_key(KEY_Y), 1)
	assert(_get_keyboard_names(InputActions.MOVE_LEFT) == ["A", "Y"], "InputBindingManager: second slot rebind altered first one")
	InputBindingManager.rebind(InputActions.MOVE_LEFT, _create_key(KEY_Z), 0)
	assert(_get_keyboard_names(InputActions.MOVE_LEFT) == ["Z", "Y"], "InputBindingManager: first slot rebind altered second one")
	SettingsManager.apply_key_bindings()
	assert(_get_keyboard_names(InputActions.MOVE_LEFT) == ["Z", "Y"], "InputBindingManager: slots lost when saved overrides are applied")

	InputBindingManager.rebind(InputActions.MOVE_LEFT, _create_key(KEY_A), 0)
	InputBindingManager.rebind(InputActions.MOVE_LEFT, _create_key(KEY_LEFT), 1)
	assert(SettingsManager.settings.key_bindings.overrides.is_empty(), "InputBindingManager: default slots stored as override")

	InputBindingManager.rebind(_TEST_ACTION, _create_key(KEY_Y), 1)
	assert(_get_keyboard_names(_TEST_ACTION) == ["Space", "Y"], "InputBindingManager: empty slot not filled")


func _test_same_input_in_both_slots_merges() -> void:
	InputBindingManager.reset_all()
	InputBindingManager.rebind(InputActions.MOVE_LEFT, _create_key(KEY_LEFT), 0)
	assert(_get_keyboard_names(InputActions.MOVE_LEFT) == ["Left"], "InputBindingManager: same key kept in both slots")
	InputBindingManager.rebind(InputActions.MOVE_LEFT, _create_key(KEY_LEFT), 1)
	assert(_get_keyboard_names(InputActions.MOVE_LEFT) == ["Left"], "InputBindingManager: same key added to empty slot")


## Skill missing from SKILL_ACTIONS would be listed while locked, jump is usable without its skill
func _test_skill_actions_match_catalogue() -> void:
	for skill: SkillDefinition in _SKILL_CATALOGUE.definitions:
		var action: StringName = skill.input_action
		assert(InputBindingManager.REBINDABLE_ACTIONS.has(action), "InputBindingManager: skill action '%s' is not rebindable" % action)
		assert(
			action == InputActions.JUMP or InputBindingManager.SKILL_ACTIONS.has(action),
			"InputBindingManager: skill action '%s' missing from SKILL_ACTIONS" % action,
		)


func _has_conflict(action: StringName, scheme: InputBindingCodec.Scheme) -> bool:
	var actions: Array[StringName] = []
	actions.assign(InputBindingManager.REBINDABLE_ACTIONS.keys())
	return InputBindingManager.get_events(action, scheme).any(
		func(event: InputEvent) -> bool:
			return InputBindingManager.has_conflict(action, event, actions),
	)


func _get_keyboard_names(action: StringName) -> Array:
	return InputBindingManager.get_events(action, InputBindingCodec.Scheme.KEYBOARD_MOUSE).map(InputBindingCodec.encode)


func _create_key(key: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = key
	return event


func _create_gamepad_button(button: JoyButton, device: int) -> InputEventJoypadButton:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.button_index = button
	event.device = device
	event.pressed = true
	return event


func _create_gamepad_axis(axis: JoyAxis, axis_value: float) -> InputEventJoypadMotion:
	var event: InputEventJoypadMotion = InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = axis_value
	return event


func _restore_original_bindings() -> void:
	_restore_action(_TEST_ACTION)
	_restore_action(_OTHER_ACTION)

	# _restore_action() directly changes InputMap, so it never emits signals to update UI
	InputBindingManager.binding_changed.emit(_TEST_ACTION)

	InputBindingManager.binding_changed.emit(_OTHER_ACTION)
