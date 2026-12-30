class_name MissionHUD
extends CanvasLayer
## 1941 Wartime Ordnance-Map Military HUD for Mission 2 (Shing Mun Redoubt).
## Responsive anchored containers, event-driven dispatch feed, clickable tactical controls,
## squad HP/Suppression/Stamina meters, and London Streets tunnel transit buttons.

@onready var root_ctrl: Control = $Root
@onready var mission: ShingMunLoader = get_parent() as ShingMunLoader
@onready var cam: TacticalCamera = get_node_or_null("../TacticalCamera") as TacticalCamera

# Top-Left: Fire Command & Tactical Overlays
@onready var phone_badge: Label = $Root/TopLeft/VBox/PhoneBadge
@onready var barrage_info: Label = $Root/TopLeft/VBox/BarrageInfo
@onready var barrage_bar: ProgressBar = $Root/TopLeft/VBox/BarrageBar
@onready var btn_barrage: Button = $Root/TopLeft/VBox/FireRow/BtnBarrage
@onready var btn_repair: Button = $Root/TopLeft/VBox/FireRow/BtnRepair
@onready var btn_tunnels: Button = $Root/TopLeft/VBox/OverlayRow/BtnTunnels
@onready var btn_arcs: Button = $Root/TopLeft/VBox/OverlayRow/BtnArcs
@onready var btn_light: Button = $Root/TopLeft/VBox/OverlayRow/BtnLight

# Top-Center: Historical Clock & Objectives
@onready var clock_label: Label = $Root/TopCenter/VBox/ClockRow/ClockLabel
@onready var obj_label: Label = $Root/TopCenter/VBox/ClockRow/ObjLabel
@onready var time_bar: ProgressBar = $Root/TopCenter/VBox/TimeBar
@onready var btn_pause: Button = $Root/TopCenter/VBox/SpeedRow/BtnPause
@onready var btn_slow: Button = $Root/TopCenter/VBox/SpeedRow/BtnSlow
@onready var btn_normal: Button = $Root/TopCenter/VBox/SpeedRow/BtnNormal

# Top-Right: Signals Dispatch Log
@onready var event_log_label: Label = $Root/TopRight/VBox/EventLog

# Bottom-Center: Squad Inspector + Roster + Tunnel Transit
@onready var squad_name_label: Label = $Root/BottomCenter/VBox/InspectorRow/SquadInfo/SquadName
@onready var squad_pips_label: Label = $Root/BottomCenter/VBox/InspectorRow/SquadInfo/SquadPips
@onready var hp_bar: ProgressBar = $Root/BottomCenter/VBox/InspectorRow/Meters/HpRow/HpBar
@onready var sup_bar: ProgressBar = $Root/BottomCenter/VBox/InspectorRow/Meters/SupRow/SupBar
@onready var stam_bar: ProgressBar = $Root/BottomCenter/VBox/InspectorRow/Meters/StamRow/StamBar
@onready var action_row: HBoxContainer = $Root/BottomCenter/VBox/InspectorRow/ActionsBox/ActionRow
@onready var tunnel_row: HBoxContainer = $Root/BottomCenter/VBox/InspectorRow/ActionsBox/TunnelRow
@onready var roster_box: HBoxContainer = $Root/BottomCenter/VBox/RosterRow

# Bottom-Left & Outcome
@onready var cursor_label: Label = $Root/BottomLeft/CursorLabel
@onready var outcome_panel: PanelContainer = $Root/OutcomePanel
@onready var outcome_label: Label = $Root/OutcomePanel/VBox/OutcomeLabel

var _event_lines: Array[String] = []
var _artillery_armed: bool = false
var _refresh_accum: float = 0.0
var _sb_hp: StyleBoxFlat = null
var _sb_sup_low: StyleBoxFlat = null
var _sb_sup_high: StyleBoxFlat = null
var _sb_stam: StyleBoxFlat = null
var _sb_barrage: StyleBoxFlat = null
var _sb_time: StyleBoxFlat = null


func _ready() -> void:
	if root_ctrl != null:
		root_ctrl.theme = WartimeTheme.build()
	_setup_bar_styles()
	_wire_buttons()
	if outcome_panel != null:
		outcome_panel.visible = false
	if mission != null:
		mission.tactical_event_logged.connect(_on_event_logged)
		mission.mission_ended.connect(_on_mission_ended)
		mission.selection_changed.connect(_on_selection_changed)
		mission.phone_state_changed.connect(_on_phone_state_changed)
	call_deferred("_post_ready_init")


