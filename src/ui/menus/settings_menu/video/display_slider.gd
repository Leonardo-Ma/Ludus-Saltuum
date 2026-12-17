extends SettingSlider

## To adjust display (brightness, contrast, saturation)

enum DisplayProperty {
	BRIGHTNESS = 0,
	CONTRAST = 1,
	SATURATION = 2,
}

@export var property: DisplayProperty


func _write_setting(new_value: float) -> void:
	match property:
		DisplayProperty.BRIGHTNESS:
			SettingsManager.settings.video.brightness = new_value
		DisplayProperty.CONTRAST:
			SettingsManager.settings.video.contrast = new_value
		DisplayProperty.SATURATION:
			SettingsManager.settings.video.saturation = new_value
	SettingsManager.apply_video()
	SettingsManager.mark_changed()


func _read_setting() -> float:
	match property:
		DisplayProperty.BRIGHTNESS:
			return SettingsManager.settings.video.brightness
		DisplayProperty.CONTRAST:
			return SettingsManager.settings.video.contrast
		DisplayProperty.SATURATION:
			return SettingsManager.settings.video.saturation
	return 1.0
