class_name SettingsTabButton
extends TabButton

## TabButton tied to a settings section

@export var section: SettingsManager.SettingsSection
## Section shown while gamepad is active, NONE when panel shows same section on every device
@export var gamepad_section: SettingsManager.SettingsSection


## Returns section currently visible in tab's panel
func get_active_section() -> SettingsManager.SettingsSection:
	if gamepad_section != SettingsManager.SettingsSection.NONE and InputDeviceManager.is_gamepad_active():
		return gamepad_section
	return section