func _post_ready_init() -> void:
	_rebuild_roster_buttons()
	_refresh_hud()


func _process(delta: float) -> void:
	_refresh_accum += delta if Engine.time_scale > 0.01 else (1.0 / 60.0)
	if _refresh_accum < 0.2:
		return
	_refresh_accum = 0.0
	_refresh_hud()


func set_artillery_armed(armed: bool) -> void:
	_artillery_armed = armed
	_refresh_hud()


func update_cursor_readout(easting: float, northing: float, pos: Vector3) -> void:
	if cursor_label == null:
		return
	var arm_tag: String = "  >> CLICK TARGET FOR BARRAGE <<" if _artillery_armed else ""
	cursor_label.text = "EPSG:2326  E %.1f  N %.1f  |  %.1f m HKPD%s" % [
		easting, northing, pos.y, arm_tag
	]


func _setup_bar_styles() -> void:
	_sb_hp = WartimeTheme.make_bar_fill(WartimeTheme.COL_ACCENT_GREEN)
	_sb_sup_low = WartimeTheme.make_bar_fill(WartimeTheme.COL_ACCENT_AMBER)
	_sb_sup_high = WartimeTheme.make_bar_fill(WartimeTheme.COL_ACCENT_RED)
	_sb_stam = WartimeTheme.make_bar_fill(WartimeTheme.COL_ACCENT_CYAN)
	_sb_barrage = WartimeTheme.make_bar_fill(WartimeTheme.COL_ACCENT_AMBER)
	_sb_time = WartimeTheme.make_bar_fill(Color(0.76, 0.68, 0.44, 0.95))

	if hp_bar != null:
		hp_bar.add_theme_stylebox_override("fill", _sb_hp)
	if sup_bar != null:
		sup_bar.add_theme_stylebox_override("fill", _sb_sup_low)
	if stam_bar != null:
		stam_bar.add_theme_stylebox_override("fill", _sb_stam)
	if barrage_bar != null:
		barrage_bar.add_theme_stylebox_override("fill", _sb_barrage)
	if time_bar != null:
		time_bar.add_theme_stylebox_override("fill", _sb_time)


func _wire_buttons() -> void:
	if btn_barrage != null:
		btn_barrage.pressed.connect(_on_btn_barrage)
	if btn_repair != null:
		btn_repair.pressed.connect(_on_btn_repair)
	if btn_tunnels != null:
		btn_tunnels.pressed.connect(_on_btn_tunnels)
	if btn_arcs != null:
		btn_arcs.pressed.connect(_on_btn_arcs)
	if btn_light != null:
		btn_light.pressed.connect(_on_btn_light)
	if btn_pause != null:
		btn_pause.pressed.connect(func() -> void:
			if mission != null:
				mission.set_tactical_pause(not mission.tactical_paused)
				_refresh_hud()
		)
	if btn_slow != null:
		btn_slow.pressed.connect(func() -> void:
			if mission != null:
				mission.set_tactical_pause(false)
				mission.set_slow_mo(true)
				_refresh_hud()
		)
	if btn_normal != null:
		btn_normal.pressed.connect(func() -> void:
			if mission != null:
				mission.set_tactical_pause(false)
				mission.set_slow_mo(false)
				_refresh_hud()
		)


