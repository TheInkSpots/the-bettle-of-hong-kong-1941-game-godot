@tool
class_name VegetationScatterer
extends Node3D
## High-density MultiMeshInstance3D scatterer for Hong Kong Massonian pines,
## subtropical hillside scrub, and weathered granite boulders across Shing Mun Redoubt.
## Filters by slope angle, skips the 182m Shing Mun Reservoir basin, and preserves
## tactical 13m line-of-fire aprons around all Pillboxes and OP-01.

const PINE_GLB: PackedScene = preload("res://assets/models/hk_pine_tree.glb")
const SCRUB_GLB: PackedScene = preload("res://assets/models/hk_scrub_bush.glb")
const BOULDER_GLB: PackedScene = preload("res://assets/models/granite_boulder.glb")
const FOLIAGE_SHADER: Shader = preload("res://assets/shaders/foliage_wind.gdshader")

@export var pine_count: int = 260
@export var scrub_count: int = 850
@export var boulder_count: int = 160
@export_range(10.0, 50.0, 1.0) var max_foliage_slope_deg: float = 36.0
@export var clearing_radius_around_forts_m: float = 13.0
@export var scatter_seed: int = 1941
@export_tool_button("Scatter Vegetation") var scatter_btn: Callable = scatter_all

var total_instances_placed: int = 0

var _pine_mm: MultiMeshInstance3D = null
var _scrub_mm: MultiMeshInstance3D = null
var _boulder_mm: MultiMeshInstance3D = null


func scatter_all(terrain: HeightmapTerrain = null, fort_positions: Array = []) -> int:
	if terrain == null:
		terrain = get_node_or_null("../NavigationRegion3D/HeightmapTerrain") as HeightmapTerrain
	if terrain == null:
		return 0

	var rng := RandomNumberGenerator.new()
	rng.seed = scatter_seed
	total_instances_placed = 0

	# 1. Hong Kong Massonian Pines
	var pine_mesh: Mesh = _extract_first_mesh(PINE_GLB)
	if pine_mesh != null:
		var pine_mat := ShaderMaterial.new()
		pine_mat.shader = FOLIAGE_SHADER
		pine_mat.set_shader_parameter("base_tint", Color(0.11, 0.19, 0.10))
		pine_mat.set_shader_parameter("warm_tint", Color(0.22, 0.27, 0.14))
		pine_mat.set_shader_parameter("backlight_color", Color(0.22, 0.30, 0.14))
		pine_mat.set_shader_parameter("sway_height_ref", 5.2)
		pine_mat.set_shader_parameter("sway_amplitude", 0.22)
		pine_mat.set_shader_parameter("interact_strength", 0.15)
		_pine_mm = _populate_layer(
			"PineTrees",
			pine_mesh,
			pine_mat,
			pine_count,
			terrain,
			fort_positions,
			rng,
			0.85,
			1.55,
			4.0,
			32.0,
			0.25
		)

	# 2. Subtropical Hillside Scrub / Ferns
	var scrub_mesh: Mesh = _extract_first_mesh(SCRUB_GLB)
	if scrub_mesh != null:
		var scrub_mat := ShaderMaterial.new()
		scrub_mat.shader = FOLIAGE_SHADER
		scrub_mat.set_shader_parameter("base_tint", Color(0.17, 0.25, 0.12))
		scrub_mat.set_shader_parameter("warm_tint", Color(0.35, 0.35, 0.18))
		scrub_mat.set_shader_parameter("backlight_color", Color(0.32, 0.40, 0.18))
		scrub_mat.set_shader_parameter("sway_height_ref", 1.1)
		scrub_mat.set_shader_parameter("sway_amplitude", 0.14)
		scrub_mat.set_shader_parameter("interact_strength", 0.55)
		_scrub_mm = _populate_layer(
			"ScrubBushes",
			scrub_mesh,
			scrub_mat,
			scrub_count,
			terrain,
			fort_positions,
			rng,
			0.75,
			1.85,
			1.0,
			max_foliage_slope_deg,
			0.55
		)

	# 3. Weathered Hong Kong Granite Boulders
	var boulder_mesh: Mesh = _extract_first_mesh(BOULDER_GLB)
	if boulder_mesh != null:
		var rock_mat := StandardMaterial3D.new()
		rock_mat.albedo_color = Color(0.38, 0.37, 0.34)
		rock_mat.roughness = 0.93
		_boulder_mm = _populate_layer(
			"GraniteBoulders",
			boulder_mesh,
			rock_mat,
			boulder_count,
			terrain,
			fort_positions,
			rng,
			0.7,
			2.1,
			14.0,
			44.0,
			0.65
		)

	return total_instances_placed


