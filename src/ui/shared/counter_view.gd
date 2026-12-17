class_name CounterView
extends HBoxContainer

## Shows integer count, flashes green on gain and red on loss while icon wiggles

@export var _counter_label: Label
@export var _counter_icon: TextureRect

var _current_count: int = 0
var _tween: Tween


func _ready() -> void:
	# Pivots follow layout, a size read before first layout pass would be zero
	_counter_label.resized.connect(_center_pivot.bind(_counter_label))
	_counter_icon.resized.connect(_center_pivot.bind(_counter_icon))
	_center_pivot(_counter_label)
	_center_pivot(_counter_icon)


## Shows count without animation, for first or rebound data
func display_count(count: int) -> void:
	_stop_change_animation()
	_set_count(count)


## Shows count and animates direction of change, unchanged count stays still
func change_count(count: int) -> void:
	var count_diff: int = count - _current_count
	if count_diff == 0:
		return
	_set_count(count)
	_play_change_animation(Color.GREEN if count_diff > 0 else Color.RED)


func _set_count(count: int) -> void:
	_current_count = count
	_counter_label.text = str(count)


func _center_pivot(control: Control) -> void:
	control.pivot_offset = control.size / 2.0


func _stop_change_animation() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_counter_label.scale = Vector2.ONE
	_counter_label.modulate = Color.WHITE
	_counter_icon.rotation = 0.0


func _play_change_animation(target_color: Color) -> void:
	# Consecutive changes restart from rest pose instead of stacking tweens
	_stop_change_animation()

	_tween = create_tween().set_parallel(true)

	_counter_label.modulate = target_color
	_tween.tween_property(_counter_label, "modulate", Color.WHITE, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_property(_counter_label, "scale", Vector2(1.5, 1.5), 0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_counter_label, "scale", Vector2.ONE, 0.2).set_delay(0.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	_tween.tween_property(_counter_icon, "rotation", deg_to_rad(15), 0.05).set_trans(Tween.TRANS_SINE)
	_tween.tween_property(_counter_icon, "rotation", deg_to_rad(-15), 0.1).set_delay(0.05).set_trans(Tween.TRANS_SINE)
	_tween.tween_property(_counter_icon, "rotation", 0.0, 0.05).set_delay(0.15).set_trans(Tween.TRANS_SINE)
