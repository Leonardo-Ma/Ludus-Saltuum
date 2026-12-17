extends SettingSlider

## HSlider bound to AudioManager category bus. Set category in Inspector

@export_category("Audio")
@export var bus: AudioManager.SoundBus = AudioManager.SoundBus.UNASSIGNED


func _slider_ready() -> void:
	if not AudioManager.BUS_NAMES.has(bus):
		editable = false

	SettingsManager.audio_settings_changed.connect(_sync)


func _format_readout(slider_value: float) -> String:
	return "%d%%" % roundi(slider_value * 100.0)


func _write_setting(new_value: float) -> void:
	SettingsManager.set_audio_volume(bus, new_value)


func _read_setting() -> float:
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
