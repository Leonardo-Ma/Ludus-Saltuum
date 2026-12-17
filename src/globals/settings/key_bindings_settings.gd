class_name KeyBindingsSettings
extends SettingsGroup

## Player keyboard overrides of project InputMap defaults, by physical key [br]
## Saved as one readable line per action, jump="Space"

var overrides: Dictionary[StringName, Key] = { }


## Skips keys without a name, they would be written as "" and rejected on next read
func write_to(config: ConfigFile, section: String) -> void:
	for action: StringName in overrides:
		var key_name: String = OS.get_keycode_string(overrides[action])
		if not key_name.is_empty():
			config.set_value(section, action, key_name)


func read_from(config: ConfigFile, section: String) -> void:
	overrides.clear()
	if not config.has_section(section):
		return

	for action: String in config.get_section_keys(section):
		var key_name: Variant = config.get_value(section, action)
		var key: Key = OS.find_keycode_from_string(key_name) if key_name is String else KEY_NONE
		if key == KEY_NONE:
			push_warning("Invalid key binding %s/%s ignored, default kept" % [section, action])
			continue
		overrides[StringName(action)] = key
