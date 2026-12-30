class_name IjaInfiltrationAI
extends Node
## Utility-Weighted Hierarchical State Machine (HSM) for Colonel Doi's 228th Regiment
## Night Assault Scouts, driven by the 4m x 4m InfluenceMap.
## States match doc/mpv.md Section 3:
##   1. RECON_CRAWL
##   2. BREACH_WIRE
##   3. INFILTRATE_DEAD_GROUND
##   4. DROP_GRENADE_SHAFT
##   5. ASSAULT_PILLBOX
##   6. SUPPRESS_AND_FIX (+ SMOKE_AND_RETREAT & EXPLOIT_TO_OP)

signal state_changed(ai: IjaInfiltrationAI, old_state: String, new_state: String)
signal vent_grenade_dropped(ai: IjaInfiltrationAI, vent: VentShaftNode)
signal satchel_detonated(ai: IjaInfiltrationAI, fort: FortificationNode)

enum State {
	RECON_CRAWL,
	BREACH_WIRE,
	INFILTRATE_DEAD_GROUND,
	DROP_GRENADE_SHAFT,
	ASSAULT_PILLBOX,
	SUPPRESS_AND_FIX,
	SMOKE_AND_RETREAT,
	EXPLOIT_TO_OP,
}

const STATE_NAMES: Dictionary = {
	State.RECON_CRAWL: "RECON_CRAWL",
	State.BREACH_WIRE: "BREACH_WIRE",
	State.INFILTRATE_DEAD_GROUND: "INFILTRATE_DEAD_GROUND",
	State.DROP_GRENADE_SHAFT: "DROP_GRENADE_SHAFT",
	State.ASSAULT_PILLBOX: "ASSAULT_PILLBOX",
	State.SUPPRESS_AND_FIX: "SUPPRESS_AND_FIX",
	State.SMOKE_AND_RETREAT: "SMOKE_AND_RETREAT",
	State.EXPLOIT_TO_OP: "EXPLOIT_TO_OP",
}

const MIN_STATE_HOLD_SEC: float = 0.5

var squad: SquadUnit = null
var influence_map: InfluenceMap = null
var state: State = State.RECON_CRAWL
var target_fort: FortificationNode = null
var target_wire: BarbedWireSegment = null
var target_vent: VentShaftNode = null

var _state_time: float = 0.0
var _repath_timer: float = 0.0
var _grenade_timer: float = 0.0
var _satchel_timer: float = 0.0
var _retreat_timer: float = 0.0
var _used_vents: Dictionary = {}
var _queued_state: int = -1


func setup(p_squad: SquadUnit, p_influence_map: InfluenceMap) -> void:
	squad = p_squad
	influence_map = p_influence_map
	_enter_state(State.RECON_CRAWL)


func get_state_name() -> String:
	return String(STATE_NAMES.get(state, "UNKNOWN"))


func tick(delta: float, fortifications: Array, wires: Array, vents: Array, allied_squads: Array) -> void:
	if squad == null or not squad.is_alive() or influence_map == null:
		return

	_state_time += delta
	_repath_timer -= delta
	_queued_state = -1

	if target_fort == null or not is_instance_valid(target_fort) or target_fort.is_neutralized:
		target_fort = _pick_target_fortification(fortifications)

	match state:
		State.RECON_CRAWL:
			_tick_recon_crawl(wires, allied_squads)
		State.BREACH_WIRE:
			_tick_breach_wire(delta)
		State.INFILTRATE_DEAD_GROUND:
			_tick_infiltrate_dead_ground(vents)
		State.DROP_GRENADE_SHAFT:
			_tick_drop_grenade_shaft(delta, allied_squads)
		State.ASSAULT_PILLBOX:
			_tick_assault_pillbox(delta)
		State.SUPPRESS_AND_FIX:
			_tick_suppress_and_fix(allied_squads)
		State.SMOKE_AND_RETREAT:
			_tick_smoke_and_retreat(delta)
		State.EXPLOIT_TO_OP:
			_tick_exploit_to_op(fortifications)

	if _queued_state >= 0 and _queued_state != int(state) and _state_time >= MIN_STATE_HOLD_SEC:
		_enter_state(_queued_state as State)


func _queue_state(next_state: State) -> void:
	_queued_state = int(next_state)


