extends HSlider

## HSlider bound to AudioManager category bus. Set category in Inspector

@export_category("Audio")
@export var bus: AudioManager.SoundBus = AudioManager.SoundBus.UNASSIGNED


func _ready() -> void:
	if not AudioManager.BUS_NAMES.has(bus):
		editable = false

	_sync_volume()
	value_changed.connect(_on_volume_changed)
	SettingsManager.audio_settings_changed.connect(_sync_volume)


func _on_volume_changed(new_value: float) -> void:
	SettingsManager.set_audio_volume(bus, new_value)


func _sync_volume() -> void:
	set_value_no_signal(_get_saved_volume())


func _get_saved_volume() -> float:
	var audio: AudioSettings = SettingsManager.settings.audio
	if audio == null:
		return AudioSettings.DEFAULT_VOLUME

	match bus:
		AudioManager.SoundBus.MASTER:
			return audio.volume_master
		AudioManager.SoundBus.MUSIC:
			return audio.volume_music
		AudioManager.SoundBus.SFX:
			return audio.volume_effects
		AudioManager.SoundBus.UI:
			return audio.volume_ui
		_:
			return AudioSettings.DEFAULT_VOLUME
