extends HSlider

## To a adjust display (brightness, contrast, saturation)

enum DisplayProperty {
	BRIGHTNESS = 0,
	CONTRAST = 1,
	SATURATION = 2,
}

@export var property: DisplayProperty


func _ready() -> void:
	assert(property != null, "DisplaySlider: property not set in " + name)
	value = _get_saved_value()
	value_changed.connect(_on_value_changed)
	SettingsManager.settings_reset.connect(_on_settings_reset)


func _on_value_changed(new_value: float) -> void:
	match property:
		DisplayProperty.BRIGHTNESS:
			SettingsManager.settings.video.brightness = new_value
		DisplayProperty.CONTRAST:
			SettingsManager.settings.video.contrast = new_value
		DisplayProperty.SATURATION:
			SettingsManager.settings.video.saturation = new_value
	SettingsManager.apply_video()
	SettingsManager.save()


func _get_saved_value() -> float:
	match property:
		DisplayProperty.BRIGHTNESS:
			return SettingsManager.settings.video.brightness
		DisplayProperty.CONTRAST:
			return SettingsManager.settings.video.contrast
		DisplayProperty.SATURATION:
			return SettingsManager.settings.video.saturation
	return 1.0


func _on_settings_reset() -> void:
	match property:
		DisplayProperty.BRIGHTNESS:
			value = SettingsManager.settings.video.brightness
		DisplayProperty.CONTRAST:
			value = SettingsManager.settings.video.contrast
		DisplayProperty.SATURATION:
			value = SettingsManager.settings.video.saturation
