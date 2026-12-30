@tool
class_name ShingMunLoader
extends Node3D
## Mission 2 ("Breach in the Dark" - Shing Mun Redoubt) Controller & Battlefield Builder.
## Builds the 1:1 600m x 600m GIS terrain, places Blender GLB fortifications, vent shafts,
## and perimeter barbed-wire belt, runs the 4m x 4m InfluenceMap & IJA 228th AI HSM,
## and manages Royal Scots squads, London Streets tunnel transit, Fire Command telephone,
## and win/loss conditions.

signal battlefield_ready
signal tactical_event_logged(message: String)
signal phone_state_changed(state_name: String)
signal mission_ended(outcome: String, summary: String)
signal selection_changed(squad: SquadUnit)

const PILLBOX_SCENE: PackedScene = preload("res://scenes/fortifications/pillbox.tscn")
const OP_SCENE: PackedScene = preload("res://scenes/fortifications/observation_post.tscn")
const VENT_SCENE: PackedScene = preload("res://scenes/fortifications/vent_shaft.tscn")
const WIRE_SCENE: PackedScene = preload("res://scenes/fortifications/barbed_wire_segment.tscn")
const SQUAD_SCENE: PackedScene = preload("res://scenes/units/squad_unit.tscn")

const INFLUENCE_UPDATE_INTERVAL: float = 0.5
const MISSION_DURATION_REAL_SEC: float = 900.0 # 15 min real-time -> 21:00 to 04:00 (7 hours)
const BARRAGE_COOLDOWN_SEC: float = 45.0
const BARRAGES_REQUIRED_VICTORY: int = 3
const EVAC_REQUIRED_RETREAT: int = 15

@export_file("*.json") var fortifications_json_path: String = "res://data/maps/fortifications_shing_mun.json"
@export_file("*.json") var units_json_path: String = "res://data/units/units_shing_mun.json"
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
@onready var barbed_wire_root: Node3D = $BarbedWire
@onready var units_root: Node3D = $Units
@onready var vegetation: VegetationScatterer = get_node_or_null("VegetationScatterer") as VegetationScatterer
@onready var atmosphere: AtmosphereController = get_node_or_null("AtmosphereController") as AtmosphereController
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $MoonLight

var fortification_nodes: Dictionary = {}
var vent_nodes: Dictionary = {}
var wire_segments: Array[BarbedWireSegment] = []
var tunnel_records: Array = []
var raycast_snap_results: Dictionary = {}

# Gameplay state (active at runtime, skipped in editor)
var influence_map: InfluenceMap = null
var allied_squads: Array[SquadUnit] = []
var ija_squads: Array[SquadUnit] = []
var ija_ai_controllers: Array[IjaInfiltrationAI] = []
var selected_squad: SquadUnit = null

var phone_line_state: String = "CONNECTED" # CONNECTED | DEGRADED | CUT
var barrages_called: int = 0
var barrage_cooldown: float = 0.0
var evacuated_soldiers: int = 0
var mission_elapsed_sec: float = 0.0
var mission_outcome: String = ""
var tactical_paused: bool = false
var slow_mo_active: bool = false

var _units_manifest: Dictionary = {}
var _unit_defs_by_id: Dictionary = {}
var _weapon_catalog: Dictionary = {}
var _pending_waves: Array = []
var _pending_physics_snap: bool = false
var _influence_timer: float = 0.0
var _spot_timer: float = 0.0


