shader_type canvas_item;
render_mode unshaded;
// Compatibility (WebGL 2 / GLES3) aerial perspective atmospheric haze,
// soft bottom-up fog gradient, and subtle vignette for figure-ground separation.
uniform vec4 fog_color : source_color = vec4(0.14, 0.09, 0.12, 1.0);
uniform float fog_density : hint_range(0.0, 0.65) = 0.24;
uniform float horizon_y : hint_range(0.0, 1.0) = 0.72;
uniform float vignette_strength : hint_range(0.0, 0.6) = 0.22;
uniform float time_sec = 0.0;
uniform float pulse_amp : hint_range(0.0, 0.15) = 0.03;

void fragment() {
	float y = UV.y;
	// Soft ground mist concentrated around the lower half without washing sprites.
	float band = smoothstep(horizon_y - 0.35, 1.0, y);
	float drift = 0.5 + 0.5 * sin(UV.x * 5.2 + time_sec * 0.35) * cos(UV.y * 3.1 - time_sec * 0.18);
	float fog = clamp(band * (fog_density + pulse_amp * drift), 0.0, 0.65);

	vec2 c = UV - vec2(0.5);
	float vig = smoothstep(0.32, 0.85, length(c)) * vignette_strength;
	float alpha = clamp(max(fog, vig), 0.0, 0.72);
	COLOR = vec4(fog_color.rgb, alpha);
}
