@abstract class_name SettingsGroup
extends Resource

## Settings group persisted as one player-editable ConfigFile section [br]
## Reading accepts only finite values matching default type, enum hint, range hint and [method _accepts_value], so hand edits can't corrupt settings


## Writes every exported property as one key
func write_to(config: ConfigFile, section: String) -> void:
	for property: Dictionary in _get_stored_properties():
		var property_name: StringName = property[&"name"]
		config.set_value(section, property_name, get(property_name))


## Reads valid keys, keeps current value for missing or invalid ones
func read_from(config: ConfigFile, section: String) -> void:
	if not config.has_section(section):
		return

	for property: Dictionary in _get_stored_properties():
		var property_name: StringName = property[&"name"]
		if not config.has_section_key(section, property_name):
			continue

		var value: Variant = _coerce_hand_edit(config.get_value(section, property_name), typeof(get(property_name)))
		if (
			typeof(value) != typeof(get(property_name)) or (value is float and not is_finite(value))
			or not _is_within_hint(property, value) or not _accepts_value(property_name, value)
		):
			push_warning("Invalid setting %s/%s ignored, default kept" % [section, property_name])
			continue
		set(property_name, value)


## Override for rules property hints can't express, value already has expected type
func _accepts_value(_property_name: StringName, _value: Variant) -> bool:
	return true


## Hand-edited files may drop the decimal point or the StringName prefix
func _coerce_hand_edit(value: Variant, expected_type: int) -> Variant:
	if expected_type == TYPE_FLOAT and value is int:
		return float(value)
	if expected_type == TYPE_STRING_NAME and value is String:
		return StringName(value)
	return value


func _get_stored_properties() -> Array[Dictionary]:
	var properties: Array[Dictionary] = []
	for property: Dictionary in get_property_list():
		var usage: int = property[&"usage"]
		if usage & PROPERTY_USAGE_SCRIPT_VARIABLE and usage & PROPERTY_USAGE_STORAGE:
			properties.append(property)
	return properties


func _is_within_hint(property: Dictionary, value: Variant) -> bool:
	var hint_string: String = property[&"hint_string"]
	match property[&"hint"]:
		PROPERTY_HINT_ENUM:
			return value is int and _is_enum_value(hint_string, value)
		PROPERTY_HINT_RANGE:
			var limits: PackedStringArray = hint_string.split(",")
			if limits.size() < 2:
				return false
			var above_min: bool = limits.has("or_less") or value >= limits[0].to_float()
			var below_max: bool = limits.has("or_greater") or value <= limits[1].to_float()
			return above_min and below_max
	return true


## Enum hint entries are "Name:value" or bare "Name" counting up from previous value
func _is_enum_value(hint_string: String, value: int) -> bool:
	var implicit_value: int = 0
	for entry: String in hint_string.split(","):
		var separator: int = entry.rfind(":")
		var entry_value: int = entry.substr(separator + 1).to_int() if separator >= 0 else implicit_value
		if entry_value == value:
			return true
		implicit_value = entry_value + 1
	return false
