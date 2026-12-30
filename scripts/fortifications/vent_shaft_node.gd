@tool
class_name VentShaftNode
extends Node3D
## Surface ventilation shaft protruding from the Shing Mun underground tunnel network.

@export var vent_id: String = "vent_01"
@export var tunnel_id: String = "tunnel_oxford_street"

@onready var _label: Label3D = get_node_or_null("Label3D") as Label3D
@onready var _ring: MeshInstance3D = get_node_or_null("HazardRing") as MeshInstance3D


func _ready() -> void:
	apply_configuration()


func configure_from_dict(data: Dictionary) -> void:
	vent_id = String(data.get("id", vent_id))
	tunnel_id = String(data.get("tunnel_id", tunnel_id))
	if is_inside_tree():
		apply_configuration()


func apply_configuration() -> void:
	if _label == null:
		_label = get_node_or_null("Label3D") as Label3D
	if _label != null:
		_label.text = vent_id


func set_highlight_visible(is_visible: bool) -> void:
	if _ring == null:
		_ring = get_node_or_null("HazardRing") as MeshInstance3D
	if _ring != null:
		_ring.visible = is_visible
	if _label == null:
		_label = get_node_or_null("Label3D") as Label3D
	if _label != null:
		_label.visible = is_visible
