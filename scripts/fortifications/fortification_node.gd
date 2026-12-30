@tool
class_name FortificationNode
extends Node3D
## Concrete fortification (Pillbox or Artillery Observation Post) with Blender GLB mesh,
## historical 100-deg/180-deg firing arc + 18m dead-ground blind zone, garrisoning, and satchel damage.

signal garrison_changed(fortification: FortificationNode, squad: Node3D)
signal fortification_damaged(fortification: FortificationNode, hp: float, max_hp: float)
signal fortification_neutralized(fortification: FortificationNode)

@export var fortification_id: String = "PB-400"
@export var display_name_en: String = "Pillbox"
@export var display_name_zh: String = "機槍堡"
@export var fortification_type: String = "pillbox"
@export var facing_azimuth_deg: float = 0.0
@export var firing_arc_deg: float = 100.0
@export var dead_ground_radius_m: float = 18.0
@export var firing_arc_range_m: float = 95.0
@export var armor_tier: String = "heavy_concrete"
@export var max_integrity: float = 100.0
@export var connected_tunnels: PackedStringArray = PackedStringArray()
@export var nearby_vent_shafts: PackedStringArray = PackedStringArray()

var integrity: float = 100.0
var is_neutralized: bool = false
var garrisoned_squad: Node3D = null

@onready var _label: Label3D = get_node_or_null("Label3D") as Label3D
@onready var _bunker_light: OmniLight3D = get_node_or_null("BunkerLight") as OmniLight3D

var _arc_overlay: Node3D = null


func _ready() -> void:
	add_to_group("fortifications")
	integrity = max_integrity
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
	firing_arc_range_m = 135.0 if fortification_type == "observation_post" else 110.0
	armor_tier = String(data.get("armor_tier", "heavy_concrete"))
	max_integrity = 150.0 if fortification_type == "observation_post" else 100.0
	integrity = max_integrity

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
	_refresh_label()
	_rebuild_tactical_overlays()


func is_garrisoned() -> bool:
	return garrisoned_squad != null and is_instance_valid(garrisoned_squad) and not is_neutralized


func set_garrison(squad: Node3D) -> bool:
	if is_neutralized:
		return false
	if squad != null and is_garrisoned() and garrisoned_squad != squad:
		return false
	garrisoned_squad = squad
	_refresh_label()
	if _bunker_light != null:
		_bunker_light.light_energy = 2.6 if is_garrisoned() else 0.8
	garrison_changed.emit(self, squad)
	return true


func clear_garrison(squad: Node3D = null) -> void:
	if squad == null or garrisoned_squad == squad:
		garrisoned_squad = null
		_refresh_label()
		if _bunker_light != null:
			_bunker_light.light_energy = 0.8 if not is_neutralized else 0.0
		garrison_changed.emit(self, null)


func is_target_in_firing_arc(target_world_pos: Vector3) -> bool:
	## Enforces historical Pillbox geometry:
	## 1) Dead ground: targets within dead_ground_radius_m (18m) cannot be engaged by loophole MG.
	## 2) Fixed loophole arc: target must lie within +/- (firing_arc_deg / 2) of forward (-Z).
	if is_neutralized:
		return false
	var delta := Vector2(target_world_pos.x - global_position.x, target_world_pos.z - global_position.z)
	var dist: float = delta.length()
	if dist < dead_ground_radius_m or dist > firing_arc_range_m:
		return false
	var fwd: Vector3 = get_forward_world_dir()
	var fwd_2d := Vector2(fwd.x, fwd.z).normalized()
	var dir_2d: Vector2 = delta / dist
	var cos_half: float = cos(deg_to_rad(firing_arc_deg * 0.5))
	return fwd_2d.dot(dir_2d) >= cos_half


func is_in_dead_ground(target_world_pos: Vector3) -> bool:
	var dist: float = Vector2(
		target_world_pos.x - global_position.x,
		target_world_pos.z - global_position.z
	).length()
	return dist <= dead_ground_radius_m


func get_rear_assault_position() -> Vector3:
	# Local +Z is the rear door (opposite the -Z loophole)
	return global_position + global_basis.z * 5.2


func apply_satchel_damage(amount: float) -> void:
	if is_neutralized:
		return
	integrity = maxf(0.0, integrity - amount)
	fortification_damaged.emit(self, integrity, max_integrity)
	if garrisoned_squad != null and is_instance_valid(garrisoned_squad):
		if garrisoned_squad.has_method("apply_damage"):
			garrisoned_squad.call("apply_damage", amount * 0.75, 110.0, true)
	if integrity <= 0.0:
		is_neutralized = true
		if garrisoned_squad != null and is_instance_valid(garrisoned_squad):
			if garrisoned_squad.has_method("eject_from_garrison"):
				garrisoned_squad.call("eject_from_garrison")
		garrisoned_squad = null
		if _bunker_light != null:
			_bunker_light.light_energy = 0.0
		set_overlay_visible(false)
		_refresh_label()
		fortification_neutralized.emit(self)
	else:
		_refresh_label()


func set_overlay_visible(is_visible: bool) -> void:
	if _arc_overlay != null:
		_arc_overlay.visible = is_visible and not is_neutralized


func get_forward_world_dir() -> Vector3:
	return (-global_basis.z).normalized()


func _refresh_label() -> void:
	if _label == null:
		_label = get_node_or_null("Label3D") as Label3D
	if _label == null:
		return
	if is_neutralized:
		_label.text = "%s [NEUTRALIZED]" % fortification_id
		_label.modulate = Color(0.85, 0.25, 0.22, 1.0)
	elif is_garrisoned():
		_label.text = "%s [GARRISONED %.0f%%]" % [fortification_id, (integrity / maxf(1.0, max_integrity)) * 100.0]
		_label.modulate = Color(0.55, 0.92, 1.0, 1.0) if fortification_type == "observation_post" else Color(1.0, 0.88, 0.45, 1.0)
	else:
		_label.text = "%s [EMPTY]" % fortification_id
		_label.modulate = Color(0.75, 0.75, 0.72, 0.85)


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