func _refresh_hud() -> void:
	if mission == null:
		return

	# Top-Center Mission Strip
	if clock_label != null:
		var spd: String = "PAUSED" if mission.tactical_paused else ("25%" if mission.slow_mo_active else "1x")
		clock_label.text = "%s / 04:00 [%s]" % [mission.get_historical_clock_string(), spd]
		clock_label.modulate = WartimeTheme.COL_ACCENT_AMBER if mission.tactical_paused else WartimeTheme.COL_TEXT_IVORY
	if obj_label != null:
		obj_label.text = "OP-01: %s | PBs: %d/5 | Evac: %d/15" % [
			"HELD" if mission.is_op_held() else "LOST",
			mission.count_held_pillboxes(),
			mission.evacuated_soldiers,
		]
	if time_bar != null:
		time_bar.ratio = clampf(mission.mission_elapsed_sec / ShingMunLoader.MISSION_DURATION_REAL_SEC, 0.0, 1.0)

	# Top-Left Fire Command
	if phone_badge != null:
		var ok: bool = mission.phone_line_state == "CONNECTED"
		phone_badge.text = "[OK] LINE CONNECTED" if ok else "[!] LINE %s - REPAIR [R]" % mission.phone_line_state
		phone_badge.modulate = WartimeTheme.COL_ACCENT_GREEN if ok else WartimeTheme.COL_ACCENT_RED
	if barrage_info != null:
		var cd_text: String = "READY" if mission.barrage_cooldown <= 0.0 else "RELOAD %.0fs" % mission.barrage_cooldown
		barrage_info.text = "Barrages: %d/3  |  Battery: %s" % [mission.barrages_called, cd_text]
	if barrage_bar != null:
		barrage_bar.ratio = 1.0 - clampf(mission.barrage_cooldown / ShingMunLoader.BARRAGE_COOLDOWN_SEC, 0.0, 1.0)
	if btn_barrage != null:
		btn_barrage.text = "[B] TARGETING..." if _artillery_armed else "[B] BARRAGE"
	if btn_tunnels != null:
		btn_tunnels.text = "[T] Tunnels:%s" % ("ON" if mission.show_tunnels else "OFF")
	if btn_arcs != null:
		btn_arcs.text = "[F] Arcs:%s" % ("ON" if mission.show_firing_arcs else "OFF")
	if btn_light != null:
		btn_light.text = "[L] %s" % mission.get_lighting_label_short()

	_refresh_selected_squad_inspector()
	_update_roster_labels()


func _refresh_selected_squad_inspector() -> void:
	if mission == null:
		return
	var sq: SquadUnit = mission.selected_squad
	if sq == null or not is_instance_valid(sq):
		if squad_name_label != null:
			squad_name_label.text = "No Squad Selected"
		return

	var status_tag: String = "FIELD"
	if sq.posture == SquadUnit.Posture.EVACUATED:
		status_tag = "EVACUATED"
	elif not sq.is_alive():
		status_tag = "KIA"
	elif sq.posture == SquadUnit.Posture.IN_TUNNEL:
		status_tag = "TUNNEL %.0fs" % sq.tunnel_timer
	elif sq.posture == SquadUnit.Posture.GARRISONED and sq.garrisoned_fort != null:
		status_tag = "IN %s" % sq.garrisoned_fort.fortification_id
	elif sq.is_pinned():
		status_tag = "PINNED"
	elif sq.is_suppressed():
		status_tag = "SUPPRESSED"

	if squad_name_label != null:
		squad_name_label.text = "%s  [%s]" % [sq.callsign, status_tag]
	if squad_pips_label != null:
		var pips: String = ""
		for i in sq.max_squad_size:
			pips += "#" if i < sq.alive_models else "."
		squad_pips_label.text = "Men: [%s] %d/%d" % [pips, sq.alive_models, sq.max_squad_size]

	if hp_bar != null:
		hp_bar.ratio = clampf(sq.total_hp / maxf(1.0, sq.max_total_hp), 0.0, 1.0)
	if sup_bar != null:
		sup_bar.ratio = clampf(sq.suppression / maxf(1.0, sq.pin_threshold), 0.0, 1.0)
		sup_bar.add_theme_stylebox_override("fill", _sb_sup_high if sq.is_pinned() else _sb_sup_low)
	if stam_bar != null:
		stam_bar.ratio = clampf(sq.stamina / maxf(1.0, sq.stamina_max), 0.0, 1.0)


func _rebuild_roster_buttons() -> void:
	if roster_box == null or mission == null:
		return
	for c: Node in roster_box.get_children():
		c.queue_free()
	for i in mission.allied_squads.size():
		var sq: SquadUnit = mission.allied_squads[i]
		var btn := Button.new()
		btn.name = "SquadBtn_%d" % i
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.text = "%d:%s" % [i + 1, sq.callsign.get_slice(" ", 0)]
		btn.pressed.connect(_on_roster_button_pressed.bind(i))
		roster_box.add_child(btn)
	_rebuild_contextual_actions()


