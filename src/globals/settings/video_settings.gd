class_name VideoSettings
extends SettingsGroup

## Stores video preferences and supported windowed display sizes

const WINDOWED_RESOLUTIONS: Array[Vector2i] = [
	# 16:9
	Vector2i(1280, 720),
	Vector2i(1366, 768),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
	# 16:10
	Vector2i(1280, 800),
	Vector2i(1920, 1200),
	Vector2i(2560, 1600),
	# Ultrawide 21:9
	Vector2i(2560, 1080),
	Vector2i(3440, 1440),
	# Super ultrawide 32:9
	Vector2i(3840, 1080),
	Vector2i(5120, 1440),
]

## Persisted only while window_mode is WINDOWED, switching to fullscreen doesn't overwrite
@export var windowed_size: Vector2i = Vector2i(1920, 1080)

@export var window_mode: DisplayServer.WindowMode = DisplayServer.WINDOW_MODE_FULLSCREEN

@export var vsync_mode: DisplayServer.VSyncMode = DisplayServer.VSYNC_DISABLED

## 0 = unlimited, values above presets allowed for hand-edited custom caps
@export_range(0, 240, 1, "or_greater") var fps_limit: int = 90

@export_range(0.5, 1.5) var brightness: float = 1.0
#@export var contrast: float = 1.0
#@export var saturation: float = 1.0


func _accepts_value(property_name: StringName, value: Variant) -> bool:
	if property_name == &"windowed_size":
		var size: Vector2i = value
		return size.x > 0 and size.y > 0
	return true
