extends ProjectTest

const SHORT_SOUND: AudioStream = preload("uid://ssx21t0ynnox") # rollover3.wav
const PAUSE_MARGIN: float = 0.1


## Run audio tests on demand through the test runner
func run_tests() -> void:
	print("\n========== AUDIO SYSTEM TEST ==========")

	_test_audio_buses()
	_test_volume_controls()
	_test_volume_slider_curve()
	_test_audio_settings_serialization()
	await _test_positional_pause_and_reuse()
	_test_positional_cap()

	print("========== ✅ AUDIO ==========\n")


# ============== INDIVIDUAL TESTS ==============
func _test_audio_buses() -> void:
	var required_buses: Array[String] = ["Master", "Music", "SFX", "UI"]

	var bus_indices: Dictionary = { }
	for i: int in range(AudioServer.get_bus_count()):
		bus_indices[AudioServer.get_bus_name(i)] = i

	for bus_name: String in required_buses:
		assert(bus_name in bus_indices, "Audio bus '%s' not found! Check AudioBusLayout (uid://plxel2xf671u)" % bus_name)
		assert(not AudioServer.is_bus_mute(bus_indices[bus_name]), "Audio bus '%s' is muted." % bus_name)

	var music_idx: int = bus_indices["Music"]
	assert(AudioServer.get_bus_send(music_idx) == "Master", "Music bus should send to Master bus.")

	print("✅ Audio buses")


func _test_volume_controls() -> void:
	var categories: Array[Dictionary] = [
		{ "enum": AudioManager.SoundBus.MASTER, "bus": "Master" },
		{ "enum": AudioManager.SoundBus.MUSIC, "bus": "Music" },
		{ "enum": AudioManager.SoundBus.SFX, "bus": "SFX" },
		{ "enum": AudioManager.SoundBus.UI, "bus": "UI" },
	]

	for cat: Dictionary in categories:
		var original_volume: float = AudioManager.get_bus_volume(cat.enum)
		var test_volume: float = -20.0

		AudioManager.set_bus_volume(cat.enum, test_volume)
		var new_volume: float = AudioManager.get_bus_volume(cat.enum)

		assert(abs(new_volume - test_volume) < 0.1, "Volume control broken for bus %s" % cat.bus)

		AudioManager.set_bus_volume(cat.enum, original_volume)

	AudioManager.mute_all()
	var master_idx: int = AudioServer.get_bus_index("Master")
	assert(AudioServer.is_bus_mute(master_idx), "mute_all() didn't mute Master bus")

	AudioManager.unmute_all()
	assert(not AudioServer.is_bus_mute(master_idx), "unmute_all() didn't unmute Master bus")

	print("✅ Volume controls")


func _test_volume_slider_curve() -> void:
	var buses: Array[AudioManager.SoundBus] = [
		AudioManager.SoundBus.MASTER,
		AudioManager.SoundBus.MUSIC,
		AudioManager.SoundBus.SFX,
		AudioManager.SoundBus.UI,
	]
	var layout: AudioBusLayout = preload("uid://plxel2xf671u") # default_bus_layout.tres
	var master_index: int = AudioServer.get_bus_index("Master")
	var limiter: AudioEffectHardLimiter = AudioServer.get_bus_effect(master_index, 0)
	assert(limiter != null and AudioServer.is_bus_effect_enabled(master_index, 0), "Master limiter inactive in " + name)

	for bus: AudioManager.SoundBus in buses:
		var bus_index: int = AudioServer.get_bus_index(AudioManager.BUS_NAMES[bus])
		var base_db: float = layout.get("bus/%d/volume_db" % bus_index)
		AudioManager.set_bus_volume_from_slider(bus, 0.5)
		assert(is_equal_approx(AudioManager.get_bus_volume(bus), base_db), "Midpoint changed authored mix in " + name)
		AudioManager.set_bus_volume_from_slider(bus, 0.25)
		assert(is_equal_approx(AudioManager.get_bus_volume(bus), base_db + linear_to_db(0.25)), "Lower taper changed in " + name)
		AudioManager.set_bus_volume_from_slider(bus, 1.0)
		if bus == AudioManager.SoundBus.MASTER:
			assert(is_equal_approx(limiter.pre_gain_db, 6.0), "Master boost bypassed limiter in " + name)
			assert(is_equal_approx(AudioManager.get_bus_volume(bus), base_db), "Master fader boosted after limiter in " + name)
		else:
			assert(is_equal_approx(AudioManager.get_bus_volume(bus), base_db + 6.0), "Category boost missing in " + name)
		AudioManager.set_bus_volume_from_slider(bus, 0.0)
		assert(AudioServer.get_bus_volume_linear(bus_index) == 0.0, "Zero slider remained audible in " + name)
		AudioManager.set_bus_volume_from_slider(bus, 0.5)
		assert(is_equal_approx(AudioManager.get_bus_volume(bus), base_db), "Midpoint failed after boost and mute in " + name)

	assert(is_zero_approx(limiter.pre_gain_db), "Master boost persisted at midpoint in " + name)
	SettingsManager.apply_audio()
	print("✅ Volume slider curve")


