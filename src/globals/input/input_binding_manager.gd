extends Node

## Manages input rebinding per scheme, persists overrides through SettingsManager [br]
## Overrides are source of truth, InputMap is rebuilt from them and project defaults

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
	InputActions.DASH: [Icons.CHARACTER_MOVEMENT, Icons.ARROW_SPEED],
	InputActions.FEATHER_FALL: [Icons.PARACHUTE],
	InputActions.FIREBALL: [Icons.METEOR],
	#&"ui_accept": [ , ],
	#&"ui_cancel": [ , ],
	InputActions.RETURN_TO_CHECKPOINT: [Icons.UNDO, Icons.FLAG],
	InputActions.SKIP_LEVEL: [Icons.FAST_FORWARD, Icons.FLAG],
	InputActions.LOOK_LEFT: [Icons.EYE, Icons.ARROW_LEFT],
	InputActions.LOOK_RIGHT: [Icons.EYE, Icons.ARROW_RIGHT],
	InputActions.LOOK_UP: [Icons.EYE, Icons.ARROW_UP],
	InputActions.LOOK_DOWN: [Icons.EYE, Icons.ARROW_DOWN],
	InputActions.ZOOM_IN: [Icons.CAMERA_DISTANCE, Icons.ARROW_UP],
	InputActions.ZOOM_OUT: [Icons.CAMERA_DISTANCE, Icons.ARROW_DOWN],
}
## Rebindable actions with no use until a skill using them is unlocked
const SKILL_ACTIONS: Array[StringName] = [InputActions.DASH, InputActions.FEATHER_FALL, InputActions.FIREBALL]

## Before user overrides
var _defaults: Dictionary = { }


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cache_defaults()
	_apply_overrides()
	SettingsManager.key_bindings_settings_changed.connect(_on_key_bindings_settings_changed)


## Replaces only binding in [param slot], keys are bound by physical key [br]
## Input already held by other slot of [param action] moves to [param slot], leaving other one empty [br]
## Sets red if has conflicts. See [method has_conflict] [br]
## Bindings of other scheme are preserved, inputs unknown to [InputBindingCodec] are ignored
func rebind(action: StringName, event: InputEvent, slot: int) -> void:
	assert(InputMap.has_action(action), "InputBindingManager: unknown action " + action)
	assert(slot >= 0 and slot < InputBindingCodec.BINDING_SLOTS, "InputBindingManager: invalid slot %d for %s" % [slot, action])

	var input_name: String = InputBindingCodec.encode(event)
	if input_name.is_empty():
		return

	var scheme: InputBindingCodec.Scheme = InputBindingCodec.get_scheme(event)
	var bound_event: InputEvent = InputBindingCodec.decode(input_name, scheme)
	var events: Array[InputEvent] = get_events(action, scheme)
	if slot < events.size():
		events[slot] = bound_event
	else:
		events.append(bound_event)
	events = events.filter(
		func(other: InputEvent) -> bool:
			return other == bound_event or not other.is_match(bound_event, true),
	)

	var overrides: Dictionary[StringName, Array] = _get_overrides(scheme)
	if _is_default(action, scheme, events):
		overrides.erase(action)
	else:
		overrides[action] = events

	_rebuild_action(action)
	SettingsManager.save()
	binding_changed.emit(action)


## True if [param event] bound to [param action] is also bound to another of [param actions]
func has_conflict(action: StringName, event: InputEvent, actions: Array[StringName]) -> bool:
	var scheme: InputBindingCodec.Scheme = InputBindingCodec.get_scheme(event)
	for other_action: StringName in actions:
		if other_action == action:
			continue
		for other_event: InputEvent in get_events(other_action, scheme):
			if event.is_match(other_event, true):
				return true
	return false


## Resets rebindable action to project default, bindings of other scheme are preserved
func reset_action(action: StringName, scheme: InputBindingCodec.Scheme) -> void:
	_get_overrides(scheme).erase(action)
	_rebuild_action(action)
	SettingsManager.save()
	binding_changed.emit(action)


