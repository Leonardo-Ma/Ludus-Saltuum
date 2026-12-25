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
	var keyboard_events: Array[InputEvent] = [
		InputBindingCodec.decode("Y", InputBindingCodec.Scheme.KEYBOARD_MOUSE),
		InputBindingCodec.decode("Mouse Middle", InputBindingCodec.Scheme.KEYBOARD_MOUSE),
	]
	bindings.overrides[InputActions.JUMP] = keyboard_events
	bindings.write_to(config, "key_bindings")
	var gamepad_bindings: KeyBindingsSettings = KeyBindingsSettings.new(InputBindingCodec.Scheme.GAMEPAD)
	var gamepad_events: Array[InputEvent] = [InputBindingCodec.decode("Y", InputBindingCodec.Scheme.GAMEPAD)]
	gamepad_bindings.overrides[InputActions.JUMP] = gamepad_events
	gamepad_bindings.write_to(config, "gamepad_bindings")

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
	assert(_get_input_names(loaded_bindings, InputActions.JUMP) == ["Y", "Mouse Middle"], "Key bindings or their slot order lost in " + name)
	var loaded_gamepad_bindings: KeyBindingsSettings = KeyBindingsSettings.new(InputBindingCodec.Scheme.GAMEPAD)
	loaded_gamepad_bindings.read_from(reparsed, "gamepad_bindings")
	assert(_get_input_names(loaded_gamepad_bindings, InputActions.JUMP) == ["Y"], "Gamepad binding lost in " + name)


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
	config.set_value("key_bindings", "attack", "Left Trigger")
	config.set_value("key_bindings", "dash", 5)
	config.set_value("key_bindings", "guard", [])
	config.set_value("key_bindings", "interact", ["NotAKey", 5])
	config.set_value("gamepad_bindings", "jump", "Space")
	config.set_value("gamepad_bindings", "attack", "Mouse Left")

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
	_test_camera_distance_limits()

	var bindings: KeyBindingsSettings = KeyBindingsSettings.new()
	bindings.read_from(config, "key_bindings")
	assert(bindings.overrides.is_empty(), "Unknown key name accepted in " + name)
	var gamepad_bindings: KeyBindingsSettings = KeyBindingsSettings.new(InputBindingCodec.Scheme.GAMEPAD)
	gamepad_bindings.read_from(config, "gamepad_bindings")
	assert(gamepad_bindings.overrides.is_empty(), "Keyboard or mouse input accepted as gamepad binding in " + name)


func _test_camera_distance_limits() -> void:
	var default_distance: float = CameraSettings.new().camera_distance
	var expected_distances: Dictionary[float, float] = {
		CameraSettings.MIN_CAMERA_DISTANCE: CameraSettings.MIN_CAMERA_DISTANCE,
		CameraSettings.MAX_CAMERA_DISTANCE: CameraSettings.MAX_CAMERA_DISTANCE,
		CameraSettings.MIN_CAMERA_DISTANCE - 0.1: default_distance,
		CameraSettings.MAX_CAMERA_DISTANCE + 0.1: default_distance,
	}
	for saved_distance: float in expected_distances:
		var config: ConfigFile = ConfigFile.new()
		config.set_value("camera", "camera_distance", saved_distance)
		var camera: CameraSettings = CameraSettings.new()
		camera.read_from(config, "camera")
		assert(
			is_equal_approx(camera.camera_distance, expected_distances[saved_distance]),
			"Wrong distance read for %s in %s" % [saved_distance, name],
		)


func _test_key_bindings_text_format() -> void:
	var config: ConfigFile = ConfigFile.new()
	var bindings: KeyBindingsSettings = KeyBindingsSettings.new()
	var space_key: InputEventKey = InputEventKey.new()
	space_key.physical_keycode = KEY_SPACE
	var jump_events: Array[InputEvent] = [space_key, InputBindingCodec.decode("Y", InputBindingCodec.Scheme.KEYBOARD_MOUSE)]
	var unnamed_events: Array[InputEvent] = [InputEventKey.new()]
	bindings.overrides[InputActions.JUMP] = jump_events
	bindings.overrides[InputActions.ATTACK] = unnamed_events
	bindings.write_to(config, "key_bindings")
	assert(config.encode_to_text().contains("jump=[\"Space\", \"Y\"]"), "Key bindings not saved as readable key names in " + name)
	assert(not config.has_section_key("key_bindings", "attack"), "Unnamed key written as empty binding in " + name)

	config.clear()
	config.set_value("key_bindings", "jump", "Space")
	config.set_value("key_bindings", "attack", ["NotAKey", "Y"])
	config.set_value("key_bindings", "guard", ["1", "2", "3"])
	bindings.read_from(config, "key_bindings")
	assert(_get_input_names(bindings, InputActions.JUMP) == ["Space"], "Single key without brackets rejected in " + name)
	assert(_get_input_names(bindings, InputActions.ATTACK) == ["Y"], "Invalid key dropped its valid neighbor in " + name)
	assert(_get_input_names(bindings, InputActions.GUARD) == ["1", "2"], "Inputs beyond binding slots accepted in " + name)


func _get_input_names(bindings: KeyBindingsSettings, action: StringName) -> Array:
	var events: Array = bindings.overrides.get(action, [])
	return events.map(InputBindingCodec.encode)
