@tool
class_name BarbedWireSegment
extends Node3D
## Perimeter barbed-wire obstacle: slows infantry by 75% when intact,
## marks a high-cost navigation zone (layer 2 / travel_cost 6.0), and emits
## metallic clinking alerts when IJA engineers channel a 6-second breach.

signal wire_cutting_started(segment: BarbedWireSegment, cutter: Node3D)
signal wire_breached(segment: BarbedWireSegment)

@export var segment_id: String = "wire_01"
@export var length_m: float = 10.0
@export var breach_duration_sec: float = 6.0
@export var slow_multiplier: float = 0.25 ## 75% slowdown per MVP spec
@export var intact_nav_cost: float = 6.0

var is_breached: bool = false
var breach_progress: float = 0.0
var is_being_cut: bool = false
var _alert_emitted: bool = false

@onready var _visual: Node3D = get_node_or_null("Visual") as Node3D
@onready var _breach_marker: MeshInstance3D = get_node_or_null("BreachAlertRing") as MeshInstance3D
@onready var _area: Area3D = get_node_or_null("SlowArea") as Area3D
@onready var _nav_link: NavigationLink3D = get_node_or_null("NavLink") as NavigationLink3D


func _ready() -> void:
	add_to_group("barbed_wire")
	_sync_visuals()


func advance_cutting(delta: float, cutter: Node3D) -> bool:
	## Called by IJA engineers in BREACH_WIRE state. Returns true once breached.
	if is_breached:
		return true
	is_being_cut = true
	if not _alert_emitted:
		_alert_emitted = true
		wire_cutting_started.emit(self, cutter)
		if _breach_marker != null:
			_breach_marker.visible = true

	breach_progress += delta
	if breach_progress >= breach_duration_sec:
		breach()
		return true
	return false


func cancel_cutting() -> void:
	is_being_cut = false


func breach() -> void:
	if is_breached:
		return
	is_breached = true
	is_being_cut = false
	breach_progress = breach_duration_sec
	_sync_visuals()
	wire_breached.emit(self)


func get_nav_cost() -> float:
	return 1.0 if is_breached else intact_nav_cost


func contains_xz(world_pos: Vector3, margin: float = 2.0) -> bool:
	var local_p: Vector3 = to_local(world_pos)
	return absf(local_p.x) <= (length_m * 0.5 + margin) and absf(local_p.z) <= (1.8 + margin)


func _sync_visuals() -> void:
	if _visual != null:
		# Flatten/hide wire coil when cut to open a visible gap
		_visual.scale = Vector3(1.0, 0.18, 1.0) if is_breached else Vector3.ONE
		_visual.visible = not is_breached
	if _breach_marker != null:
		_breach_marker.visible = is_being_cut and not is_breached
	if _area != null:
		_area.monitoring = not is_breached
	if _nav_link != null:
		# High-cost layer 2 while intact -> low-cost layer 1 once breached
		_nav_link.navigation_layers = 1 if is_breached else 2
		_nav_link.travel_cost = 1.0 if is_breached else intact_nav_cost
