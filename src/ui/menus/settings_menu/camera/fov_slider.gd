extends SettingSlider


func _read_setting() -> float:
	return SettingsManager.settings.camera.camera_fov


func _write_setting(new_value: float) -> void:
	SettingsManager.settings.camera.camera_fov = new_value
	SettingsManager.mark_changed()
	SettingsManager.apply_camera()
