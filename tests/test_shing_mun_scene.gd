# Headless verification for Step 4: Shing Mun Redoubt terrain, Jolt collider raycasts,
# fortification placement/azimuths, tunnel overlay, and NavigationRegion3D baking.
# Run with: /Applications/Godot.app/Contents/MacOS/Godot --headless --path . --script res://tests/test_shing_mun_scene.gd
extends SceneTree

var passed: int = 0
var failed: int = 0


func _initialize() -> void:
	await _run_all()
	print("Results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func assert_true(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s" % label)


func assert_near(actual: float, expected: float, tol: float, label: String) -> void:
	if absf(actual - expected) <= tol:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %.3f +/- %.3f, got %.3f" % [label, expected, tol, actual])


func _run_all() -> void:
	await process_frame
	var packed: PackedScene = load("res://scenes/missions/shing_mun_redoubt.tscn") as PackedScene
	assert_true(packed != null, "mission scene loads")
	if packed == null:
		return

	var mission: ShingMunLoader = packed.instantiate() as ShingMunLoader
	assert_true(mission != null, "mission root is ShingMunLoader")
	if mission == null:
		return

	root.add_child(mission)
	# Step physics so Jolt registers HeightMapShape3D and _physics_process snaps via raycast
	for _i in 4:
		await physics_frame

	assert_true(mission.fortification_nodes.size() == 6, "6 fortifications spawned")
	assert_true(mission.vent_nodes.size() == 12, "12 vent shafts spawned")
	assert_true(mission.tunnel_records.size() == 6, "6 London Street tunnels loaded")
	assert_true(mission.raycast_snap_results.size() == 18, "all 18 structures snapped via Jolt raycast (got %d)" % mission.raycast_snap_results.size())

	# Cross-check raycast hit elevations and azimuth bearings against fortifications_shing_mun.json
	var raw_text: String = FileAccess.get_file_as_string("res://data/maps/fortifications_shing_mun.json")
	var manifest: Dictionary = JSON.parse_string(raw_text) as Dictionary
	var forts: Array = manifest.get("fortifications", []) as Array
	for item: Variant in forts:
		var fd: Dictionary = item as Dictionary
		var fid: String = String(fd["id"])
		var wp: Dictionary = fd["world_pos"] as Dictionary
		var expected_y: float = float(wp["y"])
		var expected_az: float = float(fd["facing_azimuth_deg"])

		assert_true(mission.raycast_snap_results.has(fid), "raycast hit recorded for %s" % fid)
		if mission.raycast_snap_results.has(fid):
			var snapped_y: float = float(mission.raycast_snap_results[fid])
			assert_near(snapped_y, expected_y, 0.75, "%s raycast elevation matches DTM" % fid)

		var fnode: FortificationNode = mission.fortification_nodes.get(fid) as FortificationNode
		if fnode != null:
			var fwd: Vector3 = fnode.get_forward_world_dir()
			var expected_rad: float = deg_to_rad(expected_az)
			var expected_dir := Vector3(sin(expected_rad), 0.0, -cos(expected_rad))
			var dot_val: float = fwd.dot(expected_dir)
			assert_true(dot_val > 0.999, "%s azimuth %.1f deg matches forward vector (dot=%.4f)" % [fid, expected_az, dot_val])

	# Verify NavigationRegion3D slope limit (40 deg) and live bake
	var nav_mesh: NavigationMesh = mission.nav_region.navigation_mesh
	assert_true(nav_mesh != null, "NavigationMesh assigned")
	if nav_mesh != null:
		assert_near(nav_mesh.agent_max_slope, 40.0, 0.01, "navmesh agent_max_slope == 40 deg")
		mission.bake_navmesh()
		await process_frame
		var poly_count: int = nav_mesh.get_polygon_count()
		print("Baked NavigationMesh polygons: %d (vertices: %d)" % [poly_count, nav_mesh.get_vertices().size()])
		assert_true(poly_count > 100, "baked NavigationMesh has >100 walkable polygons")

	# Verify tactical toggles
	assert_true(mission.toggle_tunnels() == false and not mission.tunnel_overlay_root.visible, "toggle_tunnels hides overlay")
	assert_true(mission.toggle_tunnels() == true and mission.tunnel_overlay_root.visible, "toggle_tunnels restores overlay")
	assert_true(mission.toggle_firing_arcs() == false, "toggle_firing_arcs off")
	assert_true(mission.toggle_firing_arcs() == true, "toggle_firing_arcs on")
	assert_true(mission.toggle_lighting() == false and not mission.night_mode, "toggle_lighting switches to golden hour")
	assert_true(mission.toggle_lighting() == false and not mission.night_mode, "toggle_lighting switches to dawn mist")
	assert_true(mission.toggle_lighting() == true and mission.night_mode, "toggle_lighting cycles back to night")

	mission.queue_free()
	await process_frame