func _ready() -> void:
	rebuild_battlefield()
	_apply_lighting_mode()
	if not Engine.is_editor_hint():
		_init_gameplay_systems()
		_pending_physics_snap = true


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _pending_physics_snap:
		_pending_physics_snap = false
		snap_all_via_raycast()
		if auto_bake_navmesh_at_runtime:
			bake_navmesh()
		battlefield_ready.emit()

	if not mission_outcome.is_empty():
		return

	mission_elapsed_sec += delta
	if barrage_cooldown > 0.0:
		barrage_cooldown = maxf(0.0, barrage_cooldown - delta)

	# 1. Spawn scheduled IJA 228th Regiment infiltration waves
	_process_ija_wave_spawns()

	# 2. Update 4m x 4m InfluenceMap every 0.5s
	_influence_timer -= delta
	if _influence_timer <= 0.0 and influence_map != null:
		_influence_timer = INFLUENCE_UPDATE_INTERVAL
		influence_map.update_dynamic(
			fortification_nodes.values(),
			allied_squads,
			vent_nodes.values()
		)

	# 3. Night spotting / fog-of-war refresh (4 Hz)
	_spot_timer -= delta
	if _spot_timer <= 0.0:
		_spot_timer = 0.25
		_update_night_spotting()

	# 4. Tick IJA 228th Regiment Hierarchical State Machines
	var fort_arr: Array = fortification_nodes.values()
	var vent_arr: Array = vent_nodes.values()
	for ai: IjaInfiltrationAI in ija_ai_controllers:
		if is_instance_valid(ai):
			ai.tick(delta, fort_arr, wire_segments, vent_arr, allied_squads)

	# 5. Evaluate Win / Loss conditions
	_evaluate_mission_conditions()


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
	if barbed_wire_root == null:
		barbed_wire_root = get_node_or_null("BarbedWire") as Node3D
	if units_root == null:
		units_root = get_node_or_null("Units") as Node3D

	if terrain == null or fortifications_root == null or vent_shafts_root == null:
		push_error("ShingMunLoader: required scene child nodes missing.")
		return

	if not terrain.build_terrain():
		return

	var manifest: Dictionary = _load_json(fortifications_json_path)
	if manifest.is_empty():
		return

	_clear_children(fortifications_root)
	_clear_children(vent_shafts_root)
	_clear_children(tunnel_overlay_root)
	_clear_children(barbed_wire_root)
	fortification_nodes.clear()
	vent_nodes.clear()
	wire_segments.clear()
	raycast_snap_results.clear()

	# 1. Instantiate Pillboxes & OP-01 (Blender GLB scenes)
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
		node.fortification_neutralized.connect(_on_fortification_neutralized)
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

	# 3. Build Northern Perimeter Barbed-Wire Belt (high-cost nav zones, 75% slowdown)
	_build_barbed_wire_perimeter()

	# 4. Build London Streets Underground Tunnel Overlay
	tunnel_records = manifest.get("tunnels", []) as Array
	_build_tunnel_overlay()

	# 5. Scatter GPU-instanced Hong Kong pines, hillside scrub & granite boulders
	if vegetation == null:
		vegetation = get_node_or_null("VegetationScatterer") as VegetationScatterer
	if vegetation != null:
		var fort_positions: Array = []
		for fid: Variant in fortification_nodes.keys():
			fort_positions.append((fortification_nodes[fid] as Node3D).position)
		vegetation.scatter_all(terrain, fort_positions)

	# 6. Configure NavigationMesh (slopes > 40 deg unwalkable)
	_configure_navigation_mesh()

	_apply_tunnel_visibility()
	_apply_firing_arc_visibility()


func snap_all_via_raycast() -> int:
	## Raycasts straight down from (x, 500, z) against layer 1 (terrain) to snap
	## every fortification, vent shaft, and barbed-wire segment onto the Jolt collider.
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

	for wire: BarbedWireSegment in wire_segments:
		var hit_y: Variant = _raycast_terrain_y(space, wire.global_position.x, wire.global_position.z)
		if hit_y != null:
			wire.global_position = Vector3(wire.global_position.x, float(hit_y), wire.global_position.z)

	# Keep surface/garrisoned squads aligned to snapped elevations
	for sq: SquadUnit in allied_squads:
		if sq.posture == SquadUnit.Posture.GARRISONED and sq.garrisoned_fort != null:
			sq.global_position = sq.garrisoned_fort.global_position
		elif sq.is_on_surface():
			var sy: Variant = _raycast_terrain_y(space, sq.global_position.x, sq.global_position.z)
			if sy != null:
				sq.global_position.y = float(sy)

	return hits


