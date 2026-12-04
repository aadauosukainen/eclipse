shader_type canvas_item;
render_mode unshaded;

uniform float spread : hint_range(0.0, 1.0) = 0.0;
uniform float vignette_progress : hint_range(0.0, 1.0) = 0.0;

float variation(float seed) {
	return fract(sin(seed * 43.17) * 15731.74);
}

vec4 edge_blotches(vec2 point, float edge_length, float seed) {
	if (point.y > 0.20) {
		return vec4(0.0);
	}

	float coverage = 0.0;
	float rim = 0.0;
	float highlight = 0.0;
	float spacing = edge_length / ceil(edge_length / 0.082);
	float edge_position = clamp(point.x / edge_length, 0.0, 1.0);
	float corner = 1.0 - smoothstep(0.0, 0.29, min(edge_position, 1.0 - edge_position));
	for (int row = 0; row < 2; row++) {
		float row_index = float(row);
		float depth = row_index * 0.051;
		if (abs(point.y - depth - corner * row_index * 0.024) > 0.15) {
			continue;
		}
		float stagger = mod(row_index, 2.0) * 0.5;
		float nearest = floor(point.x / spacing - stagger + 0.5);
		for (int neighbor = -1; neighbor <= 1; neighbor++) {
			float column = nearest + float(neighbor);
			float key = seed + column * 1.73 + row_index * 29.6;
			float jitter = variation(key) - 0.5;
			float center_depth = depth + (variation(key + 12.8) - 0.5) * 0.092;
			float column_jitter = jitter * 0.88;
			float center_x = (column + stagger + column_jitter) * spacing;
			float center_position = clamp(center_x / edge_length, 0.0, 1.0);
			float corner_distance = min(center_position, 1.0 - center_position);
			float center_corner = 1.0 - smoothstep(0.0, 0.29, corner_distance);
			center_depth += center_corner * row_index * 0.024;
			float edge_onset = corner_distance * 0.94;
			float onset = min(edge_onset + row_index * 0.055 + variation(key + 27.1) * 0.09, 0.76);
			if (row == 0) {
				center_depth = jitter * 0.02;
				center_x = (column + jitter * 0.24) * spacing;
				onset = edge_onset + variation(key + 27.1) * min(corner_distance, 0.06);
			}
			float appear = smoothstep(onset, onset + 0.24, spread);
			if (appear <= 0.0) {
				continue;
			}

			vec2 center = vec2(center_x, center_depth);
			vec2 radius = vec2(spacing * mix(0.24, 0.78, variation(key + 48.3)), mix(0.018, 0.057, variation(key + 61.2)));
			if (row == 0) {
				radius.x = spacing * 0.91;
				radius.y = max(radius.y, 0.029);
			}
			vec2 local = (point - center) / radius;
			if (dot(local, local) > 1.44) {
				continue;
			}
			float distance_to_center = length(local);
			float angle = atan(local.y, local.x + 0.00001);
			float irregularity = mix(0.045, 0.15, variation(key + 75.4));
			distance_to_center += sin(angle * 3.0 + key) * irregularity + sin(angle * 5.0 - key) * 0.04;

			float skin = (1.0 - smoothstep(0.75, 1.08, distance_to_center)) * appear;
			coverage = max(coverage, skin);
			rim = max(rim, smoothstep(0.41, 0.72, distance_to_center) * skin);
			highlight = max(highlight, (1.0 - smoothstep(0.07, 0.64, length(local + vec2(0.22, 0.24)))) * skin);
		}
	}

	vec3 color = mix(vec3(0.28, 0.023, 0.045), vec3(0.075, 0.004, 0.014), rim);
	color = mix(color, vec3(0.62, 0.16, 0.17), highlight * (1.0 - rim) * 0.75);
	return vec4(color, coverage * 0.56);
}

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 point = UV * vec2(aspect, 1.0);
	vec4 blotches = edge_blotches(point, aspect, 1.0);
	vec4 bottom = edge_blotches(vec2(point.x, 1.0 - point.y), aspect, 24.0);
	vec4 left = edge_blotches(point.yx, 1.0, 47.0);
	vec4 right = edge_blotches(vec2(point.y, aspect - point.x), 1.0, 70.0);
	blotches = bottom.a > blotches.a ? bottom : blotches;
	blotches = left.a > blotches.a ? left : blotches;
	blotches = right.a > blotches.a ? right : blotches;
	float distance_from_center = length((UV - vec2(0.5)) * 2.0);
	float vignette = smoothstep(0.76 - vignette_progress * 0.60, 1.26 - vignette_progress * 0.51, distance_from_center);
	float shade = vignette * vignette_progress * 0.88;
	float opacity = blotches.a + shade * (1.0 - blotches.a);
	vec3 color = (blotches.rgb * blotches.a + vec3(0.018, 0.008, 0.014) * shade * (1.0 - blotches.a)) / max(opacity, 0.0001);
	COLOR = vec4(color, opacity);
}
