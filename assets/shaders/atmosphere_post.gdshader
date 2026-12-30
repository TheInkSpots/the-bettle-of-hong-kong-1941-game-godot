shader_type canvas_item;

// Subtle cinematic wartime 1941 screen-space post-processing:
// tactical vignette, delicate film grain, edge chromatic aberration, and night/day color grade.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

uniform float vignette_strength : hint_range(0.0, 0.8) = 0.30;
uniform float vignette_softness : hint_range(0.2, 1.2) = 0.58;
uniform float grain_strength : hint_range(0.0, 0.08) = 0.018;
uniform float chromatic_aberration : hint_range(0.0, 0.004) = 0.0008;
uniform float night_grade : hint_range(0.0, 1.0) = 0.85;

float rand_grain(vec2 uv, float t) {
	return fract(sin(dot(uv + vec2(t, t * 0.37), vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 centered = SCREEN_UV - vec2(0.5);
	float dist = length(centered);

	// Subtle edge-only chromatic aberration
	vec2 ca_off = centered * dist * chromatic_aberration * 2.5;
	float r = texture(screen_tex, clamp(SCREEN_UV + ca_off, vec2(0.001), vec2(0.999))).r;
	float g = texture(screen_tex, SCREEN_UV).g;
	float b = texture(screen_tex, clamp(SCREEN_UV - ca_off, vec2(0.001), vec2(0.999))).b;
	vec3 col = vec3(r, g, b);

	// 1941 wartime film color grade: cool moonlight shadows in night mode, warm subtropical winter in day
	vec3 night_tint = vec3(0.93, 0.97, 1.06);
	vec3 day_tint = vec3(1.04, 1.00, 0.94);
	col *= mix(day_tint, night_tint, night_grade);

	// Gentle contrast curve
	col = mix(col, col * col * (3.0 - 2.0 * col), 0.14);

	// Subtle animated film grain
	float n = (rand_grain(SCREEN_UV * 720.0, mod(TIME, 60.0)) - 0.5) * grain_strength;
	col += vec3(n);

	// Soft tactical vignette framing the battlefield
	float vig = smoothstep(vignette_softness + 0.32, vignette_softness - 0.18, dist);
	col *= mix(1.0 - vignette_strength, 1.0, vig);

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
