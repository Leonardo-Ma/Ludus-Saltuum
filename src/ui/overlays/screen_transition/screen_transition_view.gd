@tool
class_name ScreenTransitionView
extends ColorRect

## Drives full-screen transition shader using preset resources

signal transition_covered
signal transition_finished

@export_group("Editor Preview")
@export var preview_preset: ScreenTransitionPreset:
	set(value):
		preview_preset = value
		_update_editor_preview()
@export_tool_button("Preview Transition", "Play") var preview_transition_action: Callable = _preview_full_transition
@export_range(0.0, 3.0, 0.05) var preview_hold_duration: float = 0.25
@export_range(0.0, 1.0, 0.01) var preview_factor: float = 0.0:
	set(value):
		preview_factor = value
		_update_editor_preview()

var _factor: float = 0.0
var _tween: Tween

@onready var _shader_material: ShaderMaterial = material if material is ShaderMaterial else null


func _ready() -> void:
	resized.connect(_on_rect_resized)
	_on_rect_resized()
	_update_editor_preview()


func _on_rect_resized() -> void:
	if _shader_material != null:
		_shader_material.set_shader_parameter(&"node_resolution", size)


#region Playback
## Plays cover wipe until screen is fully opaque
func cover(
	preset: ScreenTransitionPreset,
	duration_override: float = -1.0,
	reverse_direction: bool = false,
	pause_mode: Tween.TweenPauseMode = Tween.TWEEN_PAUSE_PROCESS,
) -> void:
	if preset == null or _shader_material == null:
		return

	preset.apply_to_material(_shader_material, reverse_direction)
	visible = true
	var duration: float = duration_override if duration_override >= 0.0 else preset.duration
	_play_factor_tween(_factor, 1.0, duration, preset.ease_in_curve, transition_covered.emit, pause_mode)


## Plays reveal wipe until screen is fully visible
func reveal(
	preset: ScreenTransitionPreset,
	duration_override: float = -1.0,
	reverse_direction: bool = false,
	pause_mode: Tween.TweenPauseMode = Tween.TWEEN_PAUSE_PROCESS,
) -> void:
	if preset == null or _shader_material == null:
		return

	preset.apply_to_material(_shader_material, reverse_direction != preset.invert_on_reveal)
	visible = true
	var duration: float = duration_override if duration_override >= 0.0 else preset.duration
	_play_factor_tween(1.0, 0.0, duration, preset.ease_out_curve, _on_reveal_completed, pause_mode)


## Stops active transition and hides overlay immediately
func reset_immediate() -> void:
	_kill_active_tween()
	_set_shader_factor(0.0)
	visible = false


func _on_reveal_completed() -> void:
	visible = false
	transition_finished.emit()
#endregion


#region Editor preview
func _notification(what: int) -> void:
	if not Engine.is_editor_hint() or not is_node_ready():
		return
	match what:
		NOTIFICATION_EDITOR_PRE_SAVE:
			reset_immediate()
		NOTIFICATION_EDITOR_POST_SAVE:
			_reset_editor_preview()


func _preview_full_transition() -> void:
	if not Engine.is_editor_hint():
		return
	if preview_preset == null or _shader_material == null:
		push_warning("%s: Assign a preview preset and shader material before previewing transition" % name)
		return

	_kill_active_tween()
	preview_preset.apply_to_material(_shader_material)
	visible = true
	_set_shader_factor(0.0)
	_tween = create_tween()
	_queue_factor_tween(0.0, 1.0, preview_preset.duration, preview_preset.ease_in_curve)
	_tween.tween_interval(preview_hold_duration)
	_tween.tween_callback(preview_preset.apply_to_material.bind(_shader_material, preview_preset.invert_on_reveal))
	_queue_factor_tween(1.0, 0.0, preview_preset.duration, preview_preset.ease_out_curve)
	_tween.finished.connect(_reset_editor_preview, CONNECT_ONE_SHOT)


func _update_editor_preview() -> void:
	if Engine.is_editor_hint() and is_node_ready():
		_kill_active_tween()
		_reset_editor_preview()


func _reset_editor_preview() -> void:
	if preview_preset != null and _shader_material != null:
		preview_preset.apply_to_material(_shader_material)
	_set_shader_factor(preview_factor)
	visible = preview_factor > 0.0 and preview_preset != null and _shader_material != null
#endregion


#region Tween
func _set_shader_factor(value: float) -> void:
	_factor = clampf(value, 0.0, 1.0)
	if _shader_material != null:
		_shader_material.set_shader_parameter(&"factor", _factor)


func _kill_active_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()


func _play_factor_tween(
	from_value: float,
	to_value: float,
	duration: float,
	curve: Curve,
	on_done: Callable,
	pause_mode: Tween.TweenPauseMode,
) -> void:
	_kill_active_tween()
	if duration <= 0.0 or from_value == to_value:
		_set_shader_factor(to_value)
		on_done.call()
		return

	_set_shader_factor(from_value)
	_tween = create_tween().set_pause_mode(pause_mode)
	_queue_factor_tween(from_value, to_value, duration, curve)
	_tween.finished.connect(on_done, CONNECT_ONE_SHOT)


func _queue_factor_tween(from_value: float, to_value: float, duration: float, curve: Curve) -> void:
	_tween.tween_method(_apply_curved_factor.bind(from_value, to_value, curve), 0.0, 1.0, duration)


func _apply_curved_factor(t: float, from_value: float, to_value: float, curve: Curve) -> void:
	var sampled_t: float = curve.sample_baked(t) if curve != null and t > 0.0 and t < 1.0 else t
	_set_shader_factor(lerpf(from_value, to_value, sampled_t))
#endregion
