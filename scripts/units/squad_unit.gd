class_name SquadUnit
extends CharacterBody3D
## Playable Allied (2nd Royal Scots / Vickers MG) or AI (IJA 228th Scouts) tactical squad.
## Driven by external data/units/units_shing_mun.json stats with suppression, pinning,
## barbed-wire 75% slowdown, pillbox garrison arcs (18m dead ground), and underground tunnel transit.

signal squad_selected(squad: SquadUnit)
signal squad_damaged(squad: SquadUnit, alive_models: int, max_models: int)
signal squad_eliminated(squad: SquadUnit)
signal squad_evacuated(squad: SquadUnit)
signal tunnel_transit_started(squad: SquadUnit, tunnel_id: String, to_fort_id: String)
signal tunnel_transit_completed(squad: SquadUnit, fort_id: String)
signal shot_fired(attacker: SquadUnit, target: SquadUnit, is_mortar: bool)

enum Posture { STANDING, SPRINTING, STEALTH_CRAWL, GARRISONED, IN_TUNNEL, EVACUATED }

const UK_SOLDIER_GLB: PackedScene = preload("res://assets/models/soldier_royal_scots.glb")
const IJA_SOLDIER_GLB: PackedScene = preload("res://assets/models/soldier_ija_228.glb")

@export var callsign: String = "A-1 Royal Scots"
@export var unit_id: String = "uk_royal_scots_rifle_sec"
@export var faction: String = "allied" # "allied" or "ija"

# Stats populated from units_shing_mun.json
var display_name_en: String = ""
var display_name_zh: String = ""
var max_squad_size: int = 8
var alive_models: int = 8
var hp_per_model: float = 100.0
var total_hp: float = 800.0
var max_total_hp: float = 800.0
var move_speed_mps: float = 3.2
var sprint_multiplier: float = 1.45
var stealth_crawl_speed_mps: float = 1.4
var vision_radius_night_m: float = 28.0
var hearing_radius_m: float = 45.0
var suppression_threshold: float = 100.0
var pin_threshold: float = 200.0
var stamina_max: float = 100.0
var can_mount_pillbox: bool = false
var min_depression_range_m: float = 18.0
var weapons: Array = []
var abilities: PackedStringArray = PackedStringArray()

# Live runtime tactical state
var posture: Posture = Posture.STANDING
var suppression: float = 0.0
var stamina: float = 100.0
var is_selected: bool = false
var is_spotted_by_allies: bool = true
var garrisoned_fort: FortificationNode = null
var pending_garrison_fort: FortificationNode = null
var active_tunnel_id: String = ""
var tunnel_dest_fort: FortificationNode = null
var tunnel_timer: float = 0.0
var tunnel_duration: float = 10.0
var mills_bomb_cooldown: float = 0.0
var in_barbed_wire: bool = false

# External references injected by ShingMunLoader
var terrain: HeightmapTerrain = null
var mission_controller: Node = null
var _weapon_catalog: Dictionary = {}

var _has_move_target: bool = false
var _move_target: Vector3 = Vector3.ZERO
var _fire_timers: Array[float] = []
var _model_nodes: Array[Node3D] = []
var _tracer_timer: float = 0.0
var _tracer_mesh: MeshInstance3D = null

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var formation_root: Node3D = $FormationRoot
@onready var selection_ring: MeshInstance3D = $SelectionRing
@onready var status_label: Label3D = $Label3D


func _ready() -> void:
	add_to_group("squads")
	add_to_group("allied_squads" if faction == "allied" else "ija_squads")
	collision_layer = 4 # layer_3: units
	collision_mask = 1 # layer_1: terrain
	_setup_tracer_mesh()
	_refresh_selection_visual()
	_refresh_status_label()


