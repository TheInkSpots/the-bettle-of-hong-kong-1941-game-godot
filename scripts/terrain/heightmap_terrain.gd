@tool
class_name HeightmapTerrain
extends Node3D
## Loads a 16-bit little-endian .r16 heightmap + terrain metadata JSON and builds
## both a vertex-colored 3D terrain ArrayMesh and a Jolt-compatible HeightMapShape3D collider.

signal terrain_built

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
	var colors: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	verts.resize(vert_count)
	normals.resize(vert_count)
	colors.resize(vert_count)
	uvs.resize(vert_count)

	# First pass: positions & UVs
	for gz in grid_n:
		var sz: int = mini(gz * stride, source_res - 1)
		var world_z: float = -half + float(gz) * step_m
		var uv_v: float = float(gz) / float(grid_n - 1)
		for gx in grid_n:
			var sx: int = mini(gx * stride, source_res - 1)
			var world_x: float = -half + float(gx) * step_m
			var idx: int = gz * grid_n + gx
			var h: float = _heights[sz * source_res + sx]
			verts[idx] = Vector3(world_x, h, world_z)
			uvs[idx] = Vector2(float(gx) / float(grid_n - 1), uv_v)

	# Second pass: central-difference normals & December Hong Kong hillside vertex colors
	var base_y: float = min_elevation_m if use_absolute_hkpd_y else 0.0
	var res_y: float = reservoir_elevation_m if use_absolute_hkpd_y else (reservoir_elevation_m - min_elevation_m)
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
			var nrm: Vector3 = Vector3(-dh_dx, 1.0, -dh_dz).normalized()
			normals[idx] = nrm
			colors[idx] = _terrain_vertex_color(verts[idx], nrm, base_y, res_y)

	# Indices (counter-clockwise winding when viewed from +Y)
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
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92
	mat.metallic = 0.0
	_mesh_instance.mesh = arr_mesh
	_mesh_instance.material_override = mat
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _terrain_vertex_color(pos: Vector3, normal: Vector3, base_y: float, res_y: float) -> Color:
	var slope_deg: float = rad_to_deg(acos(clampf(normal.y, -1.0, 1.0)))
	# Flat Shing Mun Reservoir surface on northern edge
	if pos.z < reservoir_max_z and absf(pos.y - res_y) < 0.75 and slope_deg < 2.5:
		return Color(0.11, 0.21, 0.28)

	var t: float = clampf((pos.y - base_y) / maxf(1.0, height_scale_m), 0.0, 1.0)
	# Subtropical December Hong Kong hillside palette: dark scrub gullies -> muted dry ridge grass -> granite scree
	var col_valley := Color(0.17, 0.25, 0.16)
	var col_scrub := Color(0.25, 0.32, 0.19)
	var col_ridge := Color(0.39, 0.37, 0.26)
	var col_summit := Color(0.47, 0.44, 0.35)
	var col_rock := Color(0.34, 0.33, 0.31)

	var c: Color
	if t < 0.35:
		c = col_valley.lerp(col_scrub, t / 0.35)
	elif t < 0.72:
		c = col_scrub.lerp(col_ridge, (t - 0.35) / 0.37)
	else:
		c = col_ridge.lerp(col_summit, (t - 0.72) / 0.28)

	# Steep slopes (>32 deg) expose darker weathered granite/earth (also hints unwalkable >40 deg slopes)
	var rock_blend: float = clampf((slope_deg - 28.0) / 20.0, 0.0, 0.85)
	c = c.lerp(col_rock, rock_blend)

	# Subtle 10m topographic contour line accent for RTT terrain readability
	var rem: float = fposmod(pos.y, 10.0)
	if rem < 0.22 or rem > 9.78:
		c = c.darkened(0.14)
	return c


func _build_collider() -> void:
	var stride: int = maxi(1, mesh_stride)
	var grid_n: int = (source_res - 1) / stride + 1
	var step_m: float = map_size_m / float(grid_n - 1)

	# Use uniform scale on CollisionShape3D (step_m) and divide map_data heights by step_m
	# so Jolt Physics gets exact 1:1 world coordinates with zero non-uniform scale distortion.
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
