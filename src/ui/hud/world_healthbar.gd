class_name WorldHealthbar
extends Sprite3D

## Shows a world-space health bar only while its entity is hurt or the death effect plays

@export var healthbar: HealthbarView

var _viewport: SubViewport


func _ready() -> void:
	if healthbar == null:
		return
	_viewport = healthbar.get_viewport()
	healthbar.changed.connect(_refresh_visibility)
	healthbar.value_changed.connect(_refresh_visibility.unbind(1))
	healthbar.shatter_overlay.visibility_changed.connect(_refresh_visibility)
	_refresh_visibility()


func _refresh_visibility() -> void:
	var is_hurt: bool = healthbar.value > healthbar.min_value and healthbar.value < healthbar.max_value
	var show_bar: bool = is_hurt or healthbar.shatter_overlay.visible
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if show_bar else SubViewport.UPDATE_DISABLED
	visible = show_bar