func configure_from_json(unit_def: Dictionary, weapon_catalog: Dictionary, p_callsign: String) -> void:
	callsign = p_callsign
	unit_id = String(unit_def.get("id", unit_id))
	faction = String(unit_def.get("faction", "allied"))
	var name_d: Dictionary = unit_def.get("name", {}) as Dictionary
	display_name_en = String(name_d.get("en", callsign))
	display_name_zh = String(name_d.get("zh-HK", callsign))

	max_squad_size = int(unit_def.get("squad_size", 8))
	alive_models = max_squad_size
	var stats: Dictionary = unit_def.get("stats", {}) as Dictionary
	hp_per_model = float(stats.get("hp_per_model", 100.0))
	max_total_hp = float(max_squad_size) * hp_per_model
	total_hp = max_total_hp
	move_speed_mps = float(stats.get("move_speed_mps", 3.2))
	sprint_multiplier = float(stats.get("sprint_multiplier", 1.35))
	stealth_crawl_speed_mps = float(stats.get("stealth_crawl_speed_mps", 1.4))
	vision_radius_night_m = float(stats.get("vision_radius_night_m", 28.0))
	hearing_radius_m = float(stats.get("hearing_radius_m", 40.0))
	suppression_threshold = float(stats.get("suppression_threshold", 100.0))
	pin_threshold = float(stats.get("pin_threshold", 200.0))
	stamina_max = float(stats.get("stamina_max", 100.0))
	stamina = stamina_max

	var g_rules: Dictionary = unit_def.get("garrison_rules", {}) as Dictionary
	can_mount_pillbox = bool(g_rules.get("can_mount_pillbox", false))
	min_depression_range_m = float(g_rules.get("min_depression_range_m", 18.0))

	weapons = (unit_def.get("weapons", []) as Array).duplicate(true)
	_weapon_catalog = weapon_catalog
	_fire_timers.clear()
	for _w in weapons:
		_fire_timers.append(randf_range(0.1, 0.5))

	var raw_ab: Array = unit_def.get("abilities", []) as Array
	var ab_arr := PackedStringArray()
	for a: Variant in raw_ab:
		ab_arr.append(String(a))
	abilities = ab_arr

	if is_inside_tree():
		_rebuild_formation_models()
		_refresh_status_label()


func build_visuals_now() -> void:
	_rebuild_formation_models()
	_refresh_selection_visual()
	_refresh_status_label()


func is_alive() -> bool:
	return alive_models > 0 and posture != Posture.EVACUATED


func is_on_surface() -> bool:
	return is_alive() and posture != Posture.IN_TUNNEL and posture != Posture.GARRISONED


func is_suppressed() -> bool:
	return suppression >= suppression_threshold and suppression < pin_threshold


func is_pinned() -> bool:
	return suppression >= pin_threshold


func has_ability(ability_id: String) -> bool:
	return abilities.has(ability_id)


func set_selected(selected: bool) -> void:
	is_selected = selected
	_refresh_selection_visual()
	if selected:
		squad_selected.emit(self)


func set_stealth_crawl(enabled: bool) -> void:
	if posture == Posture.GARRISONED or posture == Posture.IN_TUNNEL or posture == Posture.EVACUATED:
		return
	posture = Posture.STEALTH_CRAWL if enabled else Posture.STANDING
	_update_model_posture_scale()


func command_move_to(target_pos: Vector3, sprint: bool = false) -> void:
	if not is_alive() or posture == Posture.IN_TUNNEL:
		return
	if posture == Posture.GARRISONED:
		eject_from_garrison()
	pending_garrison_fort = null
	_move_target = target_pos
	_has_move_target = true
	if posture != Posture.STEALTH_CRAWL:
		posture = Posture.SPRINTING if sprint else Posture.STANDING
	if nav_agent != null:
		nav_agent.target_position = target_pos


func command_garrison(fort: FortificationNode) -> bool:
	if not is_alive() or fort == null or fort.is_neutralized or posture == Posture.IN_TUNNEL:
		return false
	if fort.is_garrisoned() and fort.garrisoned_squad != self:
		return false
	if global_position.distance_to(fort.global_position) <= 10.0:
		return enter_garrison(fort)
	command_move_to(fort.global_position, false)
	pending_garrison_fort = fort
	return true


func enter_garrison(fort: FortificationNode) -> bool:
	if fort == null or not fort.set_garrison(self):
		return false
	if garrisoned_fort != null and garrisoned_fort != fort:
		garrisoned_fort.clear_garrison(self)
	garrisoned_fort = fort
	pending_garrison_fort = null
	_has_move_target = false
	posture = Posture.GARRISONED
	global_position = fort.global_position
	if formation_root != null:
		formation_root.visible = false
	_refresh_status_label()
	return true


func eject_from_garrison() -> void:
	if garrisoned_fort != null:
		var exit_pos: Vector3 = garrisoned_fort.get_rear_assault_position()
		garrisoned_fort.clear_garrison(self)
		garrisoned_fort = null
		if terrain != null:
			exit_pos.y = terrain.get_elevation_at(exit_pos.x, exit_pos.z)
		global_position = exit_pos
	posture = Posture.STANDING
	if formation_root != null:
		formation_root.visible = true
	_update_model_posture_scale()
	_refresh_status_label()