func _update_roster_labels() -> void:
	if roster_box == null or mission == null:
		return
	var count: int = mini(roster_box.get_child_count(), mission.allied_squads.size())
	for i in count:
		var btn: Button = roster_box.get_child(i) as Button
		var sq: SquadUnit = mission.allied_squads[i]
		if btn == null or not is_instance_valid(sq):
			continue
		var loc_tag: String = "FLD"
		if sq.posture == SquadUnit.Posture.EVACUATED:
			loc_tag = "EVAC"
		elif not sq.is_alive():
			loc_tag = "KIA"
		elif sq.posture == SquadUnit.Posture.IN_TUNNEL:
			loc_tag = "TUN"
		elif sq.posture == SquadUnit.Posture.GARRISONED and sq.garrisoned_fort != null:
			loc_tag = sq.garrisoned_fort.fortification_id
		elif sq.is_pinned():
			loc_tag = "PIN"
		var sel: String = "*" if sq == mission.selected_squad else ""
		btn.text = "%s%d:%s %d/%d %s" % [sel, i + 1, sq.callsign.get_slice(" ", 0), sq.alive_models, sq.max_squad_size, loc_tag]


func _rebuild_contextual_actions() -> void:
	if action_row != null:
		for c: Node in action_row.get_children():
			c.queue_free()
	if tunnel_row != null:
		for c: Node in tunnel_row.get_children():
			c.queue_free()
	if mission == null or mission.selected_squad == null:
		return

	var sq: SquadUnit = mission.selected_squad
	if not is_instance_valid(sq) or not sq.is_alive():
		return

	if action_row != null:
		if sq.posture == SquadUnit.Posture.GARRISONED:
			var btn_exit := Button.new()
			btn_exit.text = "Exit Bunker"
			btn_exit.pressed.connect(func() -> void:
				sq.eject_from_garrison()
				_rebuild_contextual_actions()
			)
			action_row.add_child(btn_exit)
		var btn_evac := Button.new()
		btn_evac.text = "Retreat South"
		btn_evac.pressed.connect(func() -> void:
			var exit_y: float = mission.terrain.get_elevation_at(-25.0, 275.0) if mission.terrain != null else 290.0
			sq.command_move_to(Vector3(-25.0, exit_y, 275.0), true)
			_rebuild_contextual_actions()
		)
		action_row.add_child(btn_evac)

	if tunnel_row != null and sq.posture == SquadUnit.Posture.GARRISONED and sq.garrisoned_fort != null:
		var links: Array = mission.get_connected_tunnels_for(sq.garrisoned_fort.fortification_id)
		for l_item: Variant in links:
			var link: Dictionary = l_item as Dictionary
			var btn := Button.new()
			btn.text = "Tunnel -> %s (%.0fs)" % [String(link["dest_id"]), float(link["transit_time_sec"])]
			btn.pressed.connect(_on_tunnel_button_pressed.bind(String(link["dest_id"])))
			tunnel_row.add_child(btn)


func _on_btn_barrage() -> void:
	if cam != null:
		cam.artillery_targeting = not cam.artillery_targeting
		set_artillery_armed(cam.artillery_targeting)


func _on_btn_repair() -> void:
	if mission != null and mission.selected_squad != null:
		mission.repair_telephone_line(mission.selected_squad)
		_refresh_hud()


func _on_btn_tunnels() -> void:
	if mission != null:
		mission.toggle_tunnels()
		_refresh_hud()


func _on_btn_arcs() -> void:
	if mission != null:
		mission.toggle_firing_arcs()
		_refresh_hud()


func _on_btn_light() -> void:
	if mission != null:
		mission.toggle_lighting()
		_refresh_hud()


func _on_roster_button_pressed(idx: int) -> void:
	if mission != null and idx < mission.allied_squads.size():
		mission.select_squad(mission.allied_squads[idx])


func _on_tunnel_button_pressed(dest_id: String) -> void:
	if mission != null and mission.selected_squad != null:
		mission.order_tunnel_transit(mission.selected_squad, dest_id)
		_rebuild_contextual_actions()


func _on_selection_changed(_squad: SquadUnit) -> void:
	_rebuild_contextual_actions()
	_refresh_hud()


func _on_phone_state_changed(_state_name: String) -> void:
	_refresh_hud()


func _on_event_logged(message: String) -> void:
	_event_lines.append(message)
	if _event_lines.size() > 5:
		_event_lines.remove_at(0)
	if event_log_label != null:
		event_log_label.text = "\n".join(_event_lines)


func _on_mission_ended(outcome: String, summary: String) -> void:
	if outcome_panel != null and outcome_label != null:
		outcome_label.text = "%s\n\n%s" % [outcome.replace("_", " "), summary]
		outcome_panel.visible = true