func bake_navmesh() -> void:
	if nav_region == null or nav_region.navigation_mesh == null:
		_configure_navigation_mesh()
	if nav_region != null:
		nav_region.bake_navigation_mesh(false)


func select_squad(squad: SquadUnit) -> void:
	if selected_squad != null and is_instance_valid(selected_squad):
		selected_squad.set_selected(false)
	selected_squad = squad
	if selected_squad != null and is_instance_valid(selected_squad):
		selected_squad.set_selected(true)
	selection_changed.emit(selected_squad)


func get_connected_tunnels_for(fort_id: String) -> Array:
	var out: Array = []
	for t_item: Variant in tunnel_records:
		var td: Dictionary = t_item as Dictionary
		var from_id: String = String(td.get("from", ""))
		var to_id: String = String(td.get("to", ""))
		var dest_id: String = ""
		if from_id == fort_id:
			dest_id = to_id
		elif to_id == fort_id:
			dest_id = from_id
		if dest_id.is_empty() or not fortification_nodes.has(dest_id):
			continue
		var dest_fort: FortificationNode = fortification_nodes[dest_id] as FortificationNode
		var name_d: Dictionary = td.get("name", {}) as Dictionary
		out.append({
			"tunnel_id": String(td.get("id", "")),
			"tunnel_name": String(name_d.get("en", "")),
			"dest_fort": dest_fort,
			"dest_id": dest_id,
			"transit_time_sec": float(td.get("transit_time_sec", 10.0)),
		})
	return out


func order_tunnel_transit(squad: SquadUnit, dest_fort_id: String) -> bool:
	if squad == null or squad.posture != SquadUnit.Posture.GARRISONED or squad.garrisoned_fort == null:
		return false
	var links: Array = get_connected_tunnels_for(squad.garrisoned_fort.fortification_id)
	for l_item: Variant in links:
		var link: Dictionary = l_item as Dictionary
		if String(link["dest_id"]) == dest_fort_id:
			var dest_fort: FortificationNode = link["dest_fort"] as FortificationNode
			var ok: bool = squad.start_tunnel_transit(
				String(link["tunnel_id"]),
				dest_fort,
				float(link["transit_time_sec"])
			)
			if ok:
				_log_event("%s entered %s tunnel -> %s (%.0fs)" % [
					squad.callsign, String(link["tunnel_name"]), dest_fort_id, float(link["transit_time_sec"])
				])
			return ok
	return false


func call_defensive_barrage(target_pos: Vector3) -> bool:
	var op: FortificationNode = fortification_nodes.get("OP-01") as FortificationNode
	if op == null or op.is_neutralized or not op.is_garrisoned():
		_log_event("ARTILLERY DENIED: OP-01 must be held and garrisoned!")
		return false
	if phone_line_state == "CUT":
		_log_event("ARTILLERY DENIED: Fire Command telephone line is CUT! Repair with Royal Scots [R].")
		return false
	if barrage_cooldown > 0.0:
		_log_event("ARTILLERY RELOADING: Battery ready in %.0fs." % barrage_cooldown)
		return false

	barrages_called += 1
	barrage_cooldown = BARRAGE_COOLDOWN_SEC if phone_line_state == "CONNECTED" else BARRAGE_COOLDOWN_SEC * 1.8
	var hits: int = 0
	for enemy: SquadUnit in ija_squads:
		if not is_instance_valid(enemy) or not enemy.is_alive():
			continue
		if enemy.global_position.distance_to(target_pos) <= 32.0:
			enemy.apply_damage(180.0, 220.0, true)
			hits += 1
	_log_event("FIRE COMMAND BARRAGE #%d landed near (%.0f, %.0f) — %d IJA squads hit!" % [
		barrages_called, target_pos.x, target_pos.z, hits
	])
	return true


func repair_telephone_line(squad: SquadUnit) -> bool:
	if squad == null or not squad.is_alive() or not squad.has_ability("repair_phone_line"):
		return false
	if phone_line_state == "CONNECTED":
		return false
	set_phone_line_state("CONNECTED")
	_log_event("%s repaired the Fire Command telephone cable! Artillery restored." % squad.callsign)
	return true


