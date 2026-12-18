extends Node

## Manages key rebinding, persists overrides through SettingsManager

signal binding_changed(action: StringName)

## In display order, value = icons shown in key bindings row
const REBINDABLE_ACTIONS: Dictionary[StringName, Array] = {
	InputActions.MOVE_LEFT: [Icons.CHARACTER_MOVEMENT, Icons.ARROW_LEFT],
	InputActions.MOVE_RIGHT: [Icons.CHARACTER_MOVEMENT, Icons.ARROW_RIGHT],
	InputActions.MOVE_FORWARD: [Icons.CHARACTER_MOVEMENT, Icons.ARROW_UP],
	InputActions.MOVE_BACKWARD: [Icons.CHARACTER_MOVEMENT, Icons.ARROW_DOWN],
	InputActions.JUMP: [Icons.JUMP],
	InputActions.CROUCH: [Icons.CHARACTER_MOVEMENT, Icons.ARROW_DOWN],
	InputActions.ATTACK: [Icons.ATTACK],
	InputActions.GUARD: [Icons.SHIELD],
	InputActions.INTERACT: [Icons.INTERACT],
	#&"ui_accept": [ , ],
	#&"ui_cancel": [ , ],
	InputActions.RETURN_TO_CHECKPOINT: [Icons.UNDO, Icons.FLAG],
	InputActions.LOOK_LEFT: [Icons.EYE, Icons.ARROW_LEFT],
	InputActions.LOOK_RIGHT: [Icons.EYE, Icons.ARROW_RIGHT],
	InputActions.LOOK_UP: [Icons.EYE, Icons.ARROW_UP],
	InputActions.LOOK_DOWN: [Icons.EYE, Icons.ARROW_DOWN],
}

## Before user overrides
var _defaults: Dictionary = { }


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cache_defaults()
	_apply_overrides()
	SettingsManager.key_bindings_settings_changed.connect(_on_key_bindings_settings_changed)


## Replaces keyboard and mouse bindings for [param action] with physical key of [param event]
## Sets red if has conflicts. See [method has_conflict]
## Gamepad bindings are preserved
func rebind(action: StringName, event: InputEvent) -> void:
	assert(InputMap.has_action(action), "InputBindingManager: unknown action " + action)
	assert(event is InputEventKey, "InputBindingManager: rebind only supports InputEventKey in " + name)

	var physical_key: Key = (event as InputEventKey).physical_keycode
	if physical_key == KEY_NONE:
		return
	var physical_event: InputEventKey = InputEventKey.new()
	physical_event.physical_keycode = physical_key

	_remove_keyboard_mouse_bindings(action)

	InputMap.action_add_event(action, physical_event)

	_save()
	binding_changed.emit(action)


## True if [param action]'s keyboard binding is shared with another rebindable action
func has_conflict(action: StringName) -> bool:
	var event: InputEventKey = get_keyboard_event(action)
	if event == null:
		return false
	for other_action: StringName in REBINDABLE_ACTIONS:
		if other_action == action:
			continue
		var other_event: InputEventKey = get_keyboard_event(other_action)
		if other_event != null and _keys_match(event, other_event):
			return true
	return false


# NOTE UNUSED
func _clear_conflicting_bindings(action: StringName, new_event: InputEventKey) -> void:
	for other_action: StringName in REBINDABLE_ACTIONS:
		if other_action == action:
			continue
		for other_event: InputEvent in InputMap.action_get_events(other_action).duplicate():
			if other_event is InputEventKey and _keys_match(other_event, new_event):
				InputMap.action_erase_event(other_action, other_event)
				binding_changed.emit(other_action)


func _keys_match(a: InputEventKey, b: InputEventKey) -> bool:
	var a_code: Key = a.physical_keycode if a.physical_keycode != KEY_NONE else a.keycode
	var b_code: Key = b.physical_keycode if b.physical_keycode != KEY_NONE else b.keycode
	return a_code == b_code


