extends ProjectTest

## Verifies InputBindingManager rebind, conflict detection, reset defaults, signal, and cleanup

const _TEST_ACTION: StringName = InputActions.JUMP
const _OTHER_ACTION: StringName = InputActions.ATTACK
## Deliberately absent from InputMap
const _UNKNOWN_ACTION: StringName = &"not_an_action"

var _original_events: Array[InputEvent] = []
var _original_other_events: Array[InputEvent] = []

var _config_backup: PackedByteArray = PackedByteArray()
var _had_config_file: bool = false
var _overrides_backup: Dictionary[StringName, Key] = { }
## reset_to_default replaces settings groups, originals are reassigned afterwards
var _hud_backup: HUDSettings
var _key_bindings_backup: KeyBindingsSettings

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

	InputBindingManager.rebind(_TEST_ACTION, new_key)

	var keyboard_event: InputEventKey = (InputBindingManager.get_keyboard_event(_TEST_ACTION))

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

	InputBindingManager.rebind(_OTHER_ACTION, new_key)

	assert(InputBindingManager.get_mouse_event(_OTHER_ACTION) == null, "InputBindingManager: rebind left mouse binding on '%s'" % _OTHER_ACTION)

	_restore_action(_OTHER_ACTION)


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

	InputBindingManager.rebind(_TEST_ACTION, shared_key)

	InputBindingManager.rebind(_OTHER_ACTION, shared_key)

	assert(InputBindingManager.has_conflict(_TEST_ACTION), "InputBindingManager: expected conflict on '%s'" % _TEST_ACTION)

	assert(InputBindingManager.has_conflict(_OTHER_ACTION), "InputBindingManager: conflict should be symmetric")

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

	InputBindingManager.rebind(_TEST_ACTION, different_key)

	assert(_binding_changed_actions.has(_TEST_ACTION), "InputBindingManager: rebind did not emit binding_changed before reset")

	_binding_changed_actions.clear()

	InputBindingManager.reset_action(_TEST_ACTION)

	var restored: InputEventKey = (InputBindingManager.get_keyboard_event(_TEST_ACTION))

	assert(restored != null, "InputBindingManager: reset_action left no keyboard event")

	if restored != null:
		assert(restored.physical_keycode == default_key.physical_keycode, "InputBindingManager: reset_action did not restore default keycode")

	assert(_binding_changed_actions.has(_TEST_ACTION), "InputBindingManager: reset_action did not emit binding_changed for '%s'" % _TEST_ACTION)

	_restore_action(_TEST_ACTION)


func _test_binding_changed_signal() -> void:
	_binding_changed_actions.clear()

	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y

	InputBindingManager.rebind(_TEST_ACTION, new_key)

	assert(_binding_changed_actions.size() == 1, "InputBindingManager: rebind should emit exactly one binding_changed signal")

	if _binding_changed_actions.size() == 1:
		assert(_binding_changed_actions[0] == _TEST_ACTION, "InputBindingManager: binding_changed emitted for wrong action")

	_binding_changed_actions.clear()

	InputBindingManager.reset_action(_TEST_ACTION)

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
	InputBindingManager.rebind(_TEST_ACTION, new_key)
	assert(SettingsManager.settings.key_bindings.overrides.has(_TEST_ACTION), "InputBindingManager: rebind did not store override")
	_binding_changed_actions.clear()

	SettingsManager.reset_to_default(SettingsManager.SettingsSection.KEY_BINDINGS)

	assert(SettingsManager.settings.key_bindings.overrides.is_empty(), "SettingsManager: key bindings reset kept overrides")
	var restored: InputEventKey = InputBindingManager.get_keyboard_event(_TEST_ACTION)
	assert(restored != null and restored.physical_keycode == default_key.physical_keycode, "InputBindingManager: key bindings reset kept rebound key")
	for action: StringName in InputBindingManager.REBINDABLE_ACTIONS:
		assert(_binding_changed_actions.has(action), "InputBindingManager: key bindings reset missed '%s'" % action)


func _test_non_rebindable_override_pruned() -> void:
	SettingsManager.settings.key_bindings.overrides[_UNKNOWN_ACTION] = KEY_Y
	SettingsManager.apply_key_bindings()
	assert(not InputMap.has_action(_UNKNOWN_ACTION), "InputBindingManager: override created unknown action")

	var new_key: InputEventKey = InputEventKey.new()
	new_key.physical_keycode = KEY_Y
	InputBindingManager.rebind(_TEST_ACTION, new_key)
	assert(not SettingsManager.settings.key_bindings.overrides.has(_UNKNOWN_ACTION), "InputBindingManager: save kept unknown action override")
	InputBindingManager.reset_action(_TEST_ACTION)


func _restore_original_bindings() -> void:
	_restore_action(_TEST_ACTION)
	_restore_action(_OTHER_ACTION)

	# _restore_action() directly changes InputMap, so it never emits signals to update UI
	InputBindingManager.binding_changed.emit(_TEST_ACTION)

	InputBindingManager.binding_changed.emit(_OTHER_ACTION)
