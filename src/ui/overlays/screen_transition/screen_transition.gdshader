// Godot Transitions by Binbun CC0 - https://binbun3d.itch.io/godot-modular-transitions
// Original shader edited
shader_type canvas_item;

uniform vec4 base_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform vec2 node_resolution = vec2(1920.0, 1080.0);

uniform float factor : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float width : hint_range(0.001, 2.0, 0.001) = 0.4;
uniform bool invert = false;

group_uniforms gradient;
uniform sampler2D gradient_texture : source_color, hint_default_black, filter_linear, repeat_disable;
uniform bool gradient_fixed = false;
uniform vec2 sweep_direction = vec2(1.0, 0.0);

group_uniforms shape;
uniform int shape : hint_enum("Texture", "Diamond", "Circle", "Triangle") = 0;
uniform sampler2D shape_texture : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform float shape_tiling : hint_range(1.0, 128.0, 0.5) = 32.0;
uniform float shape_rotation : hint_range(-180.0, 180.0, 0.1) = 0.0;
uniform vec2 shape_scroll = vec2(0.0);
uniform float shape_feathering : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float shape_threshold : hint_range(0.0, 2.0, 0.01) = 1.0;

const int SHAPE_TEXTURE = 0;
const int SHAPE_DIAMOND = 1;
const int SHAPE_CIRCLE = 2;

vec2 rotate(vec2 point, float angle) {
	mat2 rotation = mat2(
		vec2(cos(angle), sin(angle)),
		vec2(-sin(angle), cos(angle))
	);
	return rotation * point;
}

float band_position(float gradient_value) {
	float safe_width = max(width, 0.001);
	float progress = mix(-safe_width, 1.0, factor);
	float sweep_position = invert ? 1.0 - gradient_value : gradient_value;
	return clamp((sweep_position - progress) / safe_width, 0.0, 1.0);
}

float mask_coverage(float position, float cutoff, float feathering) {
	if (position <= 0.0) {
		return 1.0;
	}
	if (position >= 1.0) {
		return 0.0;
	}
	if (feathering <= 0.0001) {
		return step(position, cutoff);
	}
	return smoothstep(position - feathering, position + feathering, cutoff);
}

float texture_coverage(vec2 uv, float aspect) {
	vec2 aspect_uv = vec2(uv.x, (uv.y - 0.5) * aspect + 0.5);
	float gradient_value = texture(gradient_texture, gradient_fixed ? aspect_uv : uv).r;
	vec2 tile = fract((aspect_uv + TIME * shape_scroll) * shape_tiling);
	vec2 tiled_uv = rotate(tile - 0.5, radians(shape_rotation)) + 0.5;
	float shape_value = 1.0 - texture(shape_texture, tiled_uv).r;
	float half_feather = shape_feathering * 0.5;
	shape_value = mix(half_feather, 1.0 - half_feather, shape_value);
	return mask_coverage(band_position(gradient_value), shape_threshold - shape_value, half_feather);
}

float geometry_coverage(vec2 uv, float aspect) {
	vec2 extent = vec2(1.0, aspect);
	float angle = shape == SHAPE_DIAMOND ? PI * 0.25 : 0.0;
	vec2 grid = rotate(uv * extent * shape_tiling, angle);
	vec2 cell_center = rotate(floor(grid) + 0.5, -angle) / shape_tiling;
	float sweep_extent = dot(abs(sweep_direction), extent);
	float gradient_value = dot(cell_center - extent * 0.5, sweep_direction) / max(sweep_extent, 0.0001) + 0.5;

	vec2 cell_uv = fract(grid);
	vec2 distance_from_center = abs(cell_uv - 0.5);
	float distance_to_shape = (cell_uv.x + cell_uv.y) * 0.5;
	if (shape == SHAPE_DIAMOND) {
		distance_to_shape = max(distance_from_center.x, distance_from_center.y) * 2.0;
	} else if (shape == SHAPE_CIRCLE) {
		distance_to_shape = length(distance_from_center) * sqrt(2.0);
	}
	float antialias_width = length(fwidth(grid));
	return mask_coverage(band_position(clamp(gradient_value, 0.0, 1.0)), distance_to_shape, antialias_width);
}

void fragment() {
	float coverage = 0.0;
	if (factor >= 1.0) {
		coverage = 1.0;
	} else if (factor > 0.0) {
		float aspect = node_resolution.x > 0.0 && node_resolution.y > 0.0 ? node_resolution.y / node_resolution.x : 1.0;
		coverage = shape == SHAPE_TEXTURE ? texture_coverage(UV, aspect) : geometry_coverage(UV, aspect);
	}
	COLOR = vec4(base_color.rgb, base_color.a * coverage);
}
