@tool
class_name HeightmapTerrain
extends Node3D
## Loads a 16-bit little-endian .r16 heightmap + terrain metadata JSON and builds
## a world-space triplanar shaded 3D terrain ArrayMesh, realistic Shing Mun Reservoir
## water basin mesh, and a Jolt-compatible HeightMapShape3D collider.

signal terrain_built

const TERRAIN_SHADER: Shader = preload("res://assets/shaders/terrain_triplanar.gdshader")
const WATER_SHADER: Shader = preload("res://assets/shaders/reservoir_water.gdshader")

@export_file("*.json") var meta_path: String = "res://data/maps/shing_mun_terrain_meta.json"
@export_file("*.r16") var r16_path: String = "res://assets/terrain/shing_mun_heightmap_513.r16"
@export_range(1, 4, 1) var mesh_stride: int = 2 ## 2 -> 257x257 mesh (~131k tris, 2.34m spacing)
@export var use_absolute_hkpd_y: bool = true ## Matches world_pos.y (147m..323m) for 500m raycasts
@export var reservoir_elevation_m: float = 182.0
@export var reservoir_max_z: float = -100.0

var source_res: int = 513
var map_size_m: float = 600.0
var min_elevation_m: float = 147.0
var max_elevation_m: float = 323.0
var height_scale_m: float = 176.0
var origin_easting: float = 833080.0
var origin_northing: float = 826400.0

var _heights: PackedFloat32Array = PackedFloat32Array()
var _mesh_instance: MeshInstance3D = null
var _water_instance: MeshInstance3D = null
var _static_body: StaticBody3D = null
var _collision_shape: CollisionShape3D = null


func _ready() -> void:
	build_terrain()


func build_terrain() -> bool:
	if not _load_metadata():
		return false
	if not _load_heightmap_r16():
		return false

	_ensure_child_nodes()
	_build_visual_mesh()
	_build_reservoir_water_mesh()
	_build_collider()
	terrain_built.emit()
	return true


func get_elevation_at(world_x: float, world_z: float) -> float:
	if _heights.is_empty():
		return min_elevation_m
	var half: float = map_size_m * 0.5
	var u: float = clampf((world_x + half) / map_size_m, 0.0, 1.0)
	var v: float = clampf((world_z + half) / map_size_m, 0.0, 1.0)
	var fx: float = u * float(source_res - 1)
	var fz: float = v * float(source_res - 1)
	var x0: int = clampi(int(floorf(fx)), 0, source_res - 2)
	var z0: int = clampi(int(floorf(fz)), 0, source_res - 2)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var h00: float = _heights[z0 * source_res + x0]
	var h10: float = _heights[z0 * source_res + x0 + 1]
	var h01: float = _heights[(z0 + 1) * source_res + x0]
	var h11: float = _heights[(z0 + 1) * source_res + x0 + 1]
	var h0: float = lerpf(h00, h10, tx)
	var h1: float = lerpf(h01, h11, tx)
	return lerpf(h0, h1, tz)


func get_mesh_instance() -> MeshInstance3D:
	return _mesh_instance


func get_static_body() -> StaticBody3D:
	return _static_body


