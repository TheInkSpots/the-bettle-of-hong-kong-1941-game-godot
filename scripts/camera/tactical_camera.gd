class_name TacticalCamera
extends Node3D
## Tactical RTT camera & squad command controller for Shing Mun Redoubt.
## - WASD/Arrows pan, Q/E or MMB orbit, Scroll zoom
## - Left-click select Allied squad (or artillery barrage target when armed)
## - Right-click move / garrison Pillbox / underground tunnel transit
## - Space: Tactical Pause, Z: 25% Slow-Mo, B: Arm Artillery, R: Repair Phone, G: Mills Bomb

@export var pan_speed: float = 110.0
@export var rotate_speed_deg: float = 75.0
@export var zoom_step: float = 24.0
@export var min_zoom: float = 45.0
@export var max_zoom: float = 360.0
@export var map_bound: float = 285.0

@onready var camera: Camera3D = $Camera3D
@onready var mission: ShingMunLoader = get_parent() as ShingMunLoader
@onready var hud: MissionHUD = get_node_or_null("../HUD") as MissionHUD

var artillery_targeting: bool = false
var _zoom_distance: float = 225.0
var _yaw_deg: float = -12.0
var _dragging_orbit: bool = false


func _ready() -> void:
	_update_camera_transform()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_distance = clampf(_zoom_distance - zoom_step, min_zoom, max_zoom)
			_update_camera_transform()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_distance = clampf(_zoom_distance + zoom_step, min_zoom, max_zoom)
			_update_camera_transform()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_orbit = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_handle_left_click(mb.position)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_handle_right_click(mb.position, mb.shift_pressed)
	elif event is InputEventMouseMotion and _dragging_orbit:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_yaw_deg -= mm.relative.x * 0.25
		_update_camera_transform()
	elif event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode >= KEY_1 and ke.keycode <= KEY_8:
			var idx: int = int(ke.keycode - KEY_1)
			if mission != null and idx < mission.allied_squads.size():
				mission.select_squad(mission.allied_squads[idx])

	if mission == null:
		return
	if event.is_action_pressed("toggle_tunnels"):
		mission.toggle_tunnels()
	elif event.is_action_pressed("toggle_firing_arcs"):
		mission.toggle_firing_arcs()
	elif event.is_action_pressed("toggle_lighting"):
		mission.toggle_lighting()
	elif event.is_action_pressed("tactical_pause"):
		mission.set_tactical_pause(not mission.tactical_paused)
	elif event.is_action_pressed("tactical_slowmo"):
		mission.set_slow_mo(not mission.slow_mo_active)
	elif event.is_action_pressed("call_barrage"):
		artillery_targeting = not artillery_targeting
		if hud != null:
			hud.set_artillery_armed(artillery_targeting)
	elif event.is_action_pressed("repair_phone"):
		if mission.selected_squad != null:
			mission.repair_telephone_line(mission.selected_squad)
	elif event.is_action_pressed("throw_grenade"):
		if mission.selected_squad != null:
			var hit_p: Variant = _raycast_terrain(get_viewport().get_mouse_position())
			if hit_p != null:
				mission.selected_squad.throw_mills_bomb(hit_p as Vector3, mission.ija_squads)


func _process(delta: float) -> void:
	# Allow camera panning even during Tactical Pause (using unscaled real frame delta approximation)
	var cam_dt: float = delta if Engine.time_scale > 0.01 else (1.0 / 60.0)
	var move_input := Vector2.ZERO
	if Input.is_action_pressed("cam_forward"):
		move_input.y -= 1.0
	if Input.is_action_pressed("cam_back"):
		move_input.y += 1.0
	if Input.is_action_pressed("cam_left"):
		move_input.x -= 1.0
	if Input.is_action_pressed("cam_right"):
		move_input.x += 1.0

	if move_input.length_squared() > 0.0:
		move_input = move_input.normalized()
		var yaw_rad: float = deg_to_rad(_yaw_deg)
		var forward := Vector3(-sin(yaw_rad), 0.0, -cos(yaw_rad))
		var right := Vector3(cos(yaw_rad), 0.0, -sin(yaw_rad))
		var speed_scale: float = clampf(_zoom_distance / 180.0, 0.5, 2.2)
		var delta_pos: Vector3 = (right * move_input.x - forward * move_input.y) * pan_speed * speed_scale * cam_dt
		position.x = clampf(position.x + delta_pos.x, -map_bound, map_bound)
		position.z = clampf(position.z + delta_pos.z, -map_bound, map_bound)

	if Input.is_action_pressed("cam_rotate_left"):
		_yaw_deg += rotate_speed_deg * cam_dt
	if Input.is_action_pressed("cam_rotate_right"):
		_yaw_deg -= rotate_speed_deg * cam_dt

	if mission != null and mission.terrain != null:
		var target_y: float = mission.terrain.get_elevation_at(position.x, position.z)
		position.y = lerpf(position.y, target_y, clampf(cam_dt * 8.0, 0.0, 1.0))
		# Drive global foliage wind interaction shader uniform from selected squad or camera focus
		var focus_p: Vector3 = position
		if mission.selected_squad != null and is_instance_valid(mission.selected_squad) and mission.selected_squad.is_on_surface():
			focus_p = mission.selected_squad.global_position
		RenderingServer.global_shader_parameter_set("focus_position", focus_p)

	_update_camera_transform()


