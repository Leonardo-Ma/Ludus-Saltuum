class_name KeyBindingsSettings
extends SettingsGroup

## Player overrides of project InputMap defaults for one input scheme, keys by physical key [br]
## Saved as one readable line per action, move_left=["A", "Left"]

var scheme: InputBindingCodec.Scheme
## Values are Array[InputEvent] in slot order, GDScript has no nested typed collections
var overrides: Dictionary[StringName, Array] = { }


func _init(input_scheme: InputBindingCodec.Scheme = InputBindingCodec.Scheme.KEYBOARD_MOUSE) -> void:
	scheme = input_scheme


## Skips inputs without a name, they would be written as "" and rejected on next read
func write_to(config: ConfigFile, section: String) -> void:
	for action: StringName in overrides:
		# Typed array would be written as Array[String]([...])
		var input_names: Array = []
		for event: InputEvent in overrides[action]:
			var input_name: String = InputBindingCodec.encode(event)
			if not input_name.is_empty():
				input_names.append(input_name)
		if not input_names.is_empty():
			config.set_value(section, action, input_names)


func read_from(config: ConfigFile, section: String) -> void:
	overrides.clear()
	if not config.has_section(section):
		return

	for action: String in config.get_section_keys(section):
		var value: Variant = config.get_value(section, action)
		# Hand edits may drop brackets around single input
		var input_names: Array = value if value is Array else [value]
		var events: Array[InputEvent] = _decode_events(input_names)
		if events.size() < input_names.size():
			push_warning("Invalid or extra inputs ignored in key binding %s/%s, default kept if none is left" % [section, action])
		if not events.is_empty():
			overrides[StringName(action)] = events


## Returns valid inputs only, up to [constant InputBindingCodec.BINDING_SLOTS]
func _decode_events(input_names: Array) -> Array[InputEvent]:
	var events: Array[InputEvent] = []
	for input_name: Variant in input_names:
		var event: InputEvent = InputBindingCodec.decode(input_name, scheme) if input_name is String else null
		if event != null and events.size() < InputBindingCodec.BINDING_SLOTS:
			events.append(event)
	return events