func _load_metadata() -> bool:
	if not FileAccess.file_exists(meta_path):
		push_error("HeightmapTerrain: metadata file not found: %s" % meta_path)
		return false
	var text: String = FileAccess.get_file_as_string(meta_path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("HeightmapTerrain: invalid JSON in %s" % meta_path)
		return false
	var meta: Dictionary = parsed as Dictionary
	source_res = int(meta.get("resolution", 513))
	map_size_m = float(meta.get("size_m", 600.0))
	min_elevation_m = float(meta.get("min_elevation_m", 147.0))
	max_elevation_m = float(meta.get("max_elevation_m", 323.0))
	height_scale_m = float(meta.get("height_scale_m", max_elevation_m - min_elevation_m))
	var origin: Dictionary = meta.get("origin_hk80", {}) as Dictionary
	origin_easting = float(origin.get("easting", 833080.0))
	origin_northing = float(origin.get("northing", 826400.0))
	return true


func _load_heightmap_r16() -> bool:
	if not FileAccess.file_exists(r16_path):
		push_error("HeightmapTerrain: .r16 heightmap not found: %s" % r16_path)
		return false
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(r16_path)
	var expected_bytes: int = source_res * source_res * 2
	if bytes.size() != expected_bytes:
		push_error("HeightmapTerrain: expected %d bytes, got %d in %s" % [expected_bytes, bytes.size(), r16_path])
		return false

	var count: int = source_res * source_res
	_heights.resize(count)
	var base_y: float = min_elevation_m if use_absolute_hkpd_y else 0.0
	var inv_u16: float = height_scale_m / 65535.0
	for i in count:
		var u16: int = bytes.decode_u16(i * 2)
		_heights[i] = base_y + float(u16) * inv_u16
	return true


func _ensure_child_nodes() -> void:
	_mesh_instance = get_node_or_null("TerrainMesh") as MeshInstance3D
	if _mesh_instance == null:
		_mesh_instance = MeshInstance3D.new()
		_mesh_instance.name = "TerrainMesh"
		add_child(_mesh_instance)

	_water_instance = get_node_or_null("ShingMunReservoirWater") as MeshInstance3D
	if _water_instance == null:
		_water_instance = MeshInstance3D.new()
		_water_instance.name = "ShingMunReservoirWater"
		add_child(_water_instance)

	_static_body = get_node_or_null("TerrainBody") as StaticBody3D
	if _static_body == null:
		_static_body = StaticBody3D.new()
		_static_body.name = "TerrainBody"
		add_child(_static_body)
	_static_body.collision_layer = 1 # layer_1: terrain
	_static_body.collision_mask = 0

	_collision_shape = _static_body.get_node_or_null("TerrainCollider") as CollisionShape3D
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "TerrainCollider"
		_static_body.add_child(_collision_shape)


func _build_visual_mesh() -> void:
	var stride: int = maxi(1, mesh_stride)
	var grid_n: int = (source_res - 1) / stride + 1
	var step_m: float = map_size_m / float(grid_n - 1)
	var half: float = map_size_m * 0.5
	var vert_count: int = grid_n * grid_n

	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	verts.resize(vert_count)
	normals.resize(vert_count)
	uvs.resize(vert_count)

	var res_y: float = reservoir_elevation_m if use_absolute_hkpd_y else (reservoir_elevation_m - min_elevation_m)
	for gz in grid_n:
		var sz: int = mini(gz * stride, source_res - 1)
		var world_z: float = -half + float(gz) * step_m
		var uv_v: float = float(gz) / float(grid_n - 1)
		for gx in grid_n:
			var sx: int = mini(gx * stride, source_res - 1)
			var world_x: float = -half + float(gx) * step_m
			var idx: int = gz * grid_n + gx
			var h: float = _heights[sz * source_res + sx]
			# Gently depress the flat 182m reservoir lakebed by 2.2m so Beer's Law water depth works!
			if world_z < reservoir_max_z and absf(h - res_y) < 0.45 and absf(world_x) < 220.0:
				h -= 2.2
			verts[idx] = Vector3(world_x, h, world_z)
			uvs[idx] = Vector2(float(gx) / float(grid_n - 1), uv_v)

	for gz in grid_n:
		var zm: int = maxi(0, gz - 1)
		var zp: int = mini(grid_n - 1, gz + 1)
		var dz_m: float = float(zp - zm) * step_m
		for gx in grid_n:
			var xm: int = maxi(0, gx - 1)
			var xp: int = mini(grid_n - 1, gx + 1)
			var dx_m: float = float(xp - xm) * step_m
			var idx: int = gz * grid_n + gx
			var dh_dx: float = (verts[gz * grid_n + xp].y - verts[gz * grid_n + xm].y) / dx_m
			var dh_dz: float = (verts[zp * grid_n + gx].y - verts[zm * grid_n + gx].y) / dz_m
			normals[idx] = Vector3(-dh_dx, 1.0, -dh_dz).normalized()

	var quad_count: int = (grid_n - 1) * (grid_n - 1)
	var indices: PackedInt32Array = PackedInt32Array()
	indices.resize(quad_count * 6)
	var ptr: int = 0
	for gz in (grid_n - 1):
		var row0: int = gz * grid_n
		var row1: int = (gz + 1) * grid_n
		for gx in (grid_n - 1):
			var i00: int = row0 + gx
			var i10: int = row0 + gx + 1
			var i01: int = row1 + gx
			var i11: int = row1 + gx + 1
			indices[ptr] = i00
			indices[ptr + 1] = i10
			indices[ptr + 2] = i11
			indices[ptr + 3] = i00
			indices[ptr + 4] = i11
			indices[ptr + 5] = i01
			ptr += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mat := ShaderMaterial.new()
	mat.shader = TERRAIN_SHADER
	mat.set_shader_parameter("min_elevation_m", min_elevation_m if use_absolute_hkpd_y else 0.0)
	mat.set_shader_parameter("height_scale_m", height_scale_m)
	_mesh_instance.mesh = arr_mesh
	_mesh_instance.material_override = mat
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _build_reservoir_water_mesh() -> void:
	## Conforms a subdivided water surface mesh strictly to the 182m Shing Mun Reservoir basin
	## along the northern edge so Beer's Law depth + shore foam never flood the side valleys.
	var res_y: float = reservoir_elevation_m if use_absolute_hkpd_y else (reservoir_elevation_m - min_elevation_m)
	var water_y: float = res_y + 0.15
	var nx: int = 80
	var nz: int = 44
	var x_min: float = -220.0
	var x_max: float = 220.0
	var z_min: float = -300.0
	var z_max: float = -96.0

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	for iz in (nz + 1):
		var tz: float = float(iz) / float(nz)
		var wz: float = lerpf(z_min, z_max, tz)
		for ix in (nx + 1):
			var tx: float = float(ix) / float(nx)
			var wx: float = lerpf(x_min, x_max, tx)
			verts.append(Vector3(wx, water_y, wz))
			normals.append(Vector3.UP)
			uvs.append(Vector2(tx, tz))

	var stride_x: int = nx + 1
	for iz in nz:
		for ix in nx:
			var cx: float = lerpf(x_min, x_max, (float(ix) + 0.5) / float(nx))
			var cz: float = lerpf(z_min, z_max, (float(iz) + 0.5) / float(nz))
			var terr_h: float = get_elevation_at(cx, cz)
			# Only place reservoir water where the DTM is at or right near the 182m water basin
			if terr_h >= res_y - 1.5 and terr_h <= res_y + 2.5:
				var i00: int = iz * stride_x + ix
				var i10: int = i00 + 1
				var i01: int = i00 + stride_x
				var i11: int = i01 + 1
				indices.append(i00)
				indices.append(i10)
				indices.append(i11)
				indices.append(i00)
				indices.append(i11)
				indices.append(i01)

	if indices.is_empty():
		_water_instance.visible = false
		return

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var water_mesh := ArrayMesh.new()
	water_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var wmat := ShaderMaterial.new()
	wmat.shader = WATER_SHADER
	_water_instance.mesh = water_mesh
	_water_instance.material_override = wmat
	_water_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_water_instance.visible = true


func _build_collider() -> void:
	var stride: int = maxi(1, mesh_stride)
	var grid_n: int = (source_res - 1) / stride + 1
	var step_m: float = map_size_m / float(grid_n - 1)

	# Uniform scale on CollisionShape3D (step_m) with heights divided by step_m
	# gives Jolt exact 1:1 world coordinates with zero non-uniform scale distortion.
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(grid_n * grid_n)
	var inv_step: float = 1.0 / step_m
	for gz in grid_n:
		var sz: int = mini(gz * stride, source_res - 1)
		for gx in grid_n:
			var sx: int = mini(gx * stride, source_res - 1)
			data[gz * grid_n + gx] = _heights[sz * source_res + sx] * inv_step

	var shape := HeightMapShape3D.new()
	shape.map_width = grid_n
	shape.map_depth = grid_n
	shape.map_data = data
	_collision_shape.shape = shape
	_collision_shape.scale = Vector3(step_m, step_m, step_m)
	_collision_shape.position = Vector3.ZERO