func reset_all() -> void:
	print_debug("Key bindings reset to default")
	for scheme: InputBindingCodec.Scheme in InputBindingCodec.Scheme.values():
		_get_overrides(scheme).clear()
	SettingsManager.save()
	SettingsManager.apply_key_bindings()


## Returns bindings of [param action] belonging to [param scheme] in slot order, empty if none
func get_events(action: StringName, scheme: InputBindingCodec.Scheme) -> Array[InputEvent]:
	assert(InputMap.has_action(action), "InputBindingManager: unknown action " + action)
	return _filter_by_scheme(InputMap.action_get_events(action), scheme)


func _filter_by_scheme(events: Array[InputEvent], scheme: InputBindingCodec.Scheme) -> Array[InputEvent]:
	return events.filter(
		func(event: InputEvent) -> bool:
			return InputBindingCodec.get_scheme(event) == scheme,
	)


func _is_default(action: StringName, scheme: InputBindingCodec.Scheme, events: Array[InputEvent]) -> bool:
	var default_events: Array[InputEvent] = _filter_by_scheme(_defaults[action], scheme)
	return events.map(InputBindingCodec.encode) == default_events.map(InputBindingCodec.encode)


func _cache_defaults() -> void:
	for action: StringName in REBINDABLE_ACTIONS:
		assert(InputMap.has_action(action), "InputBindingManager: action missing from project InputMap: " + action)
		for event: InputEvent in InputMap.action_get_events(action):
			# Overrides persist physical keys only, logical defaults would reload on wrong key
			assert(
				not InputBindingCodec.encode(event).is_empty(),
				"Rebindable default '%s' must use physical keycode or input known to InputBindingCodec in %s" % [action, name],
			)
		for scheme: InputBindingCodec.Scheme in InputBindingCodec.Scheme.values():
			assert(
				get_events(action, scheme).size() <= InputBindingCodec.BINDING_SLOTS,
				"Rebindable default '%s' has more inputs than binding slots in %s" % [action, name],
			)
		_defaults[action] = InputMap.action_get_events(action).duplicate()


## Each scheme uses its override when present, project defaults otherwise
func _rebuild_action(action: StringName) -> void:
	assert(_defaults.has(action), "InputBindingManager: no default cached for " + action)
	InputMap.action_erase_events(action)
	for scheme: InputBindingCodec.Scheme in InputBindingCodec.Scheme.values():
		var overrides: Dictionary[StringName, Array] = _get_overrides(scheme)
		var events: Array[InputEvent] = overrides[action] if overrides.has(action) else _filter_by_scheme(_defaults[action], scheme)
		for event: InputEvent in events:
			InputMap.action_add_event(action, event)


#region Persistence
func _get_overrides(scheme: InputBindingCodec.Scheme) -> Dictionary[StringName, Array]:
	if scheme == InputBindingCodec.Scheme.GAMEPAD:
		return SettingsManager.settings.gamepad_bindings.overrides
	return SettingsManager.settings.key_bindings.overrides


## Rebuilds rebindable actions from defaults plus saved overrides, non-rebindable actions ignored and pruned on next save
func _apply_overrides() -> void:
	for scheme: InputBindingCodec.Scheme in InputBindingCodec.Scheme.values():
		var overrides: Dictionary[StringName, Array] = _get_overrides(scheme)
		for action: StringName in overrides.keys():
			if not REBINDABLE_ACTIONS.has(action):
				push_warning("Key binding for non-rebindable action '%s' ignored in %s" % [action, name])
				overrides.erase(action)
	for action: StringName in REBINDABLE_ACTIONS:
		_rebuild_action(action)


func _on_key_bindings_settings_changed() -> void:
	_apply_overrides()
	for action: StringName in REBINDABLE_ACTIONS:
		binding_changed.emit(action)
#endregion
