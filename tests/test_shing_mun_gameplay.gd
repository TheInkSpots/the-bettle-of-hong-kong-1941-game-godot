# Headless verification for Mission 2 gameplay: Royal Scots squads, IJA 228th HSM,
# 4m x 4m Influence Map, 100-deg pillbox arcs / 18m dead ground, barbed-wire perimeter,
# London Streets tunnel transit + vent grenade hazard, and Fire Command telephone artillery.
extends SceneTree

var passed: int = 0
var failed: int = 0
var wire_ping_received: bool = false
var wire_breach_received: bool = false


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

	var mission: ShingMunLoader = packed.instantiate() as ShingMunLoader
	root.add_child(mission)
	for _i in 4:
		await physics_frame

	# 1. Allied Royal Scots deployment (8 squads, 39 soldiers total)
	assert_true(mission.allied_squads.size() == 8, "8 Royal Scots squads spawned (got %d)" % mission.allied_squads.size())
	var total_allied_men: int = 0
	for sq: SquadUnit in mission.allied_squads:
		total_allied_men += sq.alive_models
	assert_true(total_allied_men == 39, "39 Royal Scots men deployed (got %d)" % total_allied_men)
	assert_true(mission.wire_segments.size() >= 20, "barbed wire perimeter spawned (%d segments)" % mission.wire_segments.size())

	# 2. Pillbox 100-deg firing arc & 18m dead-ground blind ring
	var pb402: FortificationNode = mission.fortification_nodes.get("PB-402") as FortificationNode
	assert_true(pb402 != null and pb402.is_garrisoned(), "PB-402 garrisoned by Vickers MG team")
	if pb402 != null:
		var fwd: Vector3 = pb402.get_forward_world_dir()
		var in_arc_pt: Vector3 = pb402.global_position + fwd * 45.0
		var dead_ground_pt: Vector3 = pb402.global_position + fwd * 10.0
		var rear_pt: Vector3 = pb402.global_position - fwd * 35.0
		assert_true(pb402.is_target_in_firing_arc(in_arc_pt), "target 45m ahead is in PB-402 firing arc")
		assert_true(not pb402.is_target_in_firing_arc(dead_ground_pt), "target 10m ahead blocked by 18m dead ground")
		assert_true(pb402.is_in_dead_ground(dead_ground_pt), "target 10m ahead flagged as dead ground")
		assert_true(not pb402.is_target_in_firing_arc(rear_pt), "target behind rear door outside firing arc")

		# 3. InfluenceMap threat_arc vs dead_ground
		assert_true(mission.influence_map != null, "InfluenceMap initialized")
		var threat_in_arc: float = mission.influence_map.sample_threat(in_arc_pt)
		var threat_in_dg: float = mission.influence_map.sample_threat(dead_ground_pt)
		var dg_score_near: float = mission.influence_map.sample_dead_ground(dead_ground_pt)
		assert_true(threat_in_arc > 1.0, "InfluenceMap Threat_Arc high in PB-402 cone (%.2f)" % threat_in_arc)
		assert_true(threat_in_dg < threat_in_arc, "InfluenceMap Threat_Arc lower inside dead ground (%.2f < %.2f)" % [threat_in_dg, threat_in_arc])
		assert_true(dg_score_near > 1.0, "InfluenceMap Dead_Ground high in 0-18m blind ring (%.2f)" % dg_score_near)

	# 4. Barbed-wire high-cost nav link + 6s engineer breach + audio ping signal
	var test_wire: BarbedWireSegment = mission.wire_segments[0]
	assert_true(test_wire.get_nav_cost() == 6.0, "intact barbed wire nav cost == 6.0")
	test_wire.wire_cutting_started.connect(_on_wire_ping)
	test_wire.wire_breached.connect(_on_wire_breached)
	var ija_sq: SquadUnit = mission.spawn_ija_squad("ija_228_assault_scouts", "228-Test", Vector2(test_wire.global_position.x, test_wire.global_position.z - 2.0))
	assert_true(ija_sq != null and ija_sq.alive_models == 10, "IJA 228th scout squad spawned (10 men)")
	var ai: IjaInfiltrationAI = mission.ija_ai_controllers.back() as IjaInfiltrationAI
	assert_true(ai != null and ai.get_state_name() == "RECON_CRAWL", "IJA AI starts in RECON_CRAWL")

	# Step AI through RECON_CRAWL -> BREACH_WIRE -> wire cut -> INFILTRATE_DEAD_GROUND
	for _step in 80:
		ai.tick(0.1, mission.fortification_nodes.values(), mission.wire_segments, mission.vent_nodes.values(), mission.allied_squads)
	assert_true(wire_ping_received, "barbed-wire metallic cutting ping emitted")
	assert_true(wire_breach_received and test_wire.is_breached, "IJA engineers cut through barbed wire in 6s")
	assert_true(test_wire.get_nav_cost() == 1.0, "breached barbed wire drops nav cost to 1.0")
	assert_true(ai.get_state_name() == "INFILTRATE_DEAD_GROUND", "IJA AI transitioned to INFILTRATE_DEAD_GROUND (got %s)" % ai.get_state_name())

	# 5. London Streets Underground Tunnel Transit + Vent Shaft Type 97 Grenade Hazard
	var pb400: FortificationNode = mission.fortification_nodes.get("PB-400") as FortificationNode
	var op01: FortificationNode = mission.fortification_nodes.get("OP-01") as FortificationNode
	var a1_sq: SquadUnit = op01.garrisoned_squad as SquadUnit
	var mg400: SquadUnit = pb400.garrisoned_squad as SquadUnit
	mg400.eject_from_garrison() # free PB-400 so A-1 can transit Oxford Street tunnel
	var transit_ok: bool = mission.order_tunnel_transit(a1_sq, "PB-400")
	assert_true(transit_ok and a1_sq.posture == SquadUnit.Posture.IN_TUNNEL, "A-1 entered Oxford Street tunnel toward PB-400")
	assert_true(a1_sq.active_tunnel_id == "tunnel_oxford_street", "active tunnel is tunnel_oxford_street")

	# Simulate IJA dropping grenade down vent_01 (which sits on tunnel_oxford_street)
	var hp_before_vent: float = a1_sq.total_hp
	var vent01: VentShaftNode = mission.vent_nodes.get("vent_01") as VentShaftNode
	ai.target_vent = vent01
	ai.state = IjaInfiltrationAI.State.DROP_GRENADE_SHAFT
	ai.tick(2.5, mission.fortification_nodes.values(), mission.wire_segments, mission.vent_nodes.values(), mission.allied_squads)
	assert_true(a1_sq.total_hp < hp_before_vent, "vent-shaft grenade damaged Royal Scots transiting Oxford Street tunnel")

	# 6. Fire Command Telephone sever/repair + Defensive Artillery Barrage
	# Re-garrison OP-01 with A-2 so OP-01 has an active Fire Command observer
	var a2_sq: SquadUnit = mission.allied_squads[1]
	a2_sq.enter_garrison(op01)
	mission.set_phone_line_state("CUT")
	assert_true(not mission.call_defensive_barrage(ija_sq.global_position), "barrage blocked while telephone line is CUT")
	assert_true(mission.repair_telephone_line(a2_sq), "Royal Scots Rifle Section repaired telephone line")
	assert_true(mission.phone_line_state == "CONNECTED", "telephone line restored to CONNECTED")
	var barrage_ok: bool = mission.call_defensive_barrage(ija_sq.global_position)
	assert_true(barrage_ok and mission.barrages_called == 1, "Fire Command defensive barrage landed (#1)")

	# 7. Clean teardown
	mission.set_tactical_pause(false)
	mission.set_slow_mo(false)
	mission.queue_free()
	await process_frame


func _on_wire_ping(_seg: BarbedWireSegment, _cutter: Node3D) -> void:
	wire_ping_received = true


func _on_wire_breached(_seg: BarbedWireSegment) -> void:
	wire_breach_received = true
