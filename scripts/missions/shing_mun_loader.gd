@tool
class_name ShingMunLoader
extends Node3D
## Step 4 Mission Controller: loads Shing Mun terrain, instantiates fortifications & vent shafts
## from fortifications_shing_mun.json, snaps them via downward raycasts onto the terrain collider,
## renders the toggleable London Streets tunnel overlay, and configures NavigationRegion3D.

signal battlefield_ready

const PILLBOX_SCENE: PackedScene = preload("res://scenes/fortifications/pillbox.tscn")
const OP_SCENE: PackedScene = preload("res://scenes/fortifications/observation_post.tscn")
const VENT_SCENE: PackedScene = preload("res://scenes/fortifications/vent_shaft.tscn")

@export_file("*.json") var fortifications_json_path: String = "res://data/maps/fortifications_shing_mun.json"
@export var auto_bake_navmesh_at_runtime: bool = false
@export var show_tunnels: bool = true:
	set(value):
		show_tunnels = value
		_apply_tunnel_visibility()
@export var show_firing_arcs: bool = true:
	set(value):
		show_firing_arcs = value
		_apply_firing_arc_visibility()
@export var night_mode: bool = true:
	set(value):
		night_mode = value
		_apply_lighting_mode()

@export_tool_button("Rebuild Battlefield") var rebuild_action: Callable = rebuild_battlefield

@onready var terrain: HeightmapTerrain = $NavigationRegion3D/HeightmapTerrain
@onready var nav_region: NavigationRegion3D = $NavigationRegion3D
@onready var fortifications_root: Node3D = $Fortifications
@onready var vent_shafts_root: Node3D = $VentShafts
@onready var tunnel_overlay_root: Node3D = $TunnelOverlay
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $MoonLight

var fortification_nodes: Dictionary = {}
var vent_nodes: Dictionary = {}
var tunnel_records: Array = []
var raycast_snap_results: Dictionary = {}
var _pending_physics_snap: bool = false
var _is_built: bool = false


func _ready() -> void:
	rebuild_battlefield()
	_apply_lighting_mode()
	if not Engine.is_editor_hint():
		_pending_physics_snap = true


func _physics_process(_delta: float) -> void:
	if _pending_physics_snap:
		_pending_physics_snap = false
		snap_all_via_raycast()
		if auto_bake_navmesh_at_runtime:
			bake_navmesh()
		battlefield_ready.emit()


func rebuild_battlefield() -> void:
	if terrain == null:
		terrain = get_node_or_null("NavigationRegion3D/HeightmapTerrain") as HeightmapTerrain
	if nav_region == null:
		nav_region = get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	if fortifications_root == null:
		fortifications_root = get_node_or_null("Fortifications") as Node3D
	if vent_shafts_root == null:
		vent_shafts_root = get_node_or_null("VentShafts") as Node3D
	if tunnel_overlay_root == null:
		tunnel_overlay_root = get_node_or_null("TunnelOverlay") as Node3D

	if terrain == null or fortifications_root == null or vent_shafts_root == null:
		push_error("ShingMunLoader: required scene child nodes missing.")
		return

	if not terrain.build_terrain():
		return

	var manifest: Dictionary = _load_manifest()
	if manifest.is_empty():
		return

	_clear_children(fortifications_root)
	_clear_children(vent_shafts_root)
	_clear_children(tunnel_overlay_root)
	fortification_nodes.clear()
	vent_nodes.clear()
	raycast_snap_results.clear()

	# 1. Instantiate Pillboxes & OP-01
	var forts: Array = manifest.get("fortifications", []) as Array
	for item: Variant in forts:
		if not (item is Dictionary):
			continue
		var fdict: Dictionary = item as Dictionary
		var fid: String = String(fdict.get("id", "UNKNOWN"))
		var ftype: String = String(fdict.get("type", "pillbox"))
		var wp: Dictionary = fdict.get("world_pos", {}) as Dictionary
		var gx: float = float(wp.get("x", 0.0))
		var gz: float = float(wp.get("z", 0.0))
		var gy: float = terrain.get_elevation_at(gx, gz)

		var scene: PackedScene = OP_SCENE if ftype == "observation_post" else PILLBOX_SCENE
		var node := scene.instantiate() as FortificationNode
		node.name = fid
		node.configure_from_dict(fdict)
		node.position = Vector3(gx, gy, gz)
		fortifications_root.add_child(node)
		fortification_nodes[fid] = node

	# 2. Instantiate Surface Ventilation Shafts
	var vents: Array = manifest.get("vent_shafts", []) as Array
	for v_item: Variant in vents:
		if not (v_item is Dictionary):
			continue
		var vdict: Dictionary = v_item as Dictionary
		var vid: String = String(vdict.get("id", "vent"))
		var wp: Dictionary = vdict.get("world_pos", {}) as Dictionary
		var gx: float = float(wp.get("x", 0.0))
		var gz: float = float(wp.get("z", 0.0))
		var gy: float = terrain.get_elevation_at(gx, gz)

		var vnode := VENT_SCENE.instantiate() as VentShaftNode
		vnode.name = vid
		vnode.configure_from_dict(vdict)
		vnode.position = Vector3(gx, gy, gz)
		vent_shafts_root.add_child(vnode)
		vent_nodes[vid] = vnode

	# 3. Build London Streets Underground Tunnel Overlay
	tunnel_records = manifest.get("tunnels", []) as Array
	_build_tunnel_overlay()

	# 4. Configure NavigationMesh (slopes > 40 deg unwalkable)
	_configure_navigation_mesh()

	_apply_tunnel_visibility()
	_apply_firing_arc_visibility()
	_is_built = true