func _physics_process(_delta: float) -> void:
	if hud == null or camera == null or mission == null or mission.terrain == null:
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var hit_p: Variant = _raycast_terrain(viewport.get_mouse_position())
	if hit_p != null:
		var p: Vector3 = hit_p as Vector3
		var easting: float = mission.terrain.origin_easting + p.x
		var northing: float = mission.terrain.origin_northing - p.z
		hud.update_cursor_readout(easting, northing, p)


func _handle_left_click(screen_pos: Vector2) -> void:
	if mission == null:
		return
	var hit_p: Variant = _raycast_terrain(screen_pos)
	if hit_p == null:
		return
	var world_p: Vector3 = hit_p as Vector3

	if artillery_targeting:
		artillery_targeting = false
		if hud != null:
			hud.set_artillery_armed(false)
		mission.call_defensive_barrage(world_p)
		return

	# Pick nearest Allied squad within 14m of click
	var best_sq: SquadUnit = null
	var best_d: float = 14.0
	for sq: SquadUnit in mission.allied_squads:
		if not is_instance_valid(sq) or not sq.is_alive():
			continue
		var d: float = Vector2(sq.global_position.x - world_p.x, sq.global_position.z - world_p.z).length()
		if d < best_d:
			best_d = d
			best_sq = sq
	if best_sq != null:
		mission.select_squad(best_sq)


func _handle_right_click(screen_pos: Vector2, sprint: bool) -> void:
	if mission == null or mission.selected_squad == null:
		return
	if artillery_targeting:
		artillery_targeting = false
		if hud != null:
			hud.set_artillery_armed(false)
		return

	var hit_p: Variant = _raycast_terrain(screen_pos)
	if hit_p == null:
		return
	var world_p: Vector3 = hit_p as Vector3

	# Check if user right-clicked on a Fortification -> Garrison or Underground Tunnel Transit!
	for fid: Variant in mission.fortification_nodes.keys():
		var fort: FortificationNode = mission.fortification_nodes[fid] as FortificationNode
		if fort == null or fort.is_neutralized:
			continue
		var d: float = Vector2(fort.global_position.x - world_p.x, fort.global_position.z - world_p.z).length()
		if d <= 12.0:
			if mission.selected_squad.posture == SquadUnit.Posture.GARRISONED:
				if mission.order_tunnel_transit(mission.selected_squad, fort.fortification_id):
					return
			mission.selected_squad.command_garrison(fort)
			return

	mission.selected_squad.command_move_to(world_p, sprint)


func _raycast_terrain(screen_pos: Vector2) -> Variant:
	if camera == null:
		return null
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return null
	var ray_origin: Vector3 = camera.project_ray_origin(screen_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(screen_pos)
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * 1600.0, 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return null
	return hit["position"] as Vector3


func _update_camera_transform() -> void:
	if camera == null:
		return
	rotation_degrees = Vector3(0.0, _yaw_deg, 0.0)
	var zoom_t: float = clampf((_zoom_distance - min_zoom) / (max_zoom - min_zoom), 0.0, 1.0)
	var pitch_deg: float = lerpf(36.0, 62.0, zoom_t)
	var pitch_rad: float = deg_to_rad(pitch_deg)
	camera.position = Vector3(0.0, sin(pitch_rad) * _zoom_distance, cos(pitch_rad) * _zoom_distance)
	camera.rotation_degrees = Vector3(-pitch_deg, 0.0, 0.0)
