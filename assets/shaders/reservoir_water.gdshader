shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

// Realistic Shing Mun Reservoir water shader (Godot 4.8 Forward+):
// Beer's Law exponential depth absorption, dual-scrolling wave ripples,
// screen-space refraction, Fresnel moonlight/sky reflection, and shore foam.

uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

uniform vec3 shallow_color : source_color = vec3(0.11, 0.28, 0.30);
uniform vec3 deep_color : source_color = vec3(0.03, 0.08, 0.14);
uniform vec3 foam_color : source_color = vec3(0.76, 0.84, 0.88);
uniform vec3 fresnel_tint : source_color = vec3(0.22, 0.34, 0.48);

uniform float absorption_rate : hint_range(0.05, 1.5) = 0.28;
uniform float foam_distance : hint_range(0.1, 4.0) = 1.65;
uniform float wave_scale : hint_range(0.05, 1.0) = 0.18;
uniform float wave_speed : hint_range(0.01, 0.5) = 0.06;
uniform float refraction_strength : hint_range(0.0, 0.04) = 0.008;

global uniform vec3 wind_direction;
global uniform float wind_strength;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * 1.4;
	float w = sin(v_world_pos.x * 0.25 + t) * cos(v_world_pos.z * 0.22 + t * 0.8);
	VERTEX.y += w * 0.06 * (0.4 + wind_strength);
}

void fragment() {
	vec2 wdir = normalize(wind_direction.xz + vec2(0.001, 0.0));
	float spd = wave_speed * (0.6 + wind_strength);

	// Dual-scrolling procedural ripple normal
	vec2 uv1 = v_world_pos.xz * wave_scale + wdir * (TIME * spd);
	vec2 uv2 = v_world_pos.xz * (wave_scale * 1.65) - vec2(wdir.y, -wdir.x) * (TIME * spd * 0.78);
	float n1 = vnoise(uv1);
	float n2 = vnoise(uv2);
	float n1_x = vnoise(uv1 + vec2(0.15, 0.0));
	float n1_z = vnoise(uv1 + vec2(0.0, 0.15));
	float n2_x = vnoise(uv2 + vec2(0.15, 0.0));
	float n2_z = vnoise(uv2 + vec2(0.0, 0.15));

	vec3 ripple_n = normalize(vec3(
		((n1 - n1_x) + (n2 - n2_x)) * 1.8,
		1.0,
		((n1 - n1_z) + (n2 - n2_z)) * 1.8
	));
	NORMAL = normalize((VIEW_MATRIX * vec4(ripple_n, 0.0)).xyz);

	// Reconstruct view-space depth of submerged terrain vs water surface
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vec4 view_pos = INV_PROJECTION_MATRIX * ndc;
	view_pos.xyz /= max(view_pos.w, 0.0001);
	float scene_depth = -view_pos.z;
	float surface_depth = -VERTEX.z;
	float water_depth = max(0.0, scene_depth - surface_depth);

	// Beer's Law exponential absorption
	float absorb = exp(-water_depth * absorption_rate);
	vec3 water_col = mix(deep_color, shallow_color, absorb);

	// Subtle screen-space refraction for shallow shoreline
	vec2 refract_uv = clamp(SCREEN_UV + ripple_n.xz * refraction_strength * clamp(water_depth * 0.4, 0.0, 1.0), vec2(0.001), vec2(0.999));
	vec3 screen_col = texture(screen_tex, refract_uv).rgb;
	vec3 refracted = mix(water_col, screen_col * shallow_color * 2.4, absorb * 0.45);

	// Fresnel reflection
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 final_col = mix(refracted, fresnel_tint, fresnel * 0.65);

	// Animated shore foam modulated by noise
	float foam_noise = vnoise(v_world_pos.xz * 0.55 + vec2(TIME * 0.12, -TIME * 0.08));
	float foam_edge = 1.0 - smoothstep(0.0, foam_distance, water_depth);
	float foam_mask = smoothstep(0.35, 0.72, foam_edge * (0.65 + foam_noise * 0.65));
	final_col = mix(final_col, foam_color, foam_mask * 0.55);

	ALBEDO = final_col;
	ROUGHNESS = mix(0.08, 0.45, foam_mask);
	METALLIC = 0.05;
	SPECULAR = 0.65;
	ALPHA = clamp(0.72 + (1.0 - absorb) * 0.25 + foam_mask * 0.25, 0.0, 0.98);
}