func _populate_layer(
	node_name: String,
	mesh: Mesh,
	material: Material,
	target_count: int,
	terrain: HeightmapTerrain,
	fort_positions: Array,
	rng: RandomNumberGenerator,
	min_scale: float,
	max_scale: float,
	min_slope_deg: float,
	max_slope_deg: float,
	normal_align_weight: float
) -> MultiMeshInstance3D:
	var mmi: MultiMeshInstance3D = get_node_or_null(node_name) as MultiMeshInstance3D
	if mmi == null:
		mmi = MultiMeshInstance3D.new()
		mmi.name = node_name
		add_child(mmi)

	var transforms: Array[Transform3D] = []
	var customs: Array[Color] = []
	var half: float = terrain.map_size_m * 0.5 - 8.0
	var max_attempts: int = target_count * 6

	for _attempt in max_attempts:
		if transforms.size() >= target_count:
			break
		var wx: float = rng.randf_range(-half, half)
		var wz: float = rng.randf_range(-half, half)
		var wy: float = terrain.get_elevation_at(wx, wz)

		# Skip Shing Mun Reservoir water surface (flat 182m northern basin)
		if wz < -102.0 and absf(wy - 182.0) < 1.8:
			continue

		var nrm: Vector3 = _sample_normal(terrain, wx, wz)
		var slope_deg: float = rad_to_deg(acos(clampf(nrm.y, -1.0, 1.0)))
		if slope_deg < min_slope_deg or slope_deg > max_slope_deg:
			continue

		# Keep clear fire lanes immediately around Pillboxes and OP-01
		var near_fort: bool = false
		for fp_item: Variant in fort_positions:
			var fp: Vector3 = fp_item as Vector3
			var dx: float = wx - fp.x
			var dz: float = wz - fp.z
			if dx * dx + dz * dz < clearing_radius_around_forts_m * clearing_radius_around_forts_m:
				near_fort = true
				break
		if near_fort:
			continue

		var up_vec: Vector3 = Vector3.UP.lerp(nrm, normal_align_weight).normalized()
		var yaw: float = rng.randf_range(0.0, TAU)
		var ref_fwd := Vector3(sin(yaw), 0.0, cos(yaw))
		var right_vec: Vector3 = up_vec.cross(ref_fwd).normalized()
		if right_vec.length_squared() < 0.001:
			right_vec = Vector3.RIGHT
		var fwd_vec: Vector3 = right_vec.cross(up_vec).normalized()
		var sc: float = rng.randf_range(min_scale, max_scale)
		var basis := Basis(right_vec * sc, up_vec * sc, fwd_vec * sc)
		transforms.append(Transform3D(basis, Vector3(wx, wy - 0.12, wz)))
		customs.append(Color(rng.randf(), rng.randf(), rng.randf(), 1.0))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_custom_data(i, customs[i])

	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if node_name != "ScrubBushes" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	total_instances_placed += transforms.size()
	return mmi


func _sample_normal(terrain: HeightmapTerrain, wx: float, wz: float) -> Vector3:
	var step: float = 2.5
	var dh_dx: float = (terrain.get_elevation_at(wx + step, wz) - terrain.get_elevation_at(wx - step, wz)) / (2.0 * step)
	var dh_dz: float = (terrain.get_elevation_at(wx, wz + step) - terrain.get_elevation_at(wx, wz - step)) / (2.0 * step)
	return Vector3(-dh_dx, 1.0, -dh_dz).normalized()


func _extract_first_mesh(packed: PackedScene) -> Mesh:
	if packed == null:
		return null
	var root_node: Node = packed.instantiate()
	var found: Mesh = _find_mesh_recursive(root_node)
	root_node.free()
	return found


func _find_mesh_recursive(node: Node) -> Mesh:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			return mi.mesh
	for c: Node in node.get_children():
		var m: Mesh = _find_mesh_recursive(c)
		if m != null:
			return m
	return null
