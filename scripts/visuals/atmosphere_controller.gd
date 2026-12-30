@tool
class_name AtmosphereController
extends Node
## High-end Forward+ atmosphere, PhysicalSkyMaterial, 4-split PSSM DirectionalLight3D,
## ACES Filmic tonemapping, SSAO/SSIL, soft-light Glow, and Volumetric Fog controller.

enum LightingPreset { NIGHT_1941, GOLDEN_HOUR, OVERCAST_DAWN }

const PRESET_NAMES: Dictionary = {
	LightingPreset.NIGHT_1941: "NIGHT (9 Dec 1941)",
	LightingPreset.GOLDEN_HOUR: "GOLDEN HOUR (GIS)",
	LightingPreset.OVERCAST_DAWN: "DAWN MIST (05:30)",
}

@export var lighting_preset: LightingPreset = LightingPreset.NIGHT_1941:
	set(value):
		lighting_preset = value
		if is_inside_tree():
			apply_preset(lighting_preset)
@export_range(-5.0, 85.0, 0.5) var sun_elevation_deg: float = 34.0:
	set(value):
		sun_elevation_deg = value
		if is_inside_tree():
			_apply_sun_angles()
@export_range(-180.0, 180.0, 1.0) var sun_azimuth_deg: float = -38.0:
	set(value):
		sun_azimuth_deg = value
		if is_inside_tree():
			_apply_sun_angles()
@export_range(0.0, 0.04, 0.0005) var volumetric_fog_density: float = 0.0038:
	set(value):
		volumetric_fog_density = value
		if is_inside_tree():
			_apply_fog_density()
@export_range(0.0, 1.5, 0.05) var wind_strength: float = 0.45:
	set(value):
		wind_strength = value
		_sync_wind_globals()
@export var wind_direction: Vector3 = Vector3(0.75, 0.0, 0.66)

@export_tool_button("Apply Atmosphere") var apply_btn: Callable = apply_current_preset

var _sun: DirectionalLight3D = null
var _world_env: WorldEnvironment = null
var _post_rect: ColorRect = null


func _ready() -> void:
	_resolve_nodes()
	apply_preset(lighting_preset)


func apply_current_preset() -> void:
	_resolve_nodes()
	apply_preset(lighting_preset)


func cycle_preset() -> LightingPreset:
	var next_idx: int = (int(lighting_preset) + 1) % 3
	lighting_preset = next_idx as LightingPreset
	return lighting_preset


func get_preset_label() -> String:
	return String(PRESET_NAMES.get(lighting_preset, "NIGHT"))