func snap_all_via_raycast() -> int:
	## Raycasts straight down from (x, 500, z) against layer 1 (terrain) to snap
	## every fortification and vent shaft onto the Jolt HeightMapShape3D collider.
	var world: World3D = get_world_3d()
	if world == null:
		return 0
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return 0

	var hits: int = 0
	for fid: Variant in fortification_nodes.keys():
		var fnode: FortificationNode = fortification_nodes[fid] as FortificationNode
		var hit_y: Variant = _raycast_terrain_y(space, fnode.global_position.x, fnode.global_position.z)
		if hit_y != null:
			var y_val: float = float(hit_y)
			fnode.global_position = Vector3(fnode.global_position.x, y_val, fnode.global_position.z)
			raycast_snap_results[String(fid)] = y_val
			hits += 1

	for vid: Variant in vent_nodes.keys():
		var vnode: VentShaftNode = vent_nodes[vid] as VentShaftNode
		var hit_y: Variant = _raycast_terrain_y(space, vnode.global_position.x, vnode.global_position.z)
		if hit_y != null:
			var y_val: float = float(hit_y)
			vnode.global_position = Vector3(vnode.global_position.x, y_val, vnode.global_position.z)
			raycast_snap_results[String(vid)] = y_val
			hits += 1

	return hits


func bake_navmesh() -> void:
	if nav_region == null or nav_region.navigation_mesh == null:
		_configure_navigation_mesh()
	if nav_region != null:
		nav_region.bake_navigation_mesh(false)


func toggle_tunnels() -> bool:
	show_tunnels = not show_tunnels
	return show_tunnels


func toggle_firing_arcs() -> bool:
	show_firing_arcs = not show_firing_arcs
	return show_firing_arcs


func toggle_lighting() -> bool:
	night_mode = not night_mode
	return night_mode


func _raycast_terrain_y(space: PhysicsDirectSpaceState3D, x: float, z: float) -> Variant:
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(x, 500.0, z),
		Vector3(x, 0.0, z),
		1 # layer_1: terrain only
	)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var result: Dictionary = space.intersect_ray(query)
	if result.is_empty():
		return null
	var hit_pos: Vector3 = result["position"] as Vector3
	return hit_pos.y


func _build_tunnel_overlay() -> void:
	if tunnel_overlay_root == null:
		return

	var ribbon_mat := StandardMaterial3D.new()
	ribbon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ribbon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ribbon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ribbon_mat.albedo_color = Color(0.22, 0.88, 1.0, 0.78)

	for t_item: Variant in tunnel_records:
		if not (t_item is Dictionary):
			continue
		var tdict: Dictionary = t_item as Dictionary
		var from_id: String = String(tdict.get("from", ""))
		var to_id: String = String(tdict.get("to", ""))
		if not fortification_nodes.has(from_id) or not fortification_nodes.has(to_id):
			continue

		var a_pos: Vector3 = (fortification_nodes[from_id] as Node3D).position
		var b_pos: Vector3 = (fortification_nodes[to_id] as Node3D).position
		var mesh_inst := MeshInstance3D.new()
		mesh_inst.name = String(tdict.get("id", "tunnel"))
		mesh_inst.mesh = _build_terrain_ribbon(a_pos, b_pos, 1.35, 2.2, 24)
		mesh_inst.material_override = ribbon_mat
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tunnel_overlay_root.add_child(mesh_inst)

		# Street name label at midpoint
		var mid_x: float = (a_pos.x + b_pos.x) * 0.5
		var mid_z: float = (a_pos.z + b_pos.z) * 0.5
		var mid_y: float = terrain.get_elevation_at(mid_x, mid_z) + 5.0
		var name_dict: Dictionary = tdict.get("name", {}) as Dictionary
		var lbl := Label3D.new()
		lbl.name = "%s_Label" % mesh_inst.name
		lbl.position = Vector3(mid_x, mid_y, mid_z)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.modulate = Color(0.45, 0.94, 1.0, 0.95)
		lbl.outline_modulate = Color(0.03, 0.06, 0.1, 1.0)
		lbl.font_size = 48
		lbl.outline_size = 12
		lbl.pixel_size = 0.022
		lbl.text = String(name_dict.get("en", mesh_inst.name))
		tunnel_overlay_root.add_child(lbl)