func set_phone_line_state(new_state: String) -> void:
	if phone_line_state == new_state:
		return
	phone_line_state = new_state
	phone_state_changed.emit(phone_line_state)


func set_tactical_pause(paused: bool) -> void:
	tactical_paused = paused
	if tactical_paused:
		Engine.time_scale = 0.0
	else:
		Engine.time_scale = 0.25 if slow_mo_active else 1.0


func set_slow_mo(enabled: bool) -> void:
	slow_mo_active = enabled
	if not tactical_paused:
		Engine.time_scale = 0.25 if slow_mo_active else 1.0


func get_historical_clock_string() -> String:
	# Maps 0..900s real-time to 21:00..04:00 (420 historical minutes)
	var ratio: float = clampf(mission_elapsed_sec / MISSION_DURATION_REAL_SEC, 0.0, 1.0)
	var total_mins: int = 21 * 60 + int(roundf(ratio * 420.0))
	var hh: int = (total_mins / 60) % 24
	var mm: int = total_mins % 60
	return "%02d:%02d" % [hh, mm]


func count_held_pillboxes() -> int:
	var held: int = 0
	for fid: Variant in fortification_nodes.keys():
		var f: FortificationNode = fortification_nodes[fid] as FortificationNode
		if f != null and f.fortification_type == "pillbox" and not f.is_neutralized:
			held += 1
	return held


func is_op_held() -> bool:
	var op: FortificationNode = fortification_nodes.get("OP-01") as FortificationNode
	return op != null and not op.is_neutralized


func toggle_tunnels() -> bool:
	show_tunnels = not show_tunnels
	return show_tunnels


func toggle_firing_arcs() -> bool:
	show_firing_arcs = not show_firing_arcs
	return show_firing_arcs


func toggle_lighting() -> bool:
	if atmosphere == null:
		atmosphere = get_node_or_null("AtmosphereController") as AtmosphereController
	if atmosphere != null:
		var preset: AtmosphereController.LightingPreset = atmosphere.cycle_preset()
		night_mode = preset == AtmosphereController.LightingPreset.NIGHT_1941
		return night_mode
	night_mode = not night_mode
	return night_mode


func get_lighting_label_short() -> String:
	if atmosphere == null:
		atmosphere = get_node_or_null("AtmosphereController") as AtmosphereController
	if atmosphere != null:
		match atmosphere.lighting_preset:
			AtmosphereController.LightingPreset.NIGHT_1941:
				return "NIGHT"
			AtmosphereController.LightingPreset.GOLDEN_HOUR:
				return "SUNSET"
			AtmosphereController.LightingPreset.OVERCAST_DAWN:
				return "DAWN"
	return "NIGHT" if night_mode else "DAY"


func spawn_ija_squad(unit_id: String, callsign: String, spawn_xz: Vector2) -> SquadUnit:
	var udef: Dictionary = _unit_defs_by_id.get(unit_id, {}) as Dictionary
	if udef.is_empty():
		return null
	var sq := SQUAD_SCENE.instantiate() as SquadUnit
	sq.name = callsign.replace(" ", "_")
	sq.terrain = terrain
	sq.mission_controller = self
	sq.configure_from_json(udef, _weapon_catalog, callsign)
	sq.is_spotted_by_allies = false
	var sy: float = terrain.get_elevation_at(spawn_xz.x, spawn_xz.y) if terrain != null else 200.0
	sq.position = Vector3(spawn_xz.x, sy, spawn_xz.y)
	units_root.add_child(sq)
	sq.build_visuals_now()
	sq.shot_fired.connect(_on_squad_shot_fired)
	sq.squad_eliminated.connect(_on_squad_eliminated)
	ija_squads.append(sq)

	var ai := IjaInfiltrationAI.new()
	ai.name = "AI_%s" % sq.name
	sq.add_child(ai)
	ai.setup(sq, influence_map)
	ai.vent_grenade_dropped.connect(_on_ija_vent_grenade)
	ai.satchel_detonated.connect(_on_ija_satchel_detonated)
	ija_ai_controllers.append(ai)
	return sq


