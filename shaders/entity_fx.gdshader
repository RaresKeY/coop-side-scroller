shader_type canvas_item;
render_mode unshaded;
// Compatibility (WebGL 2 / GLES3) pixel-preserving superscale + per-entity
// damage flash (#123) and optional P1-P4 rim tint for instant readability.
uniform vec4 frame_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.96, 0.86, 1.0); // crisp ivory
uniform vec4 rim_color : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_mul : hint_range(0.0, 1.0) = 1.0;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 p = UV / TEXTURE_PIXEL_SIZE - vec2(0.5);
	vec2 blend = clamp((fract(p) - vec2(0.5)) * 8.0 + vec2(0.5), vec2(0.0), vec2(1.0));
	vec2 uv = (floor(p) + vec2(0.5) + blend) * TEXTURE_PIXEL_SIZE;
	vec2 uv_min = frame_bounds.xy + TEXTURE_PIXEL_SIZE * 0.5;
	vec2 uv_max = frame_bounds.zw - TEXTURE_PIXEL_SIZE * 0.5;
	uv = clamp(uv, uv_min, uv_max);
	vec4 tex = texture(TEXTURE, uv) * tint;

	// Cheap 4-neighbor rim detect (clamped inside the active atlas frame).
	float edge = 0.0;
	if (rim_strength > 0.001 && tex.a > 0.1) {
		float a_l = texture(TEXTURE, clamp(uv + vec2(-TEXTURE_PIXEL_SIZE.x, 0.0), uv_min, uv_max)).a;
		float a_r = texture(TEXTURE, clamp(uv + vec2( TEXTURE_PIXEL_SIZE.x, 0.0), uv_min, uv_max)).a;
		float a_u = texture(TEXTURE, clamp(uv + vec2(0.0, -TEXTURE_PIXEL_SIZE.y), uv_min, uv_max)).a;
		float a_d = texture(TEXTURE, clamp(uv + vec2(0.0,  TEXTURE_PIXEL_SIZE.y), uv_min, uv_max)).a;
		float min_n = min(min(a_l, a_r), min(a_u, a_d));
		edge = step(min_n, 0.1) * rim_strength;
	}

	vec3 rgb = mix(tex.rgb, rim_color.rgb, edge * rim_color.a);
	rgb = mix(rgb, flash_color.rgb, flash_amount);
	COLOR = vec4(rgb, tex.a * alpha_mul);
}
