shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

// Interactive wind & foliage shader for Hong Kong hillside pines and scrub bushes.
// Uses global wind uniforms, world-position asynchronous sway, radial bend near focus_position,
// INSTANCE_CUSTOM per-instance tint variation, and BACKLIGHT subsurface scattering.

uniform vec3 base_tint : source_color = vec3(0.18, 0.26, 0.14);
uniform vec3 warm_tint : source_color = vec3(0.32, 0.34, 0.18);
uniform vec3 backlight_color : source_color = vec3(0.28, 0.36, 0.16);
uniform float sway_height_ref : hint_range(0.5, 8.0) = 1.4;
uniform float sway_amplitude : hint_range(0.0, 0.6) = 0.14;
uniform float sway_frequency : hint_range(0.2, 4.0) = 1.35;
uniform float interact_radius : hint_range(1.0, 12.0) = 4.5;
uniform float interact_strength : hint_range(0.0, 1.5) = 0.45;

global uniform vec3 wind_direction;
global uniform float wind_strength;
global uniform vec3 focus_position;

varying float v_height_mask;
varying float v_instance_var;

void vertex() {
	v_height_mask = clamp(VERTEX.y / max(0.2, sway_height_ref), 0.0, 1.0);
	v_instance_var = INSTANCE_CUSTOM.r;

	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float phase = dot(world_origin.xz, vec2(0.19, 0.27)) + v_instance_var * 6.28318;
	float gust = sin(TIME * sway_frequency + phase) * 0.65
		+ sin(TIME * (sway_frequency * 2.13) + phase * 1.7 + VERTEX.x) * 0.35;

	vec3 wdir = normalize(wind_direction + vec3(0.001, 0.0, 0.0));
	float bend = v_height_mask * v_height_mask * sway_amplitude * (0.35 + wind_strength * 1.25);
	VERTEX.xz += wdir.xz * gust * bend;

	// Radial push away from active squad / camera focus position
	vec3 world_v = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 away = world_v.xz - focus_position.xz;
	float dist = length(away);
	if (dist < interact_radius && dist > 0.05) {
		float push = (1.0 - dist / interact_radius) * v_height_mask * interact_strength;
		VERTEX.xz += normalize(away) * push;
		VERTEX.y -= push * 0.25;
	}
}

void fragment() {
	vec3 col = mix(base_tint, warm_tint, clamp(v_instance_var * 0.75 + v_height_mask * 0.35, 0.0, 1.0));
	// Darken base slightly for grounded contact AO
	col *= mix(0.68, 1.08, v_height_mask);
	ALBEDO = col;
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
	BACKLIGHT = backlight_color * (0.4 + 0.6 * v_height_mask);
}