func _init_gameplay_systems() -> void:
	_clear_children(units_root)
	allied_squads.clear()
	ija_squads.clear()
	ija_ai_controllers.clear()
	_pending_waves.clear()

	influence_map = InfluenceMap.new()
	influence_map.bake_static_terrain(terrain)

	_units_manifest = _load_json(units_json_path)
	if _units_manifest.is_empty():
		return

	_weapon_catalog = _units_manifest.get("weapons", {}) as Dictionary
	_unit_defs_by_id.clear()
	for u_item: Variant in (_units_manifest.get("units", []) as Array):
		var ud: Dictionary = u_item as Dictionary
		_unit_defs_by_id[String(ud.get("id", ""))] = ud

	# Spawn initial 2nd Royal Scots & Vickers MG garrisons
	var deploys: Dictionary = _units_manifest.get("initial_deployments", {}) as Dictionary
	for a_item: Variant in (deploys.get("allied", []) as Array):
		var ad: Dictionary = a_item as Dictionary
		var uid: String = String(ad.get("unit_id", ""))
		var cs: String = String(ad.get("callsign", "Royal Scots"))
		var udef: Dictionary = _unit_defs_by_id.get(uid, {}) as Dictionary
		if udef.is_empty():
			continue

		var sq := SQUAD_SCENE.instantiate() as SquadUnit
		sq.name = cs.replace(" ", "_")
		sq.terrain = terrain
		sq.mission_controller = self
		sq.configure_from_json(udef, _weapon_catalog, cs)

		var pos := Vector3.ZERO
		var garrison_id: String = String(ad.get("garrison_id", ""))
		if not garrison_id.is_empty() and fortification_nodes.has(garrison_id):
			var fort: FortificationNode = fortification_nodes[garrison_id] as FortificationNode
			pos = fort.position
			sq.position = pos
			units_root.add_child(sq)
			sq.build_visuals_now()
			sq.enter_garrison(fort)
		else:
			var ref_id: String = String(ad.get("offset_from", "OP-01"))
			var off: Array = ad.get("offset", [0.0, 0.0]) as Array
			var ref_pos: Vector3 = (fortification_nodes[ref_id] as Node3D).position if fortification_nodes.has(ref_id) else Vector3.ZERO
			var px: float = ref_pos.x + float(off[0])
			var pz: float = ref_pos.z + float(off[1])
			sq.position = Vector3(px, terrain.get_elevation_at(px, pz), pz)
			units_root.add_child(sq)
			sq.build_visuals_now()

		sq.shot_fired.connect(_on_squad_shot_fired)
		sq.squad_eliminated.connect(_on_squad_eliminated)
		sq.squad_evacuated.connect(_on_allied_evacuated)
		allied_squads.append(sq)

	if not allied_squads.is_empty():
		select_squad(allied_squads[0])

	# Queue IJA 228th Regiment infiltration waves
	_pending_waves = (deploys.get("ija_waves", []) as Array).duplicate(true)

	# Prime the InfluenceMap immediately
	influence_map.update_dynamic(fortification_nodes.values(), allied_squads, vent_nodes.values())
	_log_event("21:00 — 2nd Royal Scots garrison ready. Watch the northern barbed-wire belt.")


func _process_ija_wave_spawns() -> void:
	if _pending_waves.is_empty():
		return
	var remaining: Array = []
	for w_item: Variant in _pending_waves:
		var wd: Dictionary = w_item as Dictionary
		if mission_elapsed_sec >= float(wd.get("delay_sec", 0.0)):
			var xz: Array = wd.get("spawn_xz", [0.0, -160.0]) as Array
			spawn_ija_squad(
				String(wd.get("unit_id", "ija_228_assault_scouts")),
				String(wd.get("callsign", "228th Scouts")),
				Vector2(float(xz[0]), float(xz[1]))
			)
		else:
			remaining.append(wd)
	_pending_waves = remaining