func _test_positional_pause_and_reuse() -> void:
	var was_paused: bool = get_tree().paused
	get_tree().paused = false
	AudioManager.clear_positional_sounds()
	var players: Array[AudioStreamPlayer3D] = []
	for play: int in 2:
		AudioManager.play_sound(SHORT_SOUND, AudioManager.SoundBus.SFX, Vector3.ZERO)
		var pool: AudioManager.PositionalPool = AudioManager._positional_pools[SHORT_SOUND]
		assert(pool.active.size() == 1 and pool.idle.is_empty(), "Sound is not tracked as active in " + name)
		players.append(pool.active[0])
		# Playback starts on physics step, so pause hits sound that already started
		await _wait_for_player_update()
		get_tree().paused = true
		await _wait_for_sound_length()
		assert(pool.active.size() == 1, "Positional sound finished while paused in " + name)
		get_tree().paused = false
		await _wait_for_sound_length()
		assert(pool.active.is_empty() and pool.idle.size() == 1, "Positional sound did not resume and finish in " + name)
	assert(players[0] == players[1], "Idle player was not reused in " + name)
	get_tree().paused = was_paused
	print("✅ Positional pause and reuse")


## Blocks main thread because audio mixes in wall time, while --fixed-fps runs SceneTreeTimer in simulated time
func _wait_for_sound_length() -> void:
	OS.delay_msec(ceili((SHORT_SOUND.get_length() + PAUSE_MARGIN) * 1000.0))
	await _wait_for_player_update()


## physics_frame fires before nodes process, so second one guarantees full step in between
func _wait_for_player_update() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame


func _test_positional_cap() -> void:
	AudioManager.clear_positional_sounds()
	var plays: Array[Vector3] = []
	var record: Callable = func(_sound: AudioStream, _bus: AudioManager.SoundBus, position: Vector3) -> void:
		plays.append(position)
	AudioManager.sound_played.connect(record)
	for play: int in AudioManager.MAX_ACTIVE_PER_SOUND + 2:
		AudioManager.play_sound(SHORT_SOUND, AudioManager.SoundBus.SFX, Vector3.RIGHT * play)
	AudioManager.sound_played.disconnect(record)
	assert(plays.size() == AudioManager.MAX_ACTIVE_PER_SOUND, "Sound cap allowed %d plays in %s" % [plays.size(), name])
	AudioManager.clear_positional_sounds()
	print("✅ Positional cap")


func _test_audio_settings_serialization() -> void:
	var settings: GameSettings = GameSettings.new()
	var audio: AudioSettings = settings.audio
	assert(
		audio.volume_master == 0.5 and audio.volume_music == 0.5 and audio.volume_effects == 0.5 and audio.volume_ui == 0.5,
		"Audio defaults are not centered in " + name,
	)

	audio.volume_master = 1.0
	audio.volume_music = 0.6
	audio.volume_effects = 0.0
	var current_path: String = "user://current_audio_test.tres"
	var error: Error = ResourceSaver.save(settings, current_path)
	assert(error == OK, "Cannot save audio settings in " + name)
	var saved_settings: GameSettings = ResourceLoader.load(current_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert(saved_settings != null and saved_settings.audio != null, "Cannot load audio settings in " + name)
	var saved_audio: AudioSettings = saved_settings.audio
	assert(saved_audio.volume_master == 1.0 and saved_audio.volume_effects == 0.0, "Saved slider endpoints changed in " + name)
	assert(is_equal_approx(saved_audio.volume_music, 0.6) and saved_audio.volume_ui == 0.5, "Saved slider positions changed in " + name)
	print("✅ Saved audio settings")