## Resets rebindable action to project default
func reset_action(action: StringName) -> void:
	_restore_default_events(action)
	_save()
	binding_changed.emit(action)


func reset_all() -> void:
	print_debug("Key bindings reset to default")
	for action: StringName in REBINDABLE_ACTIONS:
		_restore_default_events(action)
	_save()
	for action: StringName in REBINDABLE_ACTIONS:
		binding_changed.emit(action)


func _restore_default_events(action: StringName) -> void:
	assert(_defaults.has(action), "InputBindingManager: no default cached for " + action)
	InputMap.action_erase_events(action)
	for event: InputEvent in _defaults[action]:
		InputMap.action_add_event(action, event)


func _get_key_codes(events: Array) -> Array[int]:
	var codes: Array[int] = []
	for event: InputEvent in events:
		var key_event: InputEventKey = event as InputEventKey
		if key_event != null:
			codes.append(key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode)
	return codes


## Returns first mouse [InputEventMouseButton] for [param action], or null if none
func get_mouse_event(action: StringName) -> InputEventMouseButton:
	assert(InputMap.has_action(action), "InputBindingManager: unknown action " + action)
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventMouseButton:
			return event
	return null


## Returns first keyboard [InputEventKey] for [param action], or null if none
func get_keyboard_event(action: StringName) -> InputEventKey:
	assert(InputMap.has_action(action), "InputBindingManager: unknown action " + action)
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			return event
	return null


func _cache_defaults() -> void:
	for action: StringName in REBINDABLE_ACTIONS:
		assert(InputMap.has_action(action), "InputBindingManager: action missing from project InputMap: " + action)
		for event: InputEvent in InputMap.action_get_events(action):
			var key_event: InputEventKey = event as InputEventKey
			# Overrides persist physical keys only, logical defaults would reload on wrong key
			assert(
				key_event == null or key_event.physical_keycode != KEY_NONE,
				"Rebindable default '%s' must use physical keycode in %s" % [action, name],
			)
		_defaults[action] = InputMap.action_get_events(action).duplicate()


func _remove_keyboard_mouse_bindings(action: StringName) -> void:
	for event: InputEvent in InputMap.action_get_events(action).duplicate():
		if event is InputEventKey or event is InputEventMouseButton:
			InputMap.action_erase_event(action, event)


#region Persistence
## Stores only actions whose keyboard binding differs from project defaults, always by physical key
func _save() -> void:
	var overrides: Dictionary[StringName, Key] = SettingsManager.settings.key_bindings.overrides
	overrides.clear()
	for action: StringName in REBINDABLE_ACTIONS:
		var event: InputEventKey = get_keyboard_event(action)
		if event == null or _get_key_codes(InputMap.action_get_events(action)) == _get_key_codes(_defaults[action]):
			continue
		# Checked in release too, KEY_NONE would bind action to nothing on next launch
		if event.physical_keycode == KEY_NONE:
			push_error("Non-default binding '%s' bypassed rebind() and has no physical keycode in %s" % [action, name])
			continue
		overrides[action] = event.physical_keycode
	SettingsManager.save()


## Rebuilds rebindable actions from defaults plus saved overrides, non-rebindable actions ignored and pruned on next save
func _apply_overrides() -> void:
	var overrides: Dictionary[StringName, Key] = SettingsManager.settings.key_bindings.overrides
	for action: StringName in overrides:
		if not REBINDABLE_ACTIONS.has(action):
			push_warning("Key binding for non-rebindable action '%s' ignored in %s" % [action, name])
	for action: StringName in REBINDABLE_ACTIONS:
		_restore_default_events(action)
		if not overrides.has(action):
			continue
		var event: InputEventKey = InputEventKey.new()
		event.physical_keycode = overrides[action]
		_remove_keyboard_mouse_bindings(action)
		InputMap.action_add_event(action, event)


func _on_key_bindings_settings_changed() -> void:
	_apply_overrides()
	for action: StringName in REBINDABLE_ACTIONS:
		binding_changed.emit(action)
#endregion