func _update_night_spotting() -> void:
	for enemy: SquadUnit in ija_squads:
		if not is_instance_valid(enemy) or not enemy.is_alive():
			continue
		var spotted: bool = false
		# Firing weapons or cutting barbed wire exposes enemy scouts in the dark
		if enemy.posture != SquadUnit.Posture.STEALTH_CRAWL and enemy.suppression > 5.0:
			spotted = true
		if not spotted:
			for ally: SquadUnit in allied_squads:
				if not is_instance_valid(ally) or not ally.is_alive() or ally.posture == SquadUnit.Posture.IN_TUNNEL:
					continue
				var dist: float = ally.global_position.distance_to(enemy.global_position)
				var detect_r: float = ally.vision_radius_night_m
				if enemy.posture == SquadUnit.Posture.STEALTH_CRAWL:
					detect_r *= 0.72
				if ally.posture == SquadUnit.Posture.GARRISONED and ally.garrisoned_fort != null:
					if ally.garrisoned_fort.is_target_in_firing_arc(enemy.global_position):
						detect_r = maxf(detect_r, 56.0)
				if dist <= detect_r:
					spotted = true
					break
		enemy.is_spotted_by_allies = spotted


func _evaluate_mission_conditions() -> void:
	if mission_elapsed_sec >= MISSION_DURATION_REAL_SEC:
		if is_op_held() and count_held_pillboxes() >= 2 and barrages_called >= BARRAGES_REQUIRED_VICTORY:
			mission_outcome = "TACTICAL_VICTORY"
			mission_ended.emit(
				mission_outcome,
				"Tactical Victory: Held OP-01 & %d pillboxes until 04:00 with %d defensive barrages!" % [count_held_pillboxes(), barrages_called]
			)
		elif evacuated_soldiers >= EVAC_REQUIRED_RETREAT:
			mission_outcome = "FIGHTING_RETREAT"
			mission_ended.emit(
				mission_outcome,
				"Historical Outcome: Evacuated %d Royal Scots south toward Kam Shan." % evacuated_soldiers
			)
		else:
			mission_outcome = "DEFEAT"
			mission_ended.emit(mission_outcome, "Redoubt overwhelmed before dawn.")
		return

	if not is_op_held() and evacuated_soldiers >= EVAC_REQUIRED_RETREAT:
		mission_outcome = "FIGHTING_RETREAT"
		mission_ended.emit(
			mission_outcome,
			"Historical Outcome: OP-01 fell, but %d Royal Scots escaped south toward Kam Shan." % evacuated_soldiers
		)
		return

	var any_allied_alive: bool = false
	for ally: SquadUnit in allied_squads:
		if is_instance_valid(ally) and ally.is_alive():
			any_allied_alive = true
			break
	if not any_allied_alive:
		if evacuated_soldiers >= EVAC_REQUIRED_RETREAT:
			mission_outcome = "FIGHTING_RETREAT"
			mission_ended.emit(mission_outcome, "Historical Outcome: %d Royal Scots evacuated south." % evacuated_soldiers)
		else:
			mission_outcome = "DEFEAT"
			mission_ended.emit(mission_outcome, "All Royal Scots sections lost at Shing Mun Redoubt.")


func _build_barbed_wire_perimeter() -> void:
	if barbed_wire_root == null:
		return
	# Perimeter belt forward of PB-403 -> PB-402 -> PB-401b -> PB-401a -> PB-400
	var waypoints: Array[Vector2] = [
		Vector2(-160.0, 120.0),
		Vector2(-150.0, 40.0),
		Vector2(-115.0, -45.0),
		Vector2(-65.0, -82.0),
		Vector2(15.0, -108.0),
		Vector2(95.0, -125.0),
		Vector2(155.0, -95.0),
		Vector2(165.0, -15.0),
		Vector2(142.0, 90.0),
		Vector2(122.0, 148.0),
	]
	var seg_idx: int = 0
	var seg_spacing: float = 11.5
	for i in (waypoints.size() - 1):
		var a: Vector2 = waypoints[i]
		var b: Vector2 = waypoints[i + 1]
		var dist: float = a.distance_to(b)
		var steps: int = maxi(1, int(floorf(dist / seg_spacing)))
		var dir: Vector2 = (b - a).normalized()
		# Local X of barbed_wire_segment.glb runs along the wire length
		var yaw: float = atan2(-dir.y, dir.x)
		for s in steps:
			var t: float = (float(s) + 0.5) / float(steps)
			var p: Vector2 = a.lerp(b, t)
			var y: float = terrain.get_elevation_at(p.x, p.y)
			var wnode := WIRE_SCENE.instantiate() as BarbedWireSegment
			seg_idx += 1
			wnode.segment_id = "wire_%02d" % seg_idx
			wnode.name = wnode.segment_id
			wnode.position = Vector3(p.x, y, p.y)
			wnode.rotation = Vector3(0.0, yaw, 0.0)
			barbed_wire_root.add_child(wnode)
			wnode.wire_cutting_started.connect(_on_wire_cutting_started)
			wnode.wire_breached.connect(_on_wire_breached)
			wire_segments.append(wnode)