func start_tunnel_transit(tunnel_id: String, dest_fort: FortificationNode, duration_sec: float) -> bool:
	if not is_alive() or posture != Posture.GARRISONED or garrisoned_fort == null:
		return false
	if dest_fort == null or dest_fort.is_neutralized:
		return false
	if dest_fort.is_garrisoned():
		return false
	garrisoned_fort.clear_garrison(self)
	garrisoned_fort = null
	active_tunnel_id = tunnel_id
	tunnel_dest_fort = dest_fort
	tunnel_duration = maxf(4.0, duration_sec)
	tunnel_timer = tunnel_duration
	posture = Posture.IN_TUNNEL
	_has_move_target = false
	if formation_root != null:
		formation_root.visible = false
	_refresh_status_label()
	tunnel_transit_started.emit(self, tunnel_id, dest_fort.fortification_id)
	return true


func apply_damage(damage: float, suppression_amt: float, bypass_garrison_cover: bool = false) -> void:
	if not is_alive():
		return
	var dmg_mult: float = 1.0
	var sup_mult: float = 1.0
	if posture == Posture.GARRISONED and not bypass_garrison_cover:
		dmg_mult = 0.15 # Heavy concrete frontal cover
		sup_mult = 0.25
	elif posture == Posture.STEALTH_CRAWL:
		dmg_mult = 0.65
		sup_mult = 0.75

	total_hp = maxf(0.0, total_hp - damage * dmg_mult)
	suppression = clampf(suppression + suppression_amt * sup_mult, 0.0, pin_threshold * 1.35)
	var new_alive: int = int(ceilf(total_hp / maxf(1.0, hp_per_model)))
	if new_alive != alive_models:
		alive_models = clampi(new_alive, 0, max_squad_size)
		_sync_alive_model_nodes()
		squad_damaged.emit(self, alive_models, max_squad_size)
	if alive_models <= 0:
		_on_eliminated()
	else:
		_refresh_status_label()


func apply_vent_grenade_blast(damage: float, suppression_amt: float) -> void:
	## Type 97 grenade dropped down a ventilation shaft hits Royal Scots transiting that tunnel!
	apply_damage(damage, suppression_amt, true)


func throw_mills_bomb(target_pos: Vector3, enemies: Array) -> bool:
	if not is_alive() or not has_ability("throw_mills_bomb") or mills_bomb_cooldown > 0.0:
		return false
	if global_position.distance_to(target_pos) > 28.0:
		return false
	mills_bomb_cooldown = 18.0
	for e_item: Variant in enemies:
		var enemy: SquadUnit = e_item as SquadUnit
		if enemy == null or not enemy.is_alive() or enemy.faction == faction:
			continue
		if enemy.global_position.distance_to(target_pos) <= 10.0:
			enemy.apply_damage(115.0, 120.0, true)
	return true


func check_evacuation_zone() -> bool:
	## Southern Escape Trail toward Kam Shan (z >= 265m)
	if faction != "allied" or not is_alive() or posture == Posture.IN_TUNNEL:
		return false
	if global_position.z >= 265.0:
		if garrisoned_fort != null:
			garrisoned_fort.clear_garrison(self)
			garrisoned_fort = null
		posture = Posture.EVACUATED
		_has_move_target = false
		visible = false
		squad_evacuated.emit(self)
		return true
	return false


func _physics_process(delta: float) -> void:
	if not is_alive():
		return

	if mills_bomb_cooldown > 0.0:
		mills_bomb_cooldown = maxf(0.0, mills_bomb_cooldown - delta)

	# Fade tracer line
	if _tracer_timer > 0.0:
		_tracer_timer -= delta
		if _tracer_timer <= 0.0 and _tracer_mesh != null:
			_tracer_mesh.visible = false

	# Passive suppression decay & stamina recovery
	var decay_rate: float = 16.0 if posture == Posture.GARRISONED else 10.0
	suppression = maxf(0.0, suppression - decay_rate * delta)
	if posture != Posture.SPRINTING:
		stamina = minf(stamina_max, stamina + 8.0 * delta)

	# 1. Underground Tunnel Transit tick
	if posture == Posture.IN_TUNNEL:
		tunnel_timer -= delta
		if tunnel_timer <= 0.0:
			var dest: FortificationNode = tunnel_dest_fort
			active_tunnel_id = ""
			tunnel_dest_fort = null
			if dest != null and not dest.is_neutralized and not dest.is_garrisoned():
				enter_garrison(dest)
				tunnel_transit_completed.emit(self, dest.fortification_id)
			else:
				eject_from_garrison()
		_refresh_status_label()
		return

	# 2. Movement & Terrain Snapping (skipped while garrisoned or pinned)
	if posture != Posture.GARRISONED and _has_move_target and not is_pinned():
		_step_movement(delta)
		if pending_garrison_fort != null and global_position.distance_to(pending_garrison_fort.global_position) <= 9.0:
			enter_garrison(pending_garrison_fort)
		check_evacuation_zone()

	# 3. Auto-engage visible enemies in range (skip if stealth crawling and unspotted)
	if not (posture == Posture.STEALTH_CRAWL and not is_spotted_by_allies):
		_step_combat(delta)

	_refresh_status_label()


