extends ProjectTest

## Verifies InputActions constants and project-defined input actions match both ways [br]
## ui_ prefix is reserved for engine built-in actions, which exist whether used or not

const _INPUT_ACTIONS_SCRIPT: Script = preload("uid://dmjsrlwb1nqir") # input_actions.gd


func run_tests() -> void:
	var constant_actions: Array[StringName] = _get_constant_actions()
	_test_constants_exist_in_input_map(constant_actions)
	_test_project_actions_have_constants(constant_actions)
	print("InputActions test completed.")


func _get_constant_actions() -> Array[StringName]:
	var constant_actions: Array[StringName] = []
	for value: Variant in _INPUT_ACTIONS_SCRIPT.get_script_constant_map().values():
		assert(value is StringName, "InputActions holds non-action constant '%s' in %s" % [value, name])
		constant_actions.append(value)
	return constant_actions


func _test_constants_exist_in_input_map(constant_actions: Array[StringName]) -> void:
	for action: StringName in constant_actions:
		assert(InputMap.has_action(action), "InputActions value '%s' missing from InputMap in %s" % [action, name])


## Feature-tagged overrides (input/jump.mobile...) are checked through their base action
func _test_project_actions_have_constants(constant_actions: Array[StringName]) -> void:
	for property: Dictionary in ProjectSettings.get_property_list():
		var setting: String = property.name
		if not setting.begins_with("input/") or setting.begins_with("input/ui_"):
			continue
		var action: StringName = StringName(setting.trim_prefix("input/").get_slice(".", 0))
		assert(constant_actions.has(action), "Project action '%s' missing from InputActions in %s" % [action, name])
