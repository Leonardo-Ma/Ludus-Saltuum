# TODO Improve this garbage
extends StaticBody3D

## Runs disappearance and reappearance when a controlled body steps onto platform

@export var fade_in_seconds: int = 2
@export var fade_out_seconds: int = 4

var _is_cycle_running: bool = false

@onready var surface: Area3D = $Surface
@onready var body_collision: CollisionShape3D = $CollisionShape3D
@onready var _mesh: MeshInstance3D = %StonePlatform_Cylinder
@onready var _debris: CPUParticles3D = %CrumbleDebris
@onready var _crumble_material: ShaderMaterial = _mesh.get_surface_override_material(0)
@onready var _original_overlay: Material = _mesh.material_overlay
@onready var _white_overlay: StandardMaterial3D = _create_white_overlay()


func _ready() -> void:
	assert(_crumble_material != null, "%s requires a crumble material on its mesh" % name)
	surface.body_entered.connect(_on_character_step)


#region Platform cycle

# TODO Check if async await is best approach
func _on_character_step(body: Node3D) -> void:
	if !body.is_in_group(Groups.CONTROLLED) or _is_cycle_running:
		return
	_is_cycle_running = true
	surface.set_deferred("monitoring", false)
	await _play_crack_warning(float(fade_out_seconds))
	disable()
	_debris.restart()
	_crumble_material.set_shader_parameter(&"crumble_progress", 0.0)
	await get_tree().create_timer(fade_in_seconds, false).timeout
	surface.set_deferred("monitoring", true)
	body_collision.disabled = false # collision before visual — no texture visible yet
	await _play_appear_effect(float(fade_in_seconds))
	_mesh.material_overlay = _original_overlay
	_is_cycle_running = false


func enable() -> void:
	_mesh.material_overlay = _original_overlay
	visible = true
	_mesh.visible = true
	body_collision.disabled = false


func disable() -> void:
	_mesh.visible = false
	body_collision.disabled = true

#endregion


#region Visual effects

func _play_crack_warning(duration: float) -> void:
	var tween: Tween = create_tween()
	tween.tween_property(_crumble_material, ^"shader_parameter/crumble_progress", 1.0, duration) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tween.finished


func _play_appear_effect(duration: float) -> void:
	# White overlay starts fully opaque (platform hidden), fades to reveal
	_white_overlay.albedo_color = Color.WHITE
	_mesh.material_overlay = _white_overlay
	_mesh.visible = true
	var tween: Tween = create_tween()
	tween.tween_property(_white_overlay, "albedo_color:a", 0.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await tween.finished


func _create_white_overlay() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.WHITE
	return material

#endregion
