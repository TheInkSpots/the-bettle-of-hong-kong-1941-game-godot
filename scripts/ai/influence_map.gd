class_name InfluenceMap
extends RefCounted
## 4m x 4m battlefield influence grid (150 x 150 cells over 600m x 600m) updated every 0.5s.
## Tracks:
##  - threat_arc: High inside active pillbox 100-deg cones beyond 18m dead-ground ring + Allied squads.
##  - dead_ground: High in steep slopes/gullies and the 0..18m blind ring beneath pillboxes.

const CELL_SIZE_M: float = 4.0
const MAP_SIZE_M: float = 600.0
const HALF_SIZE_M: float = 300.0
const GRID_DIM: int = 150 # 600 / 4

var threat_arc: PackedFloat32Array = PackedFloat32Array()
var dead_ground: PackedFloat32Array = PackedFloat32Array()
var _terrain_cover: PackedFloat32Array = PackedFloat32Array()
var _terrain_initialized: bool = false


func _init() -> void:
	var count: int = GRID_DIM * GRID_DIM
	threat_arc.resize(count)
	dead_ground.resize(count)
	_terrain_cover.resize(count)


func bake_static_terrain(terrain: HeightmapTerrain) -> void:
	if terrain == null:
		return
	for gz in GRID_DIM:
		var wz: float = cell_to_world_z(gz)
		for gx in GRID_DIM:
			var wx: float = cell_to_world_x(gx)
			var h_c: float = terrain.get_elevation_at(wx, wz)
			var h_e: float = terrain.get_elevation_at(wx + CELL_SIZE_M, wz)
			var h_w: float = terrain.get_elevation_at(wx - CELL_SIZE_M, wz)
			var h_n: float = terrain.get_elevation_at(wx, wz - CELL_SIZE_M)
			var h_s: float = terrain.get_elevation_at(wx, wz + CELL_SIZE_M)
			var dh_dx: float = (h_e - h_w) / (2.0 * CELL_SIZE_M)
			var dh_dz: float = (h_s - h_n) / (2.0 * CELL_SIZE_M)
			var slope_deg: float = rad_to_deg(atan(sqrt(dh_dx * dh_dx + dh_dz * dh_dz)))
			# Concave gullies (center lower than average neighbors) and moderate-steep scrub slopes
			# (15..38 deg) offer natural dead-ground concealment for crawling IJA scouts.
			var neighbor_avg: float = (h_e + h_w + h_n + h_s) * 0.25
			var gully_bonus: float = clampf((neighbor_avg - h_c) * 0.45, 0.0, 0.8)
			var slope_bonus: float = clampf((slope_deg - 12.0) / 26.0, 0.0, 0.65) if slope_deg < 40.0 else 0.0
			_terrain_cover[gz * GRID_DIM + gx] = gully_bonus + slope_bonus
	_terrain_initialized = true


func update_dynamic(fortifications: Array, allied_squads: Array, vent_shafts: Array) -> void:
	var count: int = GRID_DIM * GRID_DIM
	threat_arc.fill(0.0)
	if _terrain_initialized:
		for i in count:
			dead_ground[i] = _terrain_cover[i]
	else:
		dead_ground.fill(0.0)

	# 1. Stamp active Pillbox firing arcs (Threat_Arc) and 0..18m blind rings (Dead_Ground)
	for f_item: Variant in fortifications:
		var fort: FortificationNode = f_item as FortificationNode
		if fort == null or not is_instance_valid(fort):
			continue
		if fort.is_neutralized:
			continue

		var fpos: Vector3 = fort.global_position
		var fwd: Vector3 = fort.get_forward_world_dir()
		var fwd_2d := Vector2(fwd.x, fwd.z).normalized()
		var cos_half: float = cos(deg_to_rad(fort.firing_arc_deg * 0.5))
		var dg_r: float = fort.dead_ground_radius_m
		var max_r: float = fort.firing_arc_range_m
		var active_mg_weight: float = 2.2 if fort.is_garrisoned() else 0.45

		var c_min_x: int = clampi(world_to_cell_x(fpos.x - max_r), 0, GRID_DIM - 1)
		var c_max_x: int = clampi(world_to_cell_x(fpos.x + max_r), 0, GRID_DIM - 1)
		var c_min_z: int = clampi(world_to_cell_z(fpos.z - max_r), 0, GRID_DIM - 1)
		var c_max_z: int = clampi(world_to_cell_z(fpos.z + max_r), 0, GRID_DIM - 1)

		for gz in range(c_min_z, c_max_z + 1):
			var dz: float = cell_to_world_z(gz) - fpos.z
			var row_off: int = gz * GRID_DIM
			for gx in range(c_min_x, c_max_x + 1):
				var dx: float = cell_to_world_x(gx) - fpos.x
				var dist_sq: float = dx * dx + dz * dz
				if dist_sq > max_r * max_r:
					continue
				var dist: float = sqrt(dist_sq)
				var idx: int = row_off + gx
				if dist <= dg_r:
					# Blind dead-ground ring right underneath the loophole!
					dead_ground[idx] += 1.6 * (1.0 - dist / maxf(1.0, dg_r) * 0.3)
				elif fort.fortification_type == "pillbox":
					var dir_2d := Vector2(dx, dz) / dist
					var dot_val: float = fwd_2d.dot(dir_2d)
					if dot_val >= cos_half:
						var falloff: float = 1.0 - (dist - dg_r) / maxf(1.0, max_r - dg_r) * 0.65
						threat_arc[idx] += active_mg_weight * falloff
					else:
						# Rear/flank blind spot behind pillbox
						if dist <= dg_r * 1.9:
							dead_ground[idx] += 0.9

	# 2. Stamp Allied surface squads' night fire zones
	for s_item: Variant in allied_squads:
		var sq: Node3D = s_item as Node3D
		if sq == null or not is_instance_valid(sq):
			continue
		if sq.has_method("is_alive") and not bool(sq.call("is_alive")):
			continue
		if sq.has_method("is_on_surface") and not bool(sq.call("is_on_surface")):
			continue
		var spos: Vector3 = sq.global_position
		var r: float = 48.0
		var c_min_x: int = clampi(world_to_cell_x(spos.x - r), 0, GRID_DIM - 1)
		var c_max_x: int = clampi(world_to_cell_x(spos.x + r), 0, GRID_DIM - 1)
		var c_min_z: int = clampi(world_to_cell_z(spos.z - r), 0, GRID_DIM - 1)
		var c_max_z: int = clampi(world_to_cell_z(spos.z + r), 0, GRID_DIM - 1)
		for gz in range(c_min_z, c_max_z + 1):
			var dz: float = cell_to_world_z(gz) - spos.z
			var row_off: int = gz * GRID_DIM
			for gx in range(c_min_x, c_max_x + 1):
				var dx: float = cell_to_world_x(gx) - spos.x
				var d2: float = dx * dx + dz * dz
				if d2 <= r * r:
					var falloff: float = 1.0 - sqrt(d2) / r
					threat_arc[row_off + gx] += 1.1 * falloff

	# 3. Slight desirability boost around exposed ventilation shafts (infiltration targets)
	for v_item: Variant in vent_shafts:
		var vs: Node3D = v_item as Node3D
		if vs == null or not is_instance_valid(vs):
			continue
		var cx: int = clampi(world_to_cell_x(vs.global_position.x), 0, GRID_DIM - 1)
		var cz: int = clampi(world_to_cell_z(vs.global_position.z), 0, GRID_DIM - 1)
		dead_ground[cz * GRID_DIM + cx] += 0.65


