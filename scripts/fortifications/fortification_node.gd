@tool
class_name FortificationNode
extends Node3D
## Concrete fortification (Pillbox or Artillery Observation Post) with
## historical firing arc cone and dead-ground blind ring visualization.

@export var fortification_id: String = "PB-400"
@export var display_name_en: String = "Pillbox"
@export var display_name_zh: String = "機槍堡"
@export var fortification_type: String = "pillbox"
@export var facing_azimuth_deg: float = 0.0
@export var firing_arc_deg: float = 100.0
@export var dead_ground_radius_m: float = 18.0
@export var firing_arc_range_m: float = 95.0
@export var armor_tier: String = "heavy_concrete"
@export var connected_tunnels: PackedStringArray = PackedStringArray()
@export var nearby_vent_shafts: PackedStringArray = PackedStringArray()

@onready var _label: Label3D = get_node_or_null("Label3D") as Label3D

var _arc_overlay: Node3D = null


func _ready() -> void:
	apply_configuration()


func configure_from_dict(data: Dictionary) -> void:
	fortification_id = String(data.get("id", fortification_id))
	var name_dict: Dictionary = data.get("name", {}) as Dictionary
	display_name_en = String(name_dict.get("en", fortification_id))
	display_name_zh = String(name_dict.get("zh-HK", fortification_id))
	fortification_type = String(data.get("type", fortification_type))
	facing_azimuth_deg = float(data.get("facing_azimuth_deg", 0.0))
	firing_arc_deg = float(data.get("firing_arc_deg", 100.0))
	dead_ground_radius_m = float(data.get("dead_ground_radius_m", 18.0))
	firing_arc_range_m = 135.0 if fortification_type == "observation_post" else 95.0
	armor_tier = String(data.get("armor_tier", "heavy_concrete"))

	var raw_tunnels: Array = data.get("connected_tunnels", []) as Array
	var t_arr := PackedStringArray()
	for t: Variant in raw_tunnels:
		t_arr.append(String(t))
	connected_tunnels = t_arr

	var raw_vents: Array = data.get("nearby_vent_shafts", []) as Array
	var v_arr := PackedStringArray()
	for v: Variant in raw_vents:
		v_arr.append(String(v))
	nearby_vent_shafts = v_arr

	if is_inside_tree():
		apply_configuration()


func apply_configuration() -> void:
	# Azimuth 0 deg = North (-Z), 90 deg = East (+X) -> Y rotation is -azimuth.
	rotation = Vector3(0.0, -deg_to_rad(facing_azimuth_deg), 0.0)
	if _label == null:
		_label = get_node_or_null("Label3D") as Label3D
	if _label != null:
		_label.text = fortification_id
	_rebuild_tactical_overlays()


func set_overlay_visible(is_visible: bool) -> void:
	if _arc_overlay != null:
		_arc_overlay.visible = is_visible


func get_forward_world_dir() -> Vector3:
	return (-global_basis.z).normalized()


func _rebuild_tactical_overlays() -> void:
	_arc_overlay = get_node_or_null("TacticalOverlay") as Node3D
	if _arc_overlay == null:
		_arc_overlay = Node3D.new()
		_arc_overlay.name = "TacticalOverlay"
		add_child(_arc_overlay)

	for child: Node in _arc_overlay.get_children():
		child.queue_free()

	# 1. Firing arc sector (from dead_ground_radius_m out to firing_arc_range_m, centered on -Z)
	var sector_mesh := _build_sector_mesh(
		dead_ground_radius_m,
		firing_arc_range_m,
		firing_arc_deg,
		24,
		1.5
	)
	var sector_mat := StandardMaterial3D.new()
	sector_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sector_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sector_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	sector_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	sector_mat.albedo_color = (
		Color(0.32, 0.78, 1.0, 0.14)
		if fortification_type == "observation_post"
		else Color(1.0, 0.68, 0.22, 0.18)
	)
	var sector_mi := MeshInstance3D.new()
	sector_mi.name = "FiringArcMesh"
	sector_mi.mesh = sector_mesh
	sector_mi.material_override = sector_mat
	sector_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc_overlay.add_child(sector_mi)

	# 2. Dead-ground blind zone ring (0..dead_ground_radius_m, 360 deg around pillbox)
	if dead_ground_radius_m > 0.5:
		var dg_mesh := _build_sector_mesh(2.5, dead_ground_radius_m, 360.0, 32, 1.2)
		var dg_mat := StandardMaterial3D.new()
		dg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dg_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		dg_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		dg_mat.albedo_color = Color(0.95, 0.24, 0.20, 0.16)
		var dg_mi := MeshInstance3D.new()
		dg_mi.name = "DeadGroundMesh"
		dg_mi.mesh = dg_mesh
		dg_mi.material_override = dg_mat
		dg_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_arc_overlay.add_child(dg_mi)


func _build_sector_mesh(
	inner_r: float,
	outer_r: float,
	arc_deg: float,
	segments: int,
	y_offset: float
) -> ArrayMesh:
	var half_rad: float = deg_to_rad(arc_deg * 0.5)
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()

	for i in (segments + 1):
		var t: float = float(i) / float(segments)
		var ang: float = lerpf(-half_rad, half_rad, t)
		var dir_x: float = sin(ang)
		var dir_z: float = -cos(ang)
		verts.append(Vector3(dir_x * inner_r, y_offset, dir_z * inner_r))
		verts.append(Vector3(dir_x * outer_r, y_offset, dir_z * outer_r))

	for i in segments:
		var b: int = i * 2
		indices.append(b)
		indices.append(b + 1)
		indices.append(b + 3)
		indices.append(b)
		indices.append(b + 3)
		indices.append(b + 2)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
