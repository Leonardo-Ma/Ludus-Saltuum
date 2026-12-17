class_name AudioSettings
extends SettingsGroup

## Stores normalized audio slider positions

const DEFAULT_VOLUME: float = 0.5

@export_range(0.0, 1.0) var volume_master: float = DEFAULT_VOLUME
@export_range(0.0, 1.0) var volume_music: float = DEFAULT_VOLUME
@export_range(0.0, 1.0) var volume_effects: float = DEFAULT_VOLUME
@export_range(0.0, 1.0) var volume_ui: float = DEFAULT_VOLUME