func sample_threat(world_pos: Vector3) -> float:
	var gx: int = clampi(world_to_cell_x(world_pos.x), 0, GRID_DIM - 1)
	var gz: int = clampi(world_to_cell_z(world_pos.z), 0, GRID_DIM - 1)
	return threat_arc[gz * GRID_DIM + gx]


func sample_dead_ground(world_pos: Vector3) -> float:
	var gx: int = clampi(world_to_cell_x(world_pos.x), 0, GRID_DIM - 1)
	var gz: int = clampi(world_to_cell_z(world_pos.z), 0, GRID_DIM - 1)
	return dead_ground[gz * GRID_DIM + gx]


func find_stealth_waypoint(from_pos: Vector3, goal_pos: Vector3, step_dist_m: float = 28.0) -> Vector3:
	## Samples a fan of candidate steps toward goal_pos and picks the cell that maximizes
	## progress + dead_ground concealment while avoiding active Pillbox threat_arc cones.
	var to_goal := Vector2(goal_pos.x - from_pos.x, goal_pos.z - from_pos.z)
	var dist_to_goal: float = to_goal.length()
	if dist_to_goal <= step_dist_m:
		return goal_pos

	var base_ang: float = atan2(to_goal.y, to_goal.x)
	var best_pos: Vector3 = from_pos + Vector3(to_goal.x, 0.0, to_goal.y).normalized() * step_dist_m
	var best_score: float = -1e9

	# Evaluate 9 heading offsets (-80 deg .. +80 deg)
	for offset_deg: float in [-80.0, -60.0, -40.0, -20.0, 0.0, 20.0, 40.0, 60.0, 80.0]:
		var ang: float = base_ang + deg_to_rad(offset_deg)
		var cand_x: float = clampf(from_pos.x + cos(ang) * step_dist_m, -HALF_SIZE_M + 10.0, HALF_SIZE_M - 10.0)
		var cand_z: float = clampf(from_pos.z + sin(ang) * step_dist_m, -HALF_SIZE_M + 10.0, HALF_SIZE_M - 10.0)
		var cand := Vector3(cand_x, from_pos.y, cand_z)

		# Average threat along the segment midpoint & endpoint
		var mid := (from_pos + cand) * 0.5
		var threat: float = sample_threat(cand) * 0.65 + sample_threat(mid) * 0.35
		var dg: float = sample_dead_ground(cand)
		var progress: float = (dist_to_goal - Vector2(goal_pos.x - cand_x, goal_pos.z - cand_z).length()) / step_dist_m
		var score: float = progress * 1.4 + dg * 0.85 - threat * 2.4
		if score > best_score:
			best_score = score
			best_pos = cand

	return best_pos


func world_to_cell_x(wx: float) -> int:
	return int(floorf((wx + HALF_SIZE_M) / CELL_SIZE_M))


func world_to_cell_z(wz: float) -> int:
	return int(floorf((wz + HALF_SIZE_M) / CELL_SIZE_M))


func cell_to_world_x(gx: int) -> float:
	return -HALF_SIZE_M + (float(gx) + 0.5) * CELL_SIZE_M


func cell_to_world_z(gz: int) -> float:
	return -HALF_SIZE_M + (float(gz) + 0.5) * CELL_SIZE_M
