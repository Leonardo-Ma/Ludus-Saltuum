extends Node

## Loads and applies settings on startup
## All read and write passes here [br]
## Persists to one player-editable ConfigFile, one section per [GameSettings] group

signal gameplay_settings_changed
signal audio_settings_changed
signal hud_settings_changed
signal camera_settings_changed
signal video_settings_changed
signal accessibility_settings_changed
signal key_bindings_settings_changed

signal settings_reset

enum SettingsSection {
	NONE = 0,
	GAMEPLAY = 1,
	AUDIO = 2,
	HUD = 3,
	CAMERA = 4,
	VIDEO = 5,
	ACCESSIBILITY = 6,
	KEY_BINDINGS = 7,
	GAMEPAD_BINDINGS = 8,
}

const SETTINGS_PATH: String = "user://settings.cfg"

## Seconds without size change before a window resize counts as finished
const _WINDOW_RESIZE_SETTLE_TIME: float = 0.5
## Seconds without further edits before changes from [method mark_changed] are written
const _SAVE_SETTLE_TIME: float = 1.0

var settings: GameSettings = GameSettings.new()

## Not user-configurable, infrastructure the video settings are applied onto
var environment: Environment = preload("uid://dsshmu8vrps28")

var _resize_settle_timer: Timer
var _save_settle_timer: Timer
var _has_unsaved_changes: bool = false


func _ready() -> void:
	# TODO Move timer to respective UI resize code?
	_resize_settle_timer = Timer.new()
	_resize_settle_timer.one_shot = true
	_resize_settle_timer.wait_time = _WINDOW_RESIZE_SETTLE_TIME
	_resize_settle_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_resize_settle_timer.timeout.connect(_on_window_resize_settled)
	add_child(_resize_settle_timer)

	# Always processes, settings are edited while tree is paused
	_save_settle_timer = Timer.new()
	_save_settle_timer.one_shot = true
	_save_settle_timer.wait_time = _SAVE_SETTLE_TIME
	_save_settle_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_save_settle_timer.timeout.connect(commit_changes)
	add_child(_save_settle_timer)

	get_window().size_changed.connect(_on_window_size_changed)

	_load()
	apply_all()


func _exit_tree() -> void:
	# Quit while settings screen is still open
	commit_changes()


#region Apply and Reset
func apply_all() -> void:
	apply_gameplay()
	apply_audio()
	apply_hud()
	apply_camera()
	apply_window()
	apply_video()
	apply_accessibility()
	apply_key_bindings()


func apply_gameplay() -> void:
	gameplay_settings_changed.emit()


func apply_audio() -> void:
	AudioManager.set_bus_volume_from_slider(AudioManager.SoundBus.MASTER, settings.audio.volume_master)
	AudioManager.set_bus_volume_from_slider(AudioManager.SoundBus.MUSIC, settings.audio.volume_music)
	AudioManager.set_bus_volume_from_slider(AudioManager.SoundBus.SFX, settings.audio.volume_effects)
	AudioManager.set_bus_volume_from_slider(AudioManager.SoundBus.UI, settings.audio.volume_ui)

	audio_settings_changed.emit()


func apply_hud() -> void:
	hud_settings_changed.emit()


func apply_camera() -> void:
	camera_settings_changed.emit()


## Window mode and size only. Kept separate from video so brightness/vsync/fps changes don't interfere resize or force a mode/size reset
func apply_window() -> void:
	var window: Window = get_window()
	DisplayServer.window_set_mode(settings.video.window_mode)

	if settings.video.window_mode == DisplayServer.WINDOW_MODE_WINDOWED:
		window.borderless = false
		window.size = settings.video.windowed_size
	elif settings.video.window_mode == DisplayServer.WINDOW_MODE_MAXIMIZED:
		window.borderless = false

	video_settings_changed.emit()


func apply_video() -> void:
	environment.adjustment_brightness = settings.video.brightness
	#environment.adjustment_contrast = settings.video.contrast
	#environment.adjustment_saturation = settings.video.saturation
	DisplayServer.window_set_vsync_mode(settings.video.vsync_mode)

	Engine.max_fps = settings.video.fps_limit

	video_settings_changed.emit()


func apply_accessibility() -> void:
	accessibility_settings_changed.emit()


func apply_key_bindings() -> void:
	key_bindings_settings_changed.emit()


func reset_to_default(section: SettingsSection = SettingsSection.NONE) -> void:
	match section:
		SettingsSection.NONE:
			settings = GameSettings.new()
			apply_all()
		SettingsSection.GAMEPLAY:
			settings.gameplay = GameplaySettings.new()
			apply_gameplay()
		SettingsSection.AUDIO:
			settings.audio = AudioSettings.new()
			apply_audio()
		SettingsSection.HUD:
			settings.hud = HUDSettings.new()
			apply_hud()
		SettingsSection.CAMERA:
			settings.camera = CameraSettings.new()
			apply_camera()
		SettingsSection.VIDEO:
			settings.video = VideoSettings.new()
			apply_window()
			apply_video()
		SettingsSection.ACCESSIBILITY:
			settings.accessibility = AccessibilitySettings.new()
			apply_accessibility()
		SettingsSection.KEY_BINDINGS:
			settings.key_bindings = KeyBindingsSettings.new()
			apply_key_bindings()
		SettingsSection.GAMEPAD_BINDINGS:
			settings.gamepad_bindings = KeyBindingsSettings.new(InputBindingCodec.Scheme.GAMEPAD)
			apply_key_bindings()

	settings_reset.emit()
	save()
