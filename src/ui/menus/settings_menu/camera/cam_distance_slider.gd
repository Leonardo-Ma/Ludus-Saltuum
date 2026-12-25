extends SettingSlider


## In-game zoom edits same setting while this menu is hidden
func _slider_ready() -> void:
	SettingsManager.camera_settings_changed.connect(_sync)


func _read_setting() -> float:
	return SettingsManager.settings.camera.camera_distance


func _write_setting(new_value: float) -> void:
	SettingsManager.set_camera_distance(new_value)