func apply_preset(preset: LightingPreset) -> void:
	_resolve_nodes()
	if _sun == null or _world_env == null:
		return

	# Configure 4-split PSSM soft shadows on DirectionalLight3D
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_max_distance = 750.0
	_sun.directional_shadow_fade_start = 0.85
	_sun.shadow_bias = 0.04
	_sun.shadow_normal_bias = 1.2
	_sun.shadow_blur = 1.8

	var env: Environment = _world_env.environment
	if env == null:
		env = Environment.new()
		_world_env.environment = env

	# PhysicalSkyMaterial with Rayleigh & Mie scattering
	env.background_mode = Environment.BG_SKY
	if env.sky == null:
		env.sky = Sky.new()
	var sky_mat: PhysicalSkyMaterial = env.sky.sky_material as PhysicalSkyMaterial
	if sky_mat == null:
		sky_mat = PhysicalSkyMaterial.new()
		env.sky.sky_material = sky_mat

	# High-end Forward+ post pipeline: ACES Filmic, SSAO, SSIL, Soft-Light Glow, Volumetric Fog
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.8
	env.ssao_intensity = 1.35
	env.ssil_enabled = true
	env.ssil_radius = 4.5
	env.ssil_intensity = 0.45
	env.glow_enabled = true
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_intensity = 0.35
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 1.05
	env.fog_enabled = true
	env.fog_aerial_perspective = 0.45
	env.volumetric_fog_enabled = true
	env.volumetric_fog_length = 420.0
	env.volumetric_fog_anisotropy = 0.55

	var night_grade: float = 0.88
	match preset:
		LightingPreset.NIGHT_1941:
			sun_elevation_deg = 36.0
			sun_azimuth_deg = -35.0
			volumetric_fog_density = 0.0036
			_sun.light_color = Color(0.64, 0.78, 1.0)
			_sun.light_energy = 0.92
			sky_mat.rayleigh_coefficient = 1.4
			sky_mat.rayleigh_color = Color(0.06, 0.11, 0.24)
			sky_mat.mie_coefficient = 0.012
			sky_mat.mie_eccentricity = 0.72
			sky_mat.mie_color = Color(0.22, 0.30, 0.46)
			sky_mat.turbidity = 4.5
			sky_mat.ground_color = Color(0.03, 0.04, 0.06)
			sky_mat.energy_multiplier = 0.24
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.16, 0.23, 0.36)
			env.ambient_light_energy = 0.62
			env.fog_light_color = Color(0.09, 0.14, 0.23)
			env.fog_density = 0.0014
			env.volumetric_fog_albedo = Color(0.18, 0.25, 0.38)
			env.volumetric_fog_emission = Color(0.02, 0.04, 0.07)
			night_grade = 0.90
		LightingPreset.GOLDEN_HOUR:
			sun_elevation_deg = 16.0
			sun_azimuth_deg = -118.0
			volumetric_fog_density = 0.0020
			_sun.light_color = Color(1.0, 0.82, 0.58)
			_sun.light_energy = 2.15
			sky_mat.rayleigh_coefficient = 2.2
			sky_mat.rayleigh_color = Color(0.24, 0.44, 0.74)
			sky_mat.mie_coefficient = 0.016
			sky_mat.mie_eccentricity = 0.82
			sky_mat.mie_color = Color(0.95, 0.66, 0.38)
			sky_mat.turbidity = 8.5
			sky_mat.ground_color = Color(0.16, 0.14, 0.11)
			sky_mat.energy_multiplier = 1.05
			env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
			env.ambient_light_sky_contribution = 0.75
			env.ambient_light_energy = 0.68
			env.fog_light_color = Color(0.76, 0.66, 0.56)
			env.fog_density = 0.00055
			env.volumetric_fog_albedo = Color(0.86, 0.76, 0.64)
			env.volumetric_fog_emission = Color(0.08, 0.05, 0.03)
			night_grade = 0.0
		LightingPreset.OVERCAST_DAWN:
			sun_elevation_deg = 22.0
			sun_azimuth_deg = 62.0
			volumetric_fog_density = 0.0052
			_sun.light_color = Color(0.86, 0.90, 0.96)
			_sun.light_energy = 1.25
			sky_mat.rayleigh_coefficient = 1.8
			sky_mat.rayleigh_color = Color(0.32, 0.40, 0.50)
			sky_mat.mie_coefficient = 0.025
			sky_mat.mie_eccentricity = 0.65
			sky_mat.mie_color = Color(0.68, 0.74, 0.80)
			sky_mat.turbidity = 12.0
			sky_mat.ground_color = Color(0.12, 0.14, 0.13)
			sky_mat.energy_multiplier = 0.68
			env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
			env.ambient_light_sky_contribution = 0.8
			env.ambient_light_energy = 0.72
			env.fog_light_color = Color(0.48, 0.54, 0.60)
			env.fog_density = 0.0018
			env.volumetric_fog_albedo = Color(0.58, 0.64, 0.70)
			env.volumetric_fog_emission = Color(0.05, 0.06, 0.07)
			night_grade = 0.35

	_apply_sun_angles()
	_apply_fog_density()
	_sync_wind_globals()
	if _post_rect != null and _post_rect.material is ShaderMaterial:
		(_post_rect.material as ShaderMaterial).set_shader_parameter("night_grade", night_grade)


func _apply_sun_angles() -> void:
	if _sun != null:
		_sun.rotation_degrees = Vector3(-sun_elevation_deg, sun_azimuth_deg, 0.0)


func _apply_fog_density() -> void:
	if _world_env != null and _world_env.environment != null:
		_world_env.environment.volumetric_fog_density = volumetric_fog_density


func _sync_wind_globals() -> void:
	RenderingServer.global_shader_parameter_set("wind_direction", wind_direction.normalized())
	RenderingServer.global_shader_parameter_set("wind_strength", wind_strength)


func _resolve_nodes() -> void:
	var p: Node = get_parent()
	if p == null:
		return
	_sun = p.get_node_or_null("MoonLight") as DirectionalLight3D
	_world_env = p.get_node_or_null("WorldEnvironment") as WorldEnvironment
	_post_rect = p.get_node_or_null("PostProcess/ScreenFX") as ColorRect
