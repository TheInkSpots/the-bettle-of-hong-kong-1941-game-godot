shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// World-space triplanar procedural terrain shader for Shing Mun Redoubt (Hong Kong, Dec 1941).
// Eliminates UV stretching on steep 40-deg Smuggler's Ridge cliffs, blends hillside scrub,
// weathered Hong Kong granite rock, and dry winter ridge grass with macro-variation noise.

uniform vec3 grass_color_a : source_color = vec3(0.18, 0.25, 0.14);
uniform vec3 grass_color_b : source_color = vec3(0.31, 0.33, 0.20);
uniform vec3 ridge_color : source_color = vec3(0.42, 0.39, 0.28);
uniform vec3 rock_color_a : source_color = vec3(0.30, 0.29, 0.27);
uniform vec3 rock_color_b : source_color = vec3(0.45, 0.43, 0.39);
uniform vec3 valley_color : source_color = vec3(0.13, 0.19, 0.13);

uniform float min_elevation_m = 147.0;
uniform float height_scale_m = 176.0;
uniform float slope_threshold : hint_range(0.3, 0.95) = 0.78;
uniform float slope_sharpness : hint_range(1.0, 24.0) = 9.0;
uniform float detail_scale : hint_range(0.05, 1.0) = 0.22;
uniform float macro_scale : hint_range(0.002, 0.05) = 0.014;
uniform float normal_strength : hint_range(0.0, 1.5) = 0.55;
uniform float contour_strength : hint_range(0.0, 0.5) = 0.14;
uniform float contour_interval_m : hint_range(5.0, 25.0) = 10.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(p);
		p = rot * p * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return v;
}

float triplanar_fbm(vec3 wp, vec3 wn, float scale) {
	vec3 blend = pow(abs(wn), vec3(4.0));
	blend /= max(blend.x + blend.y + blend.z, 0.0001);
	float nx = fbm(wp.zy * scale);
	float ny = fbm(wp.xz * scale);
	float nz = fbm(wp.xy * scale);
	return nx * blend.x + ny * blend.y + nz * blend.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	float h_norm = clamp((v_world_pos.y - min_elevation_m) / max(1.0, height_scale_m), 0.0, 1.0);

	// World-space triplanar detail + large-scale macro variation to kill tiling
	float macro = fbm(v_world_pos.xz * macro_scale);
	float detail = triplanar_fbm(v_world_pos, wn, detail_scale);
	float fine = triplanar_fbm(v_world_pos + vec3(9.3, 4.1, 7.2), wn, detail_scale * 3.1);

	// Hillside vegetation layer (valley -> scrub -> dry winter ridge grass)
	vec3 scrub = mix(grass_color_a, grass_color_b, clamp(macro * 0.7 + detail * 0.5, 0.0, 1.0));
	vec3 veg = mix(valley_color, scrub, smoothstep(0.08, 0.42, h_norm));
	veg = mix(veg, ridge_color, smoothstep(0.58, 0.92, h_norm + (macro - 0.5) * 0.25));
	veg *= mix(0.84, 1.14, fine);

	// Steep Hong Kong weathered granite cliff layer (triplanar strata)
	float strata = fbm(vec2(v_world_pos.y * 0.35, (v_world_pos.x + v_world_pos.z) * 0.08));
	vec3 rock = mix(rock_color_a, rock_color_b, clamp(detail * 0.65 + strata * 0.45, 0.0, 1.0));
	rock *= mix(0.80, 1.18, fine);

	// Automatic slope blending from world normal Y-axis
	float rock_mask = clamp((slope_threshold - wn.y) * slope_sharpness + (detail - 0.5) * 0.35, 0.0, 1.0);
	vec3 albedo = mix(veg, rock, rock_mask);

	// Subtle 10m topographic ordnance contour lines for RTT elevation clarity
	float rem = mod(v_world_pos.y, contour_interval_m);
	float contour_line = 1.0 - smoothstep(0.0, 0.28, min(rem, contour_interval_m - rem));
	albedo *= (1.0 - contour_line * contour_strength);

	// Subtle procedural micro-normal perturbation via screen-space derivatives
	float bump_h = (detail * 0.6 + fine * 0.4) * mix(0.6, 1.35, rock_mask);
	vec3 dpdx = dFdx(v_world_pos);
	vec3 dpdy = dFdy(v_world_pos);
	float dhdx = dFdx(bump_h);
	float dhdy = dFdy(bump_h);
	vec3 surf_grad = normalize(cross(dpdy, wn) * dhdx + cross(wn, dpdx) * dhdy + vec3(0.0001));
	vec3 pert_wn = normalize(wn - surf_grad * normal_strength * 0.12);
	NORMAL = normalize((VIEW_MATRIX * vec4(pert_wn, 0.0)).xyz);

	ALBEDO = albedo;
	ROUGHNESS = mix(0.92, 0.78, rock_mask) + (fine - 0.5) * 0.08;
	METALLIC = 0.0;
	SPECULAR = mix(0.22, 0.38, rock_mask);
}
