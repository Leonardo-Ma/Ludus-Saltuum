@tool
class_name ScreenTransitionPreset
extends Resource

## Reusable data container defining visual and timing parameters for screen transitions

enum Shape {
	TEXTURE = 0,
	DIAMOND = 1,
	CIRCLE = 2,
	TRIANGLE = 3,
}

@export_category("Transition Preset")

@export_group("Timing")
## Cover or reveal length in seconds
@export_range(0.05, 5.0, 0.05) var duration: float = 0.5
## Easing curve for cover phase, linear if unset
@export var ease_in_curve: Curve
## Easing curve for reveal phase, linear if unset
@export var ease_out_curve: Curve
## Flips gradient direction during reveal phase
@export var invert_on_reveal: bool = true

@export_group("Appearance")
## Fill color of transition overlay
@export var base_color: Color = Color.BLACK
## Transition band width across gradient progression
@export_range(0.001, 2.0, 0.001) var width: float = 0.4

@export_group("Gradient")
## Red-channel wipe map, darker pixels fill first
@export var gradient_texture: Texture2D
## Scales gradient UVs by viewport aspect ratio
@export var gradient_fixed: bool = false
## Sweep direction for geometric shapes in screen coordinates
@export var sweep_direction: Vector2 = Vector2.RIGHT
## Allows respawn to pick either sweep direction
@export var randomize_sweep_direction: bool = false

@export_group("Shape")
@export var shape: Shape = Shape.TEXTURE
## Tiled red-channel mask shaping transition cells
@export var shape_texture: Texture2D
## Tile repetitions across horizontal axis
@export_range(1.0, 128.0, 0.5) var shape_tiling: float = 32.0
## Tile rotation angle in degrees
@export_range(-180.0, 180.0, 0.1) var shape_rotation: float = 0.0
## Continuous tile scroll velocity
@export var shape_scroll: Vector2 = Vector2.ZERO
## Edge softness around shape mask cutoff
@export_range(0.0, 1.0, 0.01) var shape_feathering: float = 0.0
## Cutoff offset controlling shape mask coverage
@export_range(0.0, 2.0, 0.01) var shape_threshold: float = 1.0


## Applies stored preset uniforms onto target ShaderMaterial
func apply_to_material(shader_material: ShaderMaterial, invert_direction: bool = false) -> void:
	shader_material.set_shader_parameter(&"base_color", base_color)
	shader_material.set_shader_parameter(&"width", width)
	shader_material.set_shader_parameter(&"invert", invert_direction)
	shader_material.set_shader_parameter(&"gradient_texture", gradient_texture)
	shader_material.set_shader_parameter(&"gradient_fixed", gradient_fixed)
	shader_material.set_shader_parameter(&"sweep_direction", sweep_direction)
	shader_material.set_shader_parameter(&"shape", shape)
	shader_material.set_shader_parameter(&"shape_texture", shape_texture)
	shader_material.set_shader_parameter(&"shape_tiling", shape_tiling)
	shader_material.set_shader_parameter(&"shape_rotation", shape_rotation)
	shader_material.set_shader_parameter(&"shape_scroll", shape_scroll)
	shader_material.set_shader_parameter(&"shape_feathering", shape_feathering)
	shader_material.set_shader_parameter(&"shape_threshold", shape_threshold)
