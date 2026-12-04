class_name GrappleVisual
extends Node3D

## Render input prompt and the rope to bar

const PROMPT_RISE: float = 0.24
const PROMPT_DURATION: float = 0.18
const DISABLED_TINT: Color = Color(0.69, 0.69, 0.69, 0.66)

var _prompt_tween: Tween
var _prompt_tint: Color = Color.WHITE
var _prompt_opacity: float = 1.0

@onready var _prompt: Sprite3D = %Prompt
@onready var _viewport: SubViewport = %PromptViewport
@onready var _hook: MeshInstance3D = %Hook
@onready var _rope: MeshInstance3D = %Rope


#region Prompt
func _ready() -> void:
	_prompt.texture = _viewport.get_texture()


func show_prompt(anchor: Vector3, enabled: bool, animate: bool) -> void:
	_prompt_tint = Color.WHITE if enabled else DISABLED_TINT
	_prompt.show()
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	if animate:
		if _prompt_tween != null:
			_prompt_tween.kill()
		_prompt.global_position = anchor - Vector3.UP * PROMPT_RISE
		_prompt.reset_physics_interpolation()
		_set_prompt_opacity(0.0)
		_prompt_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_prompt_tween.tween_property(_prompt, ^"global_position", anchor, PROMPT_DURATION)
		_prompt_tween.tween_method(_set_prompt_opacity, 0.0, 1.0, PROMPT_DURATION)
	else:
		_set_prompt_opacity(_prompt_opacity)


func hide_prompt() -> void:
	if _prompt_tween != null:
		_prompt_tween.kill()
	_prompt.hide()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _set_prompt_opacity(opacity: float) -> void:
	_prompt_opacity = opacity
	_prompt.modulate = Color(_prompt_tint, _prompt_tint.a * opacity)
#endregion


#region Hook and rope
func show_line(start: Vector3, end: Vector3) -> void:
	var direction: Vector3 = end - start
	var length: float = direction.length()
	if is_zero_approx(length):
		hide_line()
		return
	var orientation: Basis = Basis(Quaternion(Vector3.UP, direction / length))
	_hook.global_transform = Transform3D(orientation, end)
	_rope.global_transform = Transform3D(orientation.scaled_local(Vector3(1.0, length, 1.0)), start.lerp(end, 0.5))
	if not _hook.visible:
		_hook.reset_physics_interpolation()
		_rope.reset_physics_interpolation()
		_hook.show()
		_rope.show()


func hide_line() -> void:
	_hook.hide()
	_rope.hide()
#endregion
