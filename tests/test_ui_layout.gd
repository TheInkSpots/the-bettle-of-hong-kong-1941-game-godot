# Headless verification for 1941 Wartime HUD layout across screen sizes +
# Forward+ atmosphere (PhysicalSkyMaterial, ACES, SSAO, Volumetric Fog),
# reservoir water mesh, and MultiMeshInstance3D vegetation scattering.
extends SceneTree

const SIZES: Array[Vector2i] = [
	Vector2i(1152, 648),
	Vector2i(1280, 720),
	Vector2i(1536, 648),
]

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


func _run_all() -> void:
	await process_frame
	var packed: PackedScene = load("res://scenes/missions/shing_mun_redoubt.tscn") as PackedScene
	assert_true(packed != null, "mission scene loads")
	if packed == null:
		return

	# 1. Visual pipeline checks (Atmosphere, Reservoir Water, MultiMesh Vegetation)
	var mission: ShingMunLoader = packed.instantiate() as ShingMunLoader
	root.add_child(mission)
	await process_frame
	await process_frame

	var env: Environment = mission.world_env.environment
	assert_true(env != null and env.sky != null and env.sky.sky_material is PhysicalSkyMaterial, "PhysicalSkyMaterial active")
	assert_true(env.tonemap_mode == Environment.TONE_MAPPER_ACES, "ACES Filmic tonemap active")
	assert_true(env.ssao_enabled and env.ssil_enabled and env.volumetric_fog_enabled, "SSAO + SSIL + Volumetric Fog enabled")
	assert_true(mission.sun_light.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "4-split PSSM directional shadows active")

	var water_mi: MeshInstance3D = mission.terrain.get_node_or_null("ShingMunReservoirWater") as MeshInstance3D
	assert_true(water_mi != null and water_mi.visible and water_mi.mesh != null, "Shing Mun Reservoir water mesh active")
	assert_true(mission.vegetation != null and mission.vegetation.total_instances_placed > 800, "MultiMesh vegetation scattered (%d instances)" % (mission.vegetation.total_instances_placed if mission.vegetation != null else 0))

	# Cycle atmosphere presets cleanly (NIGHT -> GOLDEN_HOUR -> OVERCAST_DAWN -> NIGHT)
	mission.toggle_lighting()
	assert_true(mission.get_lighting_label_short() == "SUNSET", "preset cycled to GOLDEN_HOUR")
	mission.toggle_lighting()
	assert_true(mission.get_lighting_label_short() == "DAWN", "preset cycled to OVERCAST_DAWN")
	mission.toggle_lighting()
	assert_true(mission.get_lighting_label_short() == "NIGHT", "preset cycled back to NIGHT")

	mission.queue_free()
	await process_frame

	# 2. Responsive HUD Layout Check across 3 viewport sizes (no clipping, no panel overlap)
	for sz: Vector2i in SIZES:
		var vp := SubViewport.new()
		vp.size = sz
		root.add_child(vp)
		var inst: ShingMunLoader = packed.instantiate() as ShingMunLoader
		vp.add_child(inst)
		await process_frame
		await process_frame
		await process_frame

		var hud_root: Control = inst.get_node("HUD/Root") as Control
		assert_true(hud_root != null and hud_root.mouse_filter == Control.MOUSE_FILTER_IGNORE, "HUD root ignores mouse at %s" % sz)
		var screen := Rect2(Vector2.ZERO, Vector2(sz))
		var panel_rects: Array[Rect2] = []
		var panel_names: Array[String] = []
		for child: Node in hud_root.get_children():
			if child is PanelContainer:
				var p: PanelContainer = child as PanelContainer
				if not p.visible:
					continue
				var r: Rect2 = p.get_global_rect()
				assert_true(screen.encloses(r), "HUD panel %s inside viewport %s (%s)" % [p.name, sz, r])
				for prev_i in panel_rects.size():
					assert_true(
						not r.intersects(panel_rects[prev_i]),
						"HUD panels %s and %s do not overlap at %s" % [p.name, panel_names[prev_i], sz]
					)
				panel_rects.append(r)
				panel_names.append(p.name)

		inst.queue_free()
		vp.queue_free()
		await process_frame