func _enter_state(new_state: State) -> void:
	var old_name: String = get_state_name()
	if target_wire != null and state == State.BREACH_WIRE:
		target_wire.cancel_cutting()
	state = new_state
	_state_time = 0.0
	_repath_timer = 0.0
	_grenade_timer = 0.0
	_satchel_timer = 0.0
	_retreat_timer = 0.0

	if squad != null:
		match state:
			State.RECON_CRAWL:
				squad.set_stealth_crawl(true)
			State.INFILTRATE_DEAD_GROUND, State.EXPLOIT_TO_OP:
				squad.set_stealth_crawl(false)
			State.SMOKE_AND_RETREAT:
				squad.set_stealth_crawl(false)
				var retreat_pos: Vector3 = squad.global_position + Vector3(0.0, 0.0, -32.0)
				squad.command_move_to(retreat_pos, true)
			_:
				squad.set_stealth_crawl(false)

	state_changed.emit(self, old_name, get_state_name())


func _tick_recon_crawl(wires: Array, allied_squads: Array) -> void:
	# Transition: Spotted & fired upon -> SUPPRESS_AND_FIX
	if squad.is_spotted_by_allies and squad.suppression > 35.0:
		_queue_state(State.SUPPRESS_AND_FIX)
		return

	# Transition: Reaches intact Barbed Wire -> BREACH_WIRE
	var near_wire: BarbedWireSegment = _find_nearest_intact_wire(wires, 14.0)
	if near_wire != null:
		target_wire = near_wire
		_queue_state(State.BREACH_WIRE)
		return

	# Transition: Already inside perimeter near a pillbox -> INFILTRATE_DEAD_GROUND
	if target_fort != null and squad.global_position.distance_to(target_fort.global_position) <= 42.0:
		_queue_state(State.INFILTRATE_DEAD_GROUND)
		return

	# Crawl along lowest Threat_Arc / highest Dead_Ground gullies toward target_fort
	if _repath_timer <= 0.0 and target_fort != null:
		_repath_timer = 1.2
		var wp: Vector3 = influence_map.find_stealth_waypoint(
			squad.global_position,
			target_fort.get_rear_assault_position(),
			28.0
		)
		squad.command_move_to(wp, false)
	# Keep unused parameter referenced cleanly
	if allied_squads.is_empty() and target_fort == null:
		return


func _tick_breach_wire(delta: float) -> void:
	if squad.is_pinned():
		_queue_state(State.SMOKE_AND_RETREAT)
		return
	if target_wire == null or not is_instance_valid(target_wire) or target_wire.is_breached:
		_queue_state(State.INFILTRATE_DEAD_GROUND)
		return

	var dist: float = squad.global_position.distance_to(target_wire.global_position)
	if dist > 6.5:
		if _repath_timer <= 0.0:
			_repath_timer = 0.8
			squad.command_move_to(target_wire.global_position, false)
		return

	# 2 engineers channel 6s wire cutting (emits metallic clinking alert!)
	var done: bool = target_wire.advance_cutting(delta, squad)
	if done:
		_queue_state(State.INFILTRATE_DEAD_GROUND)


func _tick_infiltrate_dead_ground(vents: Array) -> void:
	if squad.is_pinned():
		_queue_state(State.SMOKE_AND_RETREAT)
		return
	if target_fort == null:
		_queue_state(State.EXPLOIT_TO_OP)
		return

	# Check for nearby uncontested ventilation shaft first!
	var vent: VentShaftNode = _find_nearest_unused_vent(vents, 28.0)
	if vent != null:
		target_vent = vent
		if squad.global_position.distance_to(vent.global_position) <= 6.5:
			_queue_state(State.DROP_GRENADE_SHAFT)
			return
		if _repath_timer <= 0.0:
			_repath_timer = 0.9
			squad.command_move_to(vent.global_position, true)
		return

	# Otherwise sprint into the 0..18m dead-ground blind ring / rear door of target pillbox
	var assault_pt: Vector3 = target_fort.get_rear_assault_position()
	if squad.global_position.distance_to(assault_pt) <= 8.5 or target_fort.is_in_dead_ground(squad.global_position):
		if squad.global_position.distance_to(assault_pt) <= 9.0:
			_queue_state(State.ASSAULT_PILLBOX)
			return
	if _repath_timer <= 0.0:
		_repath_timer = 0.9
		var wp: Vector3 = influence_map.find_stealth_waypoint(squad.global_position, assault_pt, 24.0)
		squad.command_move_to(wp, true)