func _step_movement(delta: float) -> void:
	in_barbed_wire = _check_in_barbed_wire()
	var speed: float = move_speed_mps
	if posture == Posture.STEALTH_CRAWL:
		speed = stealth_crawl_speed_mps
	elif posture == Posture.SPRINTING and stamina > 5.0:
		speed *= sprint_multiplier
		stamina = maxf(0.0, stamina - 14.0 * delta)
	if is_suppressed():
		speed *= 0.5
	if in_barbed_wire:
		speed *= 0.25 # 75% slowdown in intact perimeter barbed wire!

	var next_wp: Vector3 = _move_target
	if nav_agent != null and not nav_agent.is_navigation_finished():
		var nav_next: Vector3 = nav_agent.get_next_path_position()
		if nav_next.distance_squared_to(global_position) > 0.25:
			next_wp = nav_next

	var to_wp := Vector2(next_wp.x - global_position.x, next_wp.z - global_position.z)
	var dist_to_final: float = Vector2(_move_target.x - global_position.x, _move_target.z - global_position.z).length()
	if dist_to_final <= maxf(1.5, speed * delta):
		_has_move_target = false
		velocity = Vector3.ZERO
		return

	if to_wp.length_squared() > 0.01:
		var dir_2d: Vector2 = to_wp.normalized()
		var step_x: float = clampf(global_position.x + dir_2d.x * speed * delta, -295.0, 295.0)
		var step_z: float = clampf(global_position.z + dir_2d.y * speed * delta, -295.0, 295.0)
		var step_y: float = terrain.get_elevation_at(step_x, step_z) if terrain != null else global_position.y
		global_position = Vector3(step_x, step_y, step_z)
		velocity = Vector3(dir_2d.x * speed, 0.0, dir_2d.y * speed)
		# Face movement direction (-Z forward in Godot)
		rotation.y = atan2(-dir_2d.x, -dir_2d.y)


func _check_in_barbed_wire() -> bool:
	for w_node: Node in get_tree().get_nodes_in_group("barbed_wire"):
		var wire: BarbedWireSegment = w_node as BarbedWireSegment
		if wire != null and not wire.is_breached and wire.contains_xz(global_position, 1.5):
			return true
	return false


func _step_combat(delta: float) -> void:
	var target: SquadUnit = _find_best_enemy_target()
	if target == null:
		return

	var acc_mult: float = 0.35 if is_pinned() else (0.65 if is_suppressed() else 1.0)
	var alive_ratio: float = float(alive_models) / float(maxi(1, max_squad_size))

	for i in weapons.size():
		if i >= _fire_timers.size():
			break
		_fire_timers[i] -= delta
		if _fire_timers[i] > 0.0:
			continue
		var w_entry: Dictionary = weapons[i] as Dictionary
		var w_id: String = String(w_entry.get("weapon_id", ""))
		var w_count: int = int(w_entry.get("count", 1))
		var w_def: Dictionary = _weapon_catalog.get(w_id, {}) as Dictionary
		if w_def.is_empty():
			continue

		var w_range: float = float(w_def.get("range_m", 80.0))
		var dist: float = global_position.distance_to(target.global_position)
		if dist > w_range:
			continue
		# Pillbox firing arc & 18m dead-ground minimum depression check
		if posture == Posture.GARRISONED and garrisoned_fort != null:
			if not garrisoned_fort.is_target_in_firing_arc(target.global_position):
				continue

		_fire_timers[i] = float(w_def.get("fire_interval_sec", 1.0)) * randf_range(0.85, 1.15)
		var eff_count: float = maxf(1.0, float(w_count) * alive_ratio)
		var hit_prob: float = float(w_def.get("accuracy", 0.5)) * acc_mult
		var dmg: float = float(w_def.get("damage_per_shot", 15.0)) * eff_count * hit_prob * 0.45
		var sup: float = float(w_def.get("suppression_per_shot", 10.0)) * eff_count * 0.55
		var is_mortar: bool = w_id == "type89_knee_mortar"
		target.apply_damage(dmg, sup, is_mortar)
		_show_tracer(target.global_position)
		shot_fired.emit(self, target, is_mortar)