func _build_terrain_ribbon(
	from_pos: Vector3,
	to_pos: Vector3,
	half_width: float,
	height_offset: float,
	segments: int
) -> ArrayMesh:
	var dir_2d := Vector2(to_pos.x - from_pos.x, to_pos.z - from_pos.z)
	if dir_2d.length_squared() < 0.001:
		return ArrayMesh.new()
	var right_2d: Vector2 = Vector2(-dir_2d.y, dir_2d.x).normalized() * half_width

	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in (segments + 1):
		var t: float = float(i) / float(segments)
		var x: float = lerpf(from_pos.x, to_pos.x, t)
		var z: float = lerpf(from_pos.z, to_pos.z, t)
		var lx: float = x - right_2d.x
		var lz: float = z - right_2d.y
		var rx: float = x + right_2d.x
		var rz: float = z + right_2d.y
		verts.append(Vector3(lx, terrain.get_elevation_at(lx, lz) + height_offset, lz))
		verts.append(Vector3(rx, terrain.get_elevation_at(rx, rz) + height_offset, rz))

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


func _configure_navigation_mesh() -> void:
	if nav_region == null:
		return
	var nav_mesh := nav_region.navigation_mesh
	if nav_mesh == null:
		nav_mesh = NavigationMesh.new()
		nav_region.navigation_mesh = nav_mesh
	# Step 4.3: slopes > 40 deg marked unwalkable; parse terrain + fortifications
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_collision_mask = 1 | 2
	nav_mesh.cell_size = 0.5
	nav_mesh.cell_height = 0.25
	nav_mesh.agent_radius = 0.5
	nav_mesh.agent_height = 1.75
	nav_mesh.agent_max_climb = 0.5
	nav_mesh.agent_max_slope = 40.0


func _apply_tunnel_visibility() -> void:
	if tunnel_overlay_root != null:
		tunnel_overlay_root.visible = show_tunnels
	for vid: Variant in vent_nodes.keys():
		var vnode: VentShaftNode = vent_nodes[vid] as VentShaftNode
		if is_instance_valid(vnode):
			vnode.set_highlight_visible(show_tunnels)


func _apply_firing_arc_visibility() -> void:
	for fid: Variant in fortification_nodes.keys():
		var fnode: FortificationNode = fortification_nodes[fid] as FortificationNode
		if is_instance_valid(fnode):
			fnode.set_overlay_visible(show_firing_arcs)


func _apply_lighting_mode() -> void:
	if sun_light == null:
		sun_light = get_node_or_null("MoonLight") as DirectionalLight3D
	if world_env == null:
		world_env = get_node_or_null("WorldEnvironment") as WorldEnvironment
	if sun_light == null or world_env == null or world_env.environment == null:
		return

	var env: Environment = world_env.environment
	var sky_mat: ProceduralSkyMaterial = null
	if env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
		sky_mat = env.sky.sky_material as ProceduralSkyMaterial

	if night_mode:
		# Night of 9-10 December 1941 (~21:00): cool moonlit darkness with readable silhouette contrast
		sun_light.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
		sun_light.light_color = Color(0.68, 0.78, 0.98)
		sun_light.light_energy = 0.68
		env.ambient_light_color = Color(0.18, 0.24, 0.34)
		env.ambient_light_energy = 0.55
		env.fog_light_color = Color(0.08, 0.11, 0.17)
		env.fog_density = 0.0016
		if sky_mat != null:
			sky_mat.sky_top_color = Color(0.03, 0.05, 0.10)
			sky_mat.sky_horizon_color = Color(0.09, 0.13, 0.20)
			sky_mat.ground_bottom_color = Color(0.04, 0.05, 0.07)
			sky_mat.ground_horizon_color = Color(0.08, 0.10, 0.14)
	else:
		# Subtropical December Hong Kong daylight inspection mode
		sun_light.rotation_degrees = Vector3(-48.0, -45.0, 0.0)
		sun_light.light_color = Color(1.0, 0.95, 0.86)
		sun_light.light_energy = 1.65
		env.ambient_light_color = Color(0.68, 0.74, 0.80)
		env.ambient_light_energy = 0.75
		env.fog_light_color = Color(0.62, 0.68, 0.74)
		env.fog_density = 0.0005
		if sky_mat != null:
			sky_mat.sky_top_color = Color(0.24, 0.44, 0.70)
			sky_mat.sky_horizon_color = Color(0.64, 0.72, 0.78)
			sky_mat.ground_bottom_color = Color(0.18, 0.20, 0.16)
			sky_mat.ground_horizon_color = Color(0.50, 0.56, 0.58)


func _load_manifest() -> Dictionary:
	if not FileAccess.file_exists(fortifications_json_path):
		push_error("ShingMunLoader: manifest not found: %s" % fortifications_json_path)
		return {}
	var text: String = FileAccess.get_file_as_string(fortifications_json_path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("ShingMunLoader: invalid JSON in %s" % fortifications_json_path)
		return {}
	return parsed as Dictionary


func _clear_children(parent: Node) -> void:
	if parent == null:
		return
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
