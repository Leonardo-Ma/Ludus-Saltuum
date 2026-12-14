shader_type spatial;

uniform vec4 stone_color : source_color = vec4(1.0);
uniform float crumble_progress : hint_range(0.0, 1.0) = 0.0;

const float CHIP_DENSITY = 14.0;

varying vec2 platform_position;

vec2 chip_seed(vec2 cell) {
	vec2 seed = vec2(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)));
	return fract(sin(seed) * 43758.5453);
}

float distance_to_crack(vec2 position) {
	vec2 cell = floor(position);
	float nearest = 8.0;
	float second_nearest = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 neighbor = cell + vec2(float(x), float(y));
			vec2 center = neighbor + mix(vec2(0.2), vec2(0.8), chip_seed(neighbor));
			vec2 offset = position - center;
			float distance_squared = dot(offset, offset);
			if (distance_squared < nearest) {
				second_nearest = nearest;
				nearest = distance_squared;
			} else {
				second_nearest = min(second_nearest, distance_squared);
			}
		}
	}
	return sqrt(second_nearest) - sqrt(nearest);
}

void vertex() {
	platform_position = VERTEX.xz;
}

void fragment() {
	ALBEDO = stone_color.rgb;
	if (crumble_progress > 0.0) {
		float seam_distance = distance_to_crack(platform_position * CHIP_DENSITY);
		float crack_width = mix(0.015, 0.14, crumble_progress);
		float crack = crumble_progress * (1.0 - smoothstep(crack_width, crack_width + 0.055, seam_distance));
		ALBEDO *= mix(1.0, 0.42, crack);
	}
}