func _tick_drop_grenade_shaft(delta: float, allied_squads: Array) -> void:
	if target_vent == null or not is_instance_valid(target_vent):
		_queue_state(State.ASSAULT_PILLBOX)
		return
	_grenade_timer += delta
	if _grenade_timer < 2.2:
		return

	# Toss Type 97 grenades down the ventilation shaft!
	_used_vents[target_vent.vent_id] = true
	for s_item: Variant in allied_squads:
		var ally: SquadUnit = s_item as SquadUnit
		if ally == null or not ally.is_alive():
			continue
		if ally.posture == SquadUnit.Posture.IN_TUNNEL and ally.active_tunnel_id == target_vent.tunnel_id:
			ally.apply_vent_grenade_blast(210.0, 180.0)
	vent_grenade_dropped.emit(self, target_vent)
	target_vent = null
	_queue_state(State.ASSAULT_PILLBOX)


func _tick_assault_pillbox(delta: float) -> void:
	if target_fort == null or not is_instance_valid(target_fort) or target_fort.is_neutralized:
		_queue_state(State.EXPLOIT_TO_OP)
		return
	var rear_pt: Vector3 = target_fort.get_rear_assault_position()
	if squad.global_position.distance_to(rear_pt) > 9.5:
		if _repath_timer <= 0.0:
			_repath_timer = 0.8
			squad.command_move_to(rear_pt, true)
		return

	# Plant satchel charge on rear blast door (4.5s channel)
	_satchel_timer += delta
	if _satchel_timer >= 4.5:
		_satchel_timer = 0.0
		target_fort.apply_satchel_damage(60.0)
		satchel_detonated.emit(self, target_fort)
		if target_fort.is_neutralized:
			_queue_state(State.EXPLOIT_TO_OP)


func _tick_suppress_and_fix(allied_squads: Array) -> void:
	if squad.is_pinned():
		_queue_state(State.SMOKE_AND_RETREAT)
		return
	# Hold fire position briefly to pin surface defenders, then flank into dead ground
	var surface_target: SquadUnit = _find_nearest_surface_ally(allied_squads, 65.0)
	if surface_target == null or surface_target.is_pinned() or _state_time >= 5.0:
		_queue_state(State.INFILTRATE_DEAD_GROUND)


func _tick_smoke_and_retreat(delta: float) -> void:
	_retreat_timer += delta
	if not squad.is_pinned() and _retreat_timer >= 4.0:
		_queue_state(State.RECON_CRAWL)


func _tick_exploit_to_op(fortifications: Array) -> void:
	var op: FortificationNode = null
	for f_item: Variant in fortifications:
		var fort: FortificationNode = f_item as FortificationNode
		if fort != null and fort.fortification_type == "observation_post" and not fort.is_neutralized:
			op = fort
			break
	if op != null:
		target_fort = op
		_queue_state(State.INFILTRATE_DEAD_GROUND)


func _pick_target_fortification(fortifications: Array) -> FortificationNode:
	var best: FortificationNode = null
	var best_score: float = -1e9
	for f_item: Variant in fortifications:
		var fort: FortificationNode = f_item as FortificationNode
		if fort == null or not is_instance_valid(fort) or fort.is_neutralized:
			continue
		var dist: float = squad.global_position.distance_to(fort.global_position)
		# Prioritize nearest perimeter pillboxes before pushing up to OP-01
		var op_penalty: float = 80.0 if fort.fortification_type == "observation_post" else 0.0
		var score: float = -dist - op_penalty
		if score > best_score:
			best_score = score
			best = fort
	return best


func _find_nearest_intact_wire(wires: Array, max_dist: float) -> BarbedWireSegment:
	var best: BarbedWireSegment = null
	var best_d: float = max_dist
	for w_item: Variant in wires:
		var w: BarbedWireSegment = w_item as BarbedWireSegment
		if w == null or not is_instance_valid(w) or w.is_breached:
			continue
		var d: float = squad.global_position.distance_to(w.global_position)
		if d < best_d:
			best_d = d
			best = w
	return best


func _find_nearest_unused_vent(vents: Array, max_dist: float) -> VentShaftNode:
	var best: VentShaftNode = null
	var best_d: float = max_dist
	for v_item: Variant in vents:
		var v: VentShaftNode = v_item as VentShaftNode
		if v == null or not is_instance_valid(v) or _used_vents.has(v.vent_id):
			continue
		var d: float = squad.global_position.distance_to(v.global_position)
		if d < best_d:
			best_d = d
			best = v
	return best


func _find_nearest_surface_ally(allied_squads: Array, max_dist: float) -> SquadUnit:
	var best: SquadUnit = null
	var best_d: float = max_dist
	for s_item: Variant in allied_squads:
		var ally: SquadUnit = s_item as SquadUnit
		if ally == null or not ally.is_on_surface():
			continue
		var d: float = squad.global_position.distance_to(ally.global_position)
		if d < best_d:
			best_d = d
			best = ally
	return best
