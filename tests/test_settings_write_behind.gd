extends ProjectTest

## Verifies continuous settings edits stay pending until commit, then reach disk once


func run_tests() -> void:
	var camera: CameraSettings = SettingsManager.settings.camera
	var original_fov: float = camera.camera_fov
	var edited_fov: float = 90.0 if original_fov < 90.0 else 60.0

	SettingsManager.commit_changes()
	assert(not SettingsManager._has_unsaved_changes, "Commit without edits left changes pending in " + name)

	camera.camera_fov = edited_fov
	SettingsManager.mark_changed()
	assert(SettingsManager._has_unsaved_changes, "Marked edit not pending in " + name)
	assert(not SettingsManager._save_settle_timer.is_stopped(), "Marked edit did not start settle timer in " + name)

	SettingsManager.commit_changes()
	assert(not SettingsManager._has_unsaved_changes, "Commit left edit pending in " + name)
	assert(SettingsManager._save_settle_timer.is_stopped(), "Commit left settle timer running in " + name)

	var config: ConfigFile = ConfigFile.new()
	assert(config.load(SettingsManager.SETTINGS_PATH) == OK, "Committed settings file missing in " + name)
	var written: CameraSettings = CameraSettings.new()
	written.read_from(config, "camera")
	assert(is_equal_approx(written.camera_fov, edited_fov), "Committed edit not written in " + name)

	camera.camera_fov = original_fov
	SettingsManager.save()
	print("Settings write-behind test completed.")
