extends CheckButton

## Toggles HUD and HUD preview visibility

@export var preview_hud: Control


func _ready() -> void:
	assert(preview_hud != null, "HUDVisibilityToggle: preview_hud not assigned in " + name)
	_on_hud_settings_changed()
	toggled.connect(_on_toggled)
	SettingsManager.hud_settings_changed.connect(_on_hud_settings_changed)


func _on_toggled(toggled_on: bool) -> void:
	SettingsManager.set_hud_visible(toggled_on)


func _on_hud_settings_changed() -> void:
	var hud_visible: bool = SettingsManager.settings.hud.hud_visible
	set_pressed_no_signal(hud_visible)
	preview_hud.visible = hud_visible