func _on_wire_cutting_started(segment: BarbedWireSegment, _cutter: Node3D) -> void:
	_log_event("AUDIO PING [CLINKING]: Wire cutters heard at %s (%.0f, %.0f) — ~6s until breach!" % [
		segment.segment_id, segment.global_position.x, segment.global_position.z
	])


func _on_wire_breached(segment: BarbedWireSegment) -> void:
	_log_event("PERIMETER BREACH: Barbed wire cut at %s!" % segment.segment_id)


func _on_ija_vent_grenade(_ai: IjaInfiltrationAI, vent: VentShaftNode) -> void:
	_log_event("VENT SHAFT HAZARD: IJA dropped Type 97 grenades down %s (%s)!" % [vent.vent_id, vent.tunnel_id])


func _on_ija_satchel_detonated(_ai: IjaInfiltrationAI, fort: FortificationNode) -> void:
	_log_event("SATCHEL CHARGE: Blast on %s rear door (integrity %.0f%%)!" % [
		fort.fortification_id, (fort.integrity / maxf(1.0, fort.max_integrity)) * 100.0
	])


func _on_fortification_neutralized(fort: FortificationNode) -> void:
	if fort.fortification_type == "observation_post":
		set_phone_line_state("CUT")
		_log_event("CRITICAL: OP-01 HAS FALLEN! Artillery lost — evacuate 15+ Royal Scots south toward Kam Shan!")
	else:
		_log_event("FORTIFICATION LOST: %s neutralized by IJA assault scouts!" % fort.fortification_id)


func _on_squad_shot_fired(attacker: SquadUnit, _target: SquadUnit, is_mortar: bool) -> void:
	if is_mortar and attacker.faction == "ija" and phone_line_state == "CONNECTED":
		# Type 89 knee-mortar shelling can sever the exposed surface Fire Command telephone wire
		if randf() < 0.14:
			set_phone_line_state("CUT")
			_log_event("TELEPHONE LINE SEVERED by IJA mortar fire! Repair with Royal Scots [R].")


func _on_squad_eliminated(squad: SquadUnit) -> void:
	_log_event("%s eliminated!" % squad.callsign)


func _on_allied_evacuated(squad: SquadUnit) -> void:
	evacuated_soldiers += squad.alive_models
	_log_event("%s evacuated south to Kam Shan (+%d men, total %d/%d)." % [
		squad.callsign, squad.alive_models, evacuated_soldiers, EVAC_REQUIRED_RETREAT
	])


func _log_event(msg: String) -> void:
	tactical_event_logged.emit("[%s] %s" % [get_historical_clock_string(), msg])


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
	if atmosphere == null:
		atmosphere = get_node_or_null("AtmosphereController") as AtmosphereController
	if atmosphere != null:
		var target_preset := AtmosphereController.LightingPreset.NIGHT_1941 if night_mode else AtmosphereController.LightingPreset.GOLDEN_HOUR
		atmosphere.apply_preset(target_preset)


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("ShingMunLoader: JSON file not found: %s" % path)
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("ShingMunLoader: invalid JSON in %s" % path)
		return {}
	return parsed as Dictionary


func _clear_children(parent: Node) -> void:
	if parent == null:
		return
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
