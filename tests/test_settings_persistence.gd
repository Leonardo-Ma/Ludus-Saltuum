extends ProjectTest

## Verifies settings groups round-trip through ConfigFile and reject invalid hand edits, in memory only


func run_tests() -> void:
	_test_round_trip()
	_test_rejects_invalid_values()
	_test_key_bindings_text_format()
	print("Settings persistence test completed.")


func _test_round_trip() -> void:
	var config: ConfigFile = ConfigFile.new()

	var audio: AudioSettings = AudioSettings.new()
	audio.volume_music = 0.8
	audio.write_to(config, "audio")
	var video: VideoSettings = VideoSettings.new()
	video.window_mode = DisplayServer.WINDOW_MODE_WINDOWED
	video.windowed_size = Vector2i(1280, 720)
	video.write_to(config, "video")
	var camera: CameraSettings = CameraSettings.new()
	camera.gamepad_invert_y = true
	camera.write_to(config, "camera")
	var hud: HUDSettings = HUDSettings.new()
	hud.hud_visible = false
	hud.write_to(config, "hud")
	var accessibility: AccessibilitySettings = AccessibilitySettings.new()
	accessibility.grayscale_enabled = true
	accessibility.write_to(config, "accessibility")
	# Empty group must write nothing and read without error
	GameplaySettings.new().write_to(config, "gameplay")
	var bindings: KeyBindingsSettings = KeyBindingsSettings.new()
	bindings.overrides[InputActions.JUMP] = KEY_Y
	bindings.write_to(config, "key_bindings")

	var reparsed: ConfigFile = ConfigFile.new()
	assert(reparsed.parse(config.encode_to_text()) == OK, "Settings text did not parse in " + name)

	var loaded_audio: AudioSettings = AudioSettings.new()
	loaded_audio.read_from(reparsed, "audio")
	assert(is_equal_approx(loaded_audio.volume_music, 0.8), "Audio volume lost in " + name)
	var loaded_video: VideoSettings = VideoSettings.new()
	loaded_video.read_from(reparsed, "video")
	assert(loaded_video.window_mode == DisplayServer.WINDOW_MODE_WINDOWED, "Window mode lost in " + name)
	assert(loaded_video.windowed_size == Vector2i(1280, 720), "Windowed size lost in " + name)
	var loaded_camera: CameraSettings = CameraSettings.new()
	loaded_camera.read_from(reparsed, "camera")
	assert(loaded_camera.gamepad_invert_y, "Camera invert lost in " + name)
	var loaded_hud: HUDSettings = HUDSettings.new()
	loaded_hud.read_from(reparsed, "hud")
	assert(not loaded_hud.hud_visible, "HUD visibility lost in " + name)
	var loaded_accessibility: AccessibilitySettings = AccessibilitySettings.new()
	loaded_accessibility.read_from(reparsed, "accessibility")
	assert(loaded_accessibility.grayscale_enabled, "Grayscale lost in " + name)
	assert(not reparsed.has_section("gameplay"), "Empty gameplay group wrote a section in " + name)
	GameplaySettings.new().read_from(reparsed, "gameplay")
	var loaded_bindings: KeyBindingsSettings = KeyBindingsSettings.new()
	loaded_bindings.read_from(reparsed, "key_bindings")
	assert(loaded_bindings.overrides.get(InputActions.JUMP, KEY_NONE) == KEY_Y, "Key binding lost in " + name)


func _test_rejects_invalid_values() -> void:
	var config: ConfigFile = ConfigFile.new()
	config.set_value("audio", "volume_music", "loud")
	config.set_value("audio", "volume_effects", 5.0)
	config.set_value("audio", "volume_ui", 1)
	config.set_value("video", "window_mode", 99)
	config.set_value("video", "windowed_size", Vector2i(-1, 720))
	config.set_value("video", "brightness", NAN)
	config.set_value("video", "fps_limit", 500)
	config.set_value("camera", "camera_fov", INF)
	config.set_value("camera", "gamepad_sensitivity", 0.0)
	config.set_value("key_bindings", "jump", "NotAKey")

	var audio: AudioSettings = AudioSettings.new()
	audio.read_from(config, "audio")
	assert(is_equal_approx(audio.volume_music, AudioSettings.DEFAULT_VOLUME), "Wrong type accepted in " + name)
	assert(is_equal_approx(audio.volume_effects, AudioSettings.DEFAULT_VOLUME), "Out of range volume accepted in " + name)
	assert(is_equal_approx(audio.volume_ui, 1.0), "Integer volume rejected in " + name)

	var video: VideoSettings = VideoSettings.new()
	var default_video: VideoSettings = VideoSettings.new()
	video.read_from(config, "video")
	assert(video.window_mode == default_video.window_mode, "Invalid enum value accepted in " + name)
	assert(video.windowed_size == default_video.windowed_size, "Negative window size accepted in " + name)
	assert(is_equal_approx(video.brightness, default_video.brightness), "NaN brightness accepted in " + name)
	assert(video.fps_limit == 500, "Custom FPS cap above presets rejected despite or_greater in " + name)
	var negative_fps: ConfigFile = ConfigFile.new()
	negative_fps.set_value("video", "fps_limit", -1)
	var negative_fps_video: VideoSettings = VideoSettings.new()
	negative_fps_video.read_from(negative_fps, "video")
	assert(negative_fps_video.fps_limit == default_video.fps_limit, "Negative FPS cap accepted in " + name)

	var camera: CameraSettings = CameraSettings.new()
	var default_camera: CameraSettings = CameraSettings.new()
	camera.read_from(config, "camera")
	assert(is_equal_approx(camera.camera_fov, default_camera.camera_fov), "Infinite FOV accepted in " + name)
	assert(is_equal_approx(camera.gamepad_sensitivity, default_camera.gamepad_sensitivity), "Dead gamepad sensitivity accepted in " + name)

	var bindings: KeyBindingsSettings = KeyBindingsSettings.new()
	bindings.read_from(config, "key_bindings")
	assert(bindings.overrides.is_empty(), "Unknown key name accepted in " + name)


func _test_key_bindings_text_format() -> void:
	var config: ConfigFile = ConfigFile.new()
	var bindings: KeyBindingsSettings = KeyBindingsSettings.new()
	bindings.overrides[InputActions.JUMP] = KEY_SPACE
	bindings.overrides[InputActions.ATTACK] = KEY_NONE
	bindings.write_to(config, "key_bindings")
	assert(config.encode_to_text().contains("jump=\"Space\""), "Key binding not saved as readable key name in " + name)
	assert(not config.has_section_key("key_bindings", "attack"), "Unnamed key written as empty binding in " + name)
