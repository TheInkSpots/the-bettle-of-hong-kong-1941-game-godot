class_name TacticalCamera
extends Node3D
## Tactical RTT camera rig for Shing Mun Redoubt: WASD pan, Q/E or RMB orbit,
## mouse wheel zoom, terrain-following pivot height, and live GIS cursor readout.

@export var pan_speed: float = 110.0
@export var rotate_speed_deg: float = 75.0
@export var zoom_step: float = 24.0
@export var min_zoom: float = 45.0
@export var max_zoom: float = 360.0
@export var map_bound: float = 285.0

@onready var camera: Camera3D = $Camera3D
@onready var mission: ShingMunLoader = get_parent() as ShingMunLoader
@onready var status_label: Label = get_node_or_null("../HUD/TopLeft/VBox/StatusLabel") as Label
@onready var cursor_label: Label = get_node_or_null("../HUD/BottomLeft/CursorLabel") as Label

var _zoom_distance: float = 225.0
var _yaw_deg: float = -12.0
var _dragging_orbit: bool = false


func _ready() -> void:
	_update_camera_transform()
	_refresh_status_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_distance = clampf(_zoom_distance - zoom_step, min_zoom, max_zoom)
			_update_camera_transform()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_distance = clampf(_zoom_distance + zoom_step, min_zoom, max_zoom)
			_update_camera_transform()
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_orbit = mb.pressed
	elif event is InputEventMouseMotion and _dragging_orbit:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_yaw_deg -= mm.relative.x * 0.25
		_update_camera_transform()
	elif event.is_action_pressed("toggle_tunnels") and mission != null:
		mission.toggle_tunnels()
		_refresh_status_hud()
	elif event.is_action_pressed("toggle_firing_arcs") and mission != null:
		mission.toggle_firing_arcs()
		_refresh_status_hud()
	elif event.is_action_pressed("toggle_lighting") and mission != null:
		mission.toggle_lighting()
		_refresh_status_hud()


func _process(delta: float) -> void:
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
		var delta_pos: Vector3 = (right * move_input.x - forward * move_input.y) * pan_speed * speed_scale * delta
		position.x = clampf(position.x + delta_pos.x, -map_bound, map_bound)
		position.z = clampf(position.z + delta_pos.z, -map_bound, map_bound)

	if Input.is_action_pressed("cam_rotate_left"):
		_yaw_deg += rotate_speed_deg * delta
	if Input.is_action_pressed("cam_rotate_right"):
		_yaw_deg -= rotate_speed_deg * delta

	if mission != null and mission.terrain != null:
		var target_y: float = mission.terrain.get_elevation_at(position.x, position.z)
		position.y = lerpf(position.y, target_y, clampf(delta * 8.0, 0.0, 1.0))

	_update_camera_transform()


func _physics_process(_delta: float) -> void:
	if cursor_label == null or camera == null or mission == null or mission.terrain == null:
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var mouse_pos: Vector2 = viewport.get_mouse_position()
	var ray_origin: Vector3 = camera.project_ray_origin(mouse_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(mouse_pos)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * 1600.0, 1)
	var hit: Dictionary = space.intersect_ray(query)
	if not hit.is_empty():
		var p: Vector3 = hit["position"] as Vector3
		var easting: float = mission.terrain.origin_easting + p.x
		var northing: float = mission.terrain.origin_northing - p.z
		cursor_label.text = "HK80 E: %.1f  N: %.1f  |  Godot (%.1f, %.1f)  |  Elev: %.1f m HKPD" % [
			easting, northing, p.x, p.z, p.y
		]


func _update_camera_transform() -> void:
	if camera == null:
		return
	rotation_degrees = Vector3(0.0, _yaw_deg, 0.0)
	var zoom_t: float = clampf((_zoom_distance - min_zoom) / (max_zoom - min_zoom), 0.0, 1.0)
	var pitch_deg: float = lerpf(36.0, 62.0, zoom_t)
	var pitch_rad: float = deg_to_rad(pitch_deg)
	camera.position = Vector3(0.0, sin(pitch_rad) * _zoom_distance, cos(pitch_rad) * _zoom_distance)
	camera.rotation_degrees = Vector3(-pitch_deg, 0.0, 0.0)


func _refresh_status_hud() -> void:
	if status_label == null or mission == null:
		return
	status_label.text = "Tunnels [T/Tab]: %s  |  Firing Arcs [F]: %s  |  Lighting [L]: %s" % [
		"ON" if mission.show_tunnels else "OFF",
		"ON" if mission.show_firing_arcs else "OFF",
		"NIGHT (9 Dec 1941)" if mission.night_mode else "DAYLIGHT (GIS Inspect)",
	]