func _find_best_enemy_target() -> SquadUnit:
	var enemy_group: String = "ija_squads" if faction == "allied" else "allied_squads"
	var best: SquadUnit = null
	var best_dist: float = 1e9
	var max_engage_range: float = 115.0 if posture == Posture.GARRISONED else maxf(vision_radius_night_m * 1.45, 45.0)
	for n: Node in get_tree().get_nodes_in_group(enemy_group):
		var sq: SquadUnit = n as SquadUnit
		if sq == null or not sq.is_alive() or sq.posture == Posture.IN_TUNNEL:
			continue
		if faction == "allied" and not sq.is_spotted_by_allies:
			continue
		var d: float = global_position.distance_to(sq.global_position)
		if d > max_engage_range:
			continue
		if posture == Posture.GARRISONED and garrisoned_fort != null:
			if not garrisoned_fort.is_target_in_firing_arc(sq.global_position):
				continue
		if d < best_dist:
			best_dist = d
			best = sq
	return best


func _on_eliminated() -> void:
	if garrisoned_fort != null:
		garrisoned_fort.clear_garrison(self)
		garrisoned_fort = null
	_has_move_target = false
	visible = false
	squad_eliminated.emit(self)


func _rebuild_formation_models() -> void:
	if formation_root == null:
		return
	for c: Node in formation_root.get_children():
		c.queue_free()
	_model_nodes.clear()

	var scene: PackedScene = UK_SOLDIER_GLB if faction == "allied" else IJA_SOLDIER_GLB
	var cols: int = 4 if max_squad_size >= 6 else 3
	for i in max_squad_size:
		var inst: Node3D = scene.instantiate() as Node3D
		var row: int = i / cols
		var col: int = i % cols
		var ox: float = (float(col) - float(cols - 1) * 0.5) * 1.45
		var oz: float = (float(row) - 0.5) * 1.45
		inst.position = Vector3(ox, 0.0, oz)
		inst.scale = Vector3(1.15, 1.15, 1.15)
		formation_root.add_child(inst)
		_model_nodes.append(inst)
	_sync_alive_model_nodes()
	_update_model_posture_scale()


func _sync_alive_model_nodes() -> void:
	for i in _model_nodes.size():
		if is_instance_valid(_model_nodes[i]):
			_model_nodes[i].visible = i < alive_models


func _update_model_posture_scale() -> void:
	var y_scale: float = 0.58 if (posture == Posture.STEALTH_CRAWL or is_pinned()) else 1.15
	for m: Node3D in _model_nodes:
		if is_instance_valid(m):
			m.scale = Vector3(1.15, y_scale, 1.15)


func _setup_tracer_mesh() -> void:
	_tracer_mesh = MeshInstance3D.new()
	_tracer_mesh.name = "Tracer"
	_tracer_mesh.visible = false
	_tracer_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.35, 1.0) if faction == "allied" else Color(1.0, 0.35, 0.20, 1.0)
	_tracer_mesh.material_override = mat
	add_child(_tracer_mesh)


func _show_tracer(target_world_pos: Vector3) -> void:
	if _tracer_mesh == null:
		return
	var local_end: Vector3 = to_local(target_world_pos + Vector3(0.0, 1.2, 0.0))
	var start := Vector3(0.0, 1.5, 0.0)
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	im.surface_add_vertex(start)
	im.surface_add_vertex(local_end)
	im.surface_end()
	_tracer_mesh.mesh = im
	_tracer_mesh.visible = true
	_tracer_timer = 0.14


func _refresh_selection_visual() -> void:
	if selection_ring == null:
		return
	selection_ring.visible = is_selected and is_alive()


func _refresh_status_label() -> void:
	if status_label == null:
		return
	if not is_alive():
		status_label.visible = false
		return
	if faction == "ija" and not is_spotted_by_allies:
		status_label.visible = false
		return
	status_label.visible = true
	var state_tag: String = ""
	if posture == Posture.IN_TUNNEL:
		state_tag = " [TUNNEL %.0fs]" % tunnel_timer
	elif posture == Posture.GARRISONED and garrisoned_fort != null:
		state_tag = " [%s]" % garrisoned_fort.fortification_id
	elif is_pinned():
		state_tag = " [PINNED]"
	elif is_suppressed():
		state_tag = " [SUPPRESSED]"
	elif posture == Posture.STEALTH_CRAWL:
		state_tag = " [CRAWL]"
	status_label.text = "%s (%d/%d)%s" % [callsign, alive_models, max_squad_size, state_tag]
	status_label.modulate = Color(0.55, 0.90, 1.0) if faction == "allied" else Color(1.0, 0.42, 0.35)