#endregion


#region HUD
func set_hud_visible(visible: bool) -> void:
	if settings.hud.hud_visible == visible:
		return
	settings.hud.hud_visible = visible
	save()
	hud_settings_changed.emit()
#endregion


#region Audio
func set_audio_volume(bus: AudioManager.SoundBus, volume: float) -> void:
	assert(AudioManager.BUS_NAMES.has(bus), "Invalid audio bus in " + name)
	assert(settings.audio != null, "Missing audio settings in " + name)
	AudioManager.set_bus_volume_from_slider(bus, volume)

	match bus:
		AudioManager.SoundBus.MASTER:
			settings.audio.volume_master = volume
		AudioManager.SoundBus.MUSIC:
			settings.audio.volume_music = volume
		AudioManager.SoundBus.SFX:
			settings.audio.volume_effects = volume
		AudioManager.SoundBus.UI:
			settings.audio.volume_ui = volume

	mark_changed()
	audio_settings_changed.emit()
#endregion


#region Camera
## Clamped to [CameraSettings] limits, shared by settings slider and in-game zoom
func set_camera_distance(distance: float) -> void:
	var new_distance: float = clampf(distance, CameraSettings.MIN_CAMERA_DISTANCE, CameraSettings.MAX_CAMERA_DISTANCE)
	if is_equal_approx(settings.camera.camera_distance, new_distance):
		return
	settings.camera.camera_distance = new_distance
	mark_changed()
	apply_camera()
#endregion


#region Video
func set_windowed_size(size: Vector2i) -> void:
	settings.video.windowed_size = size

	if settings.video.window_mode == DisplayServer.WINDOW_MODE_WINDOWED:
		get_window().size = size

	save()
	video_settings_changed.emit()


func get_windowed_resolutions() -> Array[Vector2i]:
	var screen_size: Vector2i = DisplayServer.screen_get_size(get_window().current_screen)
	var resolutions: Array[Vector2i] = []

	for resolution: Vector2i in VideoSettings.WINDOWED_RESOLUTIONS:
		if resolution.x <= screen_size.x and resolution.y <= screen_size.y:
			resolutions.append(resolution)

	var current_size: Vector2i = settings.video.windowed_size
	if current_size.x > 0 and current_size.y > 0:
		if current_size.x <= screen_size.x and current_size.y <= screen_size.y:
			if not resolutions.has(current_size):
				resolutions.append(current_size)

	return resolutions


func get_current_display_resolution() -> Vector2i:
	return DisplayServer.screen_get_size(get_window().current_screen)


func is_windowed_resolution_editable() -> bool:
	return settings.video.window_mode == DisplayServer.WINDOW_MODE_WINDOWED


func _on_window_size_changed() -> void:
	_resize_settle_timer.start()


# TODO BUG This fails if windowed but maximized. Also doesn't properly recognize screen resolution limits
## Commits and persists window size only once resizing stopped and window is actually windowed
func _on_window_resize_settled() -> void:
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return

	var new_size: Vector2i = get_window().size
	if settings.video.windowed_size == new_size:
		return

	settings.video.windowed_size = new_size
	save()
	video_settings_changed.emit()
#endregion


#region Save and Load
## For continuous edits (slider drag...), written once by [method commit_changes] instead of every step [br]
## Also written once edits settle, so crash with settings screen still open keeps them
func mark_changed() -> void:
	_has_unsaved_changes = true
	_save_settle_timer.start()


## Writes edits pending from [method mark_changed]
func commit_changes() -> void:
	if _has_unsaved_changes:
		save()


func save() -> void:
	_save_settle_timer.stop()
	var config: ConfigFile = ConfigFile.new()
	var sections: Dictionary[String, SettingsGroup] = _get_sections()
	for section: String in sections:
		sections[section].write_to(config, section)

	var error: Error = config.save(SETTINGS_PATH)
	# Failed write stays pending so next commit retries it
	_has_unsaved_changes = error != OK
	if error != OK:
		push_error("Failed to save settings (%d) in %s" % [error, name])


func _load() -> void:
	var config: ConfigFile = ConfigFile.new()
	var error: Error = config.load(SETTINGS_PATH)
	if error == ERR_FILE_NOT_FOUND:
		return
	if error != OK:
		push_warning("Unreadable settings file (%d), defaults kept in %s" % [error, name])
		return

	var sections: Dictionary[String, SettingsGroup] = _get_sections()
	for section: String in sections:
		sections[section].read_from(config, section)


## Section names are the file's public format, renaming one resets that group for players
func _get_sections() -> Dictionary[String, SettingsGroup]:
	return {
		"gameplay": settings.gameplay,
		"audio": settings.audio,
		"hud": settings.hud,
		"camera": settings.camera,
		"video": settings.video,
		"accessibility": settings.accessibility,
		"key_bindings": settings.key_bindings,
		"gamepad_bindings": settings.gamepad_bindings,
	}
#endregion
