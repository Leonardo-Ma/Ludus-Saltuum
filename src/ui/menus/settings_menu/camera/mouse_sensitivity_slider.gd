extends SettingSlider


func _read_setting() -> float:
	return SettingsManager.settings.camera.mouse_sensitivity_horizontal


func _write_setting(new_value: float) -> void:
	SettingsManager.settings.camera.mouse_sensitivity_horizontal = new_value
	SettingsManager.settings.camera.mouse_sensitivity_vertical = new_value
	SettingsManager.mark_changed()
	SettingsManager.apply_camera()
