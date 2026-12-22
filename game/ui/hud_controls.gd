extends Control

## Responsive native HUD panels. Canvas drawing remains responsible for flight geometry.
var game
var mode := 0
var objective_title: Label
var objective_text: Label
var compass_text: Label
var score_text: Label
var hull_text: Label
var hull_bar: ProgressBar
var speed_text: Label
var minimal_speed_text: Label
var minimal_altitude_text: Label
var minimal_power_text: Label
var minimal_fuel_text: Label
var off_objective_title: Label
var off_objective_text: Label
var altitude_text: Label
var power_text: Label
var fuel_text: Label
var ammo_text: Label
var radar_text: Label
var prompt_text: Label
var wingman_text: Label
var alert_text: Label
var notice_text: Label
var radio_text: Label
var full_group: Control
var minimal_group: Control
var vital_group: Control
var contact_layer: Control
var map_panel: PanelContainer
var map_image: TextureRect
var map_layer: Control
var map_markers: Dictionary = {}
var board_panel: PanelContainer
var board_title: Label
var board_objective: Label
var board_status: Label
var board_metrics: Label
var contact_labels: Dictionary = {}
var debug_panel: PanelContainer
var debug_text: Label
var tuning_panel: PanelContainer
var tuning_text: Label

const WHITE := Color("f9fbfe")
const GOLD := Color("ffb338")
const CYAN := Color("79eede")
const MUTED := Color("b2c4d4")
const RED := Color("ff6659")
const DEEP := Color("071727")

func setup(owner) -> void:
	game = owner
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shared_theme = load("res://ui/skybreak_theme.tres")
	if shared_theme != null:
		theme = shared_theme
	_build()
	refresh_state()

func _build() -> void:
	full_group = Control.new()
	full_group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	full_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(full_group)
	_build_full_group()

	minimal_group = Control.new()
	minimal_group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	minimal_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(minimal_group)
	_build_minimal_group()

	vital_group = Control.new()
	vital_group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vital_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vital_group)
	_build_vital_group()
	_build_overlays()

func _build_full_group() -> void:
	var top := HBoxContainer.new()
	top.anchor_left = 0.018
	top.anchor_right = 0.982
	top.anchor_top = 0.018
	top.anchor_bottom = 0.018
	top.offset_bottom = 118
	top.add_theme_constant_override("separation", 12)
	full_group.add_child(top)
	var objective_card := _card(390, 0)
	objective_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(objective_card)
	var objective_box := _vbox(objective_card, 3)
	objective_title = _text("OBJECTIVE", 15, GOLD)
	objective_box.add_child(objective_title)
	objective_text = _text("", 18, WHITE)
	objective_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_box.add_child(objective_text)

	var compass_card := _card(206, 0)
	compass_card.custom_minimum_size = Vector2(206, 0)
	top.add_child(compass_card)
	var compass_box := _vbox(compass_card, 2)
	compass_box.alignment = BoxContainer.ALIGNMENT_CENTER
	compass_box.add_child(_text("HEADING", 13, MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	compass_text = _text("000°", 31, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	compass_box.add_child(compass_text)

	var status_card := _card(278, 0)
	status_card.custom_minimum_size = Vector2(250, 0)
	top.add_child(status_card)
	var status_box := _vbox(status_card, 6)
	score_text = _text("SCORE  000000", 17, WHITE)
	status_box.add_child(score_text)
	hull_text = _text("HULL  100%", 16, CYAN)
	status_box.add_child(hull_text)
	hull_bar = ProgressBar.new()
	hull_bar.custom_minimum_size.y = 9
	hull_bar.show_percentage = false
	status_box.add_child(hull_bar)

	var sides := HBoxContainer.new()
	sides.anchor_left = 0.018
	sides.anchor_right = 0.982
	sides.anchor_top = 0.5
	sides.anchor_bottom = 0.5
	sides.offset_top = -62
	sides.offset_bottom = 62
	sides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full_group.add_child(sides)
	var left_card := _card(172, 0)
	left_card.custom_minimum_size = Vector2(172, 0)
	sides.add_child(left_card)
	var left_box := _vbox(left_card, 5)
	left_box.alignment = BoxContainer.ALIGNMENT_CENTER
	left_box.add_child(_text("SPEED  /  KT", 14, CYAN, HORIZONTAL_ALIGNMENT_CENTER))
	speed_text = _text("000", 38, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	left_box.add_child(speed_text)
	power_text = _text("PWR  100%", 14, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	left_box.add_child(power_text)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sides.add_child(spacer)
	var right_card := _card(172, 0)
	right_card.custom_minimum_size = Vector2(172, 0)
	sides.add_child(right_card)
	var right_box := _vbox(right_card, 5)
	right_box.alignment = BoxContainer.ALIGNMENT_CENTER
	right_box.add_child(_text("ALTITUDE  /  M", 14, CYAN, HORIZONTAL_ALIGNMENT_CENTER))
	altitude_text = _text("000", 38, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	right_box.add_child(altitude_text)
	fuel_text = _text("FUEL  100%", 14, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	right_box.add_child(fuel_text)

	var bottom := HBoxContainer.new()
	bottom.anchor_left = 0.018
	bottom.anchor_right = 0.982
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_top = -62
	bottom.offset_bottom = -12
	bottom.add_theme_constant_override("separation", 12)
	full_group.add_child(bottom)
	var ammo_card := _card(300, 0)
	bottom.add_child(ammo_card)
	var ammo_box := _vbox(ammo_card, 1)
	ammo_text = _text("GUN  000     MSL  00     FLR  00", 15, WHITE)
	ammo_box.add_child(ammo_text)
	var center_spacer := Control.new()
	center_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(center_spacer)
	var prompt_card := _card(460, 0)
	prompt_card.custom_minimum_size = Vector2(460, 0)
	bottom.add_child(prompt_card)
	prompt_text = _text("R TARGET    F MISSILE    C FLARE    V VIEW    F1 HELP", 14, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	prompt_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt_card.add_child(prompt_text)

func _build_minimal_group() -> void:
	var row := HBoxContainer.new()
	row.anchor_left = 0.018
	row.anchor_right = 0.982
	row.anchor_top = 1.0
	row.anchor_bottom = 1.0
	row.offset_top = -62
	row.offset_bottom = -12
	row.add_theme_constant_override("separation", 10)
	minimal_group.add_child(row)
	var left := _card(224, 0)
	left.custom_minimum_size = Vector2(224, 0)
	row.add_child(left)
	var left_box := _vbox(left, 2)
	left_box.add_child(_text("SPEED  /  KT", 13, CYAN))
	var pair := HBoxContainer.new()
	left_box.add_child(pair)
	minimal_speed_text = _text("000", 26, WHITE)
	pair.add_child(minimal_speed_text)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pair.add_child(fill)
	minimal_altitude_text = _text("ALT  000 M", 17, WHITE)
	pair.add_child(minimal_altitude_text)
	var right := _card(224, 0)
	right.custom_minimum_size = Vector2(224, 0)
	var mid_spacer := Control.new()
	mid_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(mid_spacer)
	row.add_child(right)
	var right_box := _vbox(right, 3)
	minimal_power_text = _text("POWER  100%", 14, GOLD)
	right_box.add_child(minimal_power_text)
	minimal_fuel_text = _text("FUEL  100%", 14, WHITE)
	right_box.add_child(minimal_fuel_text)
	var radar_card := _card(190, 0)
	radar_card.anchor_left = 0.015
	radar_card.anchor_right = 0.015
	radar_card.anchor_top = 0.92
	radar_card.anchor_bottom = 0.92
	full_group.add_child(radar_card)
	radar_text = _text("RADAR  /  3.8 KM", 13, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	radar_card.add_child(radar_text)

func _build_vital_group() -> void:
	var stack := VBoxContainer.new()
	stack.anchor_left = 0.08
	stack.anchor_right = 0.92
	stack.anchor_top = 0.10
	stack.anchor_bottom = 0.10
	stack.add_theme_constant_override("separation", 5)
	vital_group.add_child(stack)
	off_objective_title = _text("CURRENT OBJECTIVE", 15, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	stack.add_child(off_objective_title)
	off_objective_text = _text("", 17, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	off_objective_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(off_objective_text)
	alert_text = _text("", 16, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	alert_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(alert_text)
	wingman_text = _text("", 14, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	stack.add_child(wingman_text)
	notice_text = _text("", 17, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	stack.add_child(notice_text)
	radio_text = _text("", 16, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	radio_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(radio_text)

func _build_overlays() -> void:
	contact_layer = Control.new()
	contact_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	contact_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full_group.add_child(contact_layer)

	map_panel = _card(0, 0)
	map_panel.anchor_left = 0.11
	map_panel.anchor_right = 0.89
	map_panel.anchor_top = 0.10
	map_panel.anchor_bottom = 0.90
	map_panel.z_index = 20
	map_panel.visible = false
	add_child(map_panel)
	var map_box := VBoxContainer.new()
	map_box.add_theme_constant_override("separation", 8)
	map_panel.add_child(map_box)
	map_box.add_child(_text("SECTOR MAP", 25, WHITE))
	map_image = TextureRect.new()
	map_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	map_image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_image.custom_minimum_size = Vector2(240, 180)
	map_box.add_child(map_image)
	map_layer = Control.new()
	map_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_image.add_child(map_layer)
	var legend := _text("NORTHSTAR  /  HOSTILES  /  WINGMEN  /  OBJECTIVES", 15, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	map_box.add_child(legend)
	map_box.add_child(_text("M  CLOSE MAP", 13, MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	board_panel = _card(0, 0)
	board_panel.anchor_left = 0.20
	board_panel.anchor_right = 0.80
	board_panel.anchor_top = 0.18
	board_panel.anchor_bottom = 0.82
	board_panel.z_index = 21
	board_panel.visible = false
	add_child(board_panel)
	var board_box := VBoxContainer.new()
	board_box.add_theme_constant_override("separation", 10)
	board_panel.add_child(board_box)
	board_title = _text("MISSION BOARD", 27, WHITE)
	board_box.add_child(board_title)
	board_objective = _text("", 18, GOLD)
	board_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	board_box.add_child(board_objective)
	board_status = _text("", 16, CYAN)
	board_box.add_child(board_status)
	board_metrics = _text("", 16, WHITE)
	board_box.add_child(board_metrics)
	var close_hint := _text("TAB CLOSE   /   M MAP", 14, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	board_box.add_child(close_hint)

	debug_panel = _card(390, 0)
	debug_panel.anchor_left = 0.02
	debug_panel.anchor_right = 0.02
	debug_panel.anchor_top = 0.18
	debug_panel.anchor_bottom = 0.18
	debug_panel.visible = false
	debug_panel.z_index = 30
	add_child(debug_panel)
	debug_text = _text("", 14, CYAN)
	debug_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	debug_panel.add_child(debug_text)

	tuning_panel = _card(410, 0)
	tuning_panel.anchor_left = 0.70
	tuning_panel.anchor_right = 0.70
	tuning_panel.anchor_top = 0.18
	tuning_panel.anchor_bottom = 0.18
	tuning_panel.visible = false
	tuning_panel.z_index = 31
	add_child(tuning_panel)
	tuning_text = _text("", 14, WHITE)
	tuning_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tuning_panel.add_child(tuning_text)

func _card(width: float, height: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(width, height)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.012, 0.037, 0.061, 0.86)
	style.border_color = Color(0.40, 0.72, 0.78, 0.40)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	return panel

func _vbox(parent: Control, separation: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	parent.add_child(box)
	return box

func _text(value: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func set_chart(texture: Texture2D) -> void:
	if map_image != null:
		map_image.texture = texture

func refresh_state() -> void:
	if game == null: return
	visible = game.state == "playing"
	mode = clampi(int(game.settings.get("hud_mode", 0)), 0, 2)
	full_group.visible = mode == 0
	minimal_group.visible = mode == 1
	map_panel.visible = visible and game.hud.map_open
	board_panel.visible = visible and game.hud.board_open
	_update_text()
	_update_contacts()
	_update_map()
	_update_board()
	_update_debug_panels()

func _update_text() -> void:
	var flight = game.flight
	var mission = game.mission
	var combat = game.combat
	objective_title.text = "%s  /  %s" % [mission.info().kind.to_upper(), mission.annotate()]
	objective_text.text = mission.objective
	off_objective_title.text = "%s  /  %s" % [mission.info().kind.to_upper(), mission.annotate()]
	off_objective_text.text = mission.objective
	compass_text.text = "%03d°" % posmod(roundi(rad_to_deg(flight.heading)), 360)
	radar_text.text = "RADAR  /  3.8 KM"
	score_text.text = "SCORE  %06d" % combat.score
	var hull_color = RED if flight.hp <= 35 else CYAN
	hull_text.text = "HULL  %03d%%" % roundi(flight.hp)
	hull_text.add_theme_color_override("font_color", hull_color)
	hull_bar.value = clampf(flight.hp, 0, 100)
	speed_text.text = "%03d" % roundi(flight.speed * 1.94384)

	minimal_speed_text.text = "%03d" % roundi(flight.speed * 1.94384)
	altitude_text.text = "%03d" % roundi(flight.pos.y)

	minimal_altitude_text.text = "ALT  %d M" % roundi(flight.pos.y)
	power_text.text = "PWR  %d%%" % roundi(flight.throttle * 100)

	minimal_power_text.text = "POWER  %d%%" % roundi(flight.throttle * 100)
	fuel_text.text = "FUEL  %d%%" % roundi(flight.fuel * 100)

	minimal_fuel_text.text = "FUEL  %d%%" % roundi(flight.fuel * 100)
	ammo_text.text = "GUN  %03d     MSL  %02d     FLR  %02d" % [combat.ammo, combat.missiles, combat.flares]
	var active_prompts = ["R TARGET", "F MISSILE", "C FLARE", "V VIEW", "F1 HELP"]
	if game.panel != null and game.panel.has_method("binding_label") and game.panel.get("s") != null:
		var binding_prefix := "pad" if _active_input_device() == "GAMEPAD" else "key"
		var system_prefix := "syspad" if binding_prefix == "pad" else "syskey"
		active_prompts = [game.panel.binding_label(binding_prefix + "/lock") + " TARGET", game.panel.binding_label(binding_prefix + "/missile") + " MISSILE", game.panel.binding_label(binding_prefix + "/flare") + " FLARE", game.panel.binding_label(system_prefix + "/camera") + " VIEW", game.panel.binding_label(system_prefix + "/help") + " HELP"]
	prompt_text.text = "    ".join(active_prompts)
	wingman_text.text = _wingman_prompt()
	alert_text.text = "\n".join(_alerts())
	alert_text.visible = not alert_text.text.is_empty()
	notice_text.text = game.notice if game.notice_time > 0 else ""
	notice_text.visible = not notice_text.text.is_empty()
	radio_text.text = "RADIO  /  FLIGHT CONTROL\n" + game.sound.subtitle_line if bool(game.settings.get("subtitles", true)) and not game.sound.subtitle_line.is_empty() else ""
	radio_text.visible = not radio_text.text.is_empty()
	wingman_text.visible = not wingman_text.text.is_empty() and mode != 2
	var essentials := alert_text.visible or notice_text.visible or radio_text.visible or wingman_text.visible
	off_objective_title.visible = mode == 2
	off_objective_text.visible = mode == 2
	vital_group.visible = essentials or mode == 2

func _tracking_status() -> String:
	var source = game.input
	if source.status == "tracking": return "TRACKING  /  %s %d%%" % [source.packet.gesture.to_upper(), roundi(source.packet.confidence * 100)]
	if source.status == "calibrating": return "CALIBRATING  /  %02d%%" % int(source.packet.cal * 100)
	return "INPUT  /  " + source.status.to_upper().replace("_", " ")

func _active_input_device() -> String:
	if game.panel == null:
		return "KEYBOARD"
	var screens = game.panel.get("control_screens")
	if screens != null:
		return str(screens.get("input_device"))
	return "KEYBOARD"

func _wingman_prompt() -> String:
	if not game.squad.has_wingmen(): return ""
	var system_prefix := "syspad" if _active_input_device() == "GAMEPAD" else "syskey"
	return "WINGMAN  %s   /   %s ATTACK   ·   %s COVER" % [game.squad.wingman_order.to_upper(), game.panel.binding_label(system_prefix + "/wing_attack"), game.panel.binding_label(system_prefix + "/wing_cover")]

func _alerts() -> Array[String]:
	var alerts: Array[String] = []
	var flight = game.flight
	var combat = game.combat
	if combat.incoming: alerts.append("MISSILE INCOMING  /  %s  /  C FLARES" % game.hud.missile_direction())
	if combat.hurt > 0.14: alerts.append("AIRFRAME HIT  /  HULL %d%%" % roundi(flight.hp))
	if not flight.grounded:
		var approach = flight.pos + flight.vel * 1.75
		if approach.y < game.world.height_at(approach.x, approach.z) + 55 and not flight.gear: alerts.append("PULL UP")
		if flight.stall: alerts.append("STALL")
	if flight.fuel < 0.15: alerts.append("LOW FUEL")
	if game.controls.get("assist", false): alerts.append("HAND LOST  /  LEVEL HOLD")
	elif game.input.status == "lost": alerts.append("HAND LOST  /  MANUAL")
	if game.input.status != "offline" and not game.input.packet.get("light", true): alerts.append("LOW LIGHT")
	if combat.locked: alerts.append("WEAPON LOCK  /  " + str(game.squad.target.get("name", "CONTACT")))
	return alerts.slice(0, 4)

func _update_contacts() -> void:
	if mode != 0 or not visible:
		for node in contact_labels.values(): node.visible = false
		return
	var alive := {}
	for unit in game.squad.units:
		if float(unit.get("hp", 0.0)) <= 0: continue
		var key = str(unit.get("id", unit.get("name", "contact")))
		alive[key] = true
		var label: Label = contact_labels.get(key)
		if label == null:
			label = _text("", 13, WHITE)
			contact_layer.add_child(label)
			contact_labels[key] = label
		var unit_pos: Vector3 = unit.get("pos", Vector3.ZERO)
		var distance = game.flight.pos.distance_to(unit_pos)
		label.text = "%s  /  %s  /  %s" % [str(unit.get("name", "CONTACT")).to_upper(), str(unit.get("kind", "UNKNOWN")).to_upper(), ("%.1f KM" % (distance / 1000.0)) if distance >= 1000 else "%d M" % roundi(distance)]
		label.add_theme_color_override("font_color", game.hud.team_color(int(unit.get("team", 0))))
		var point = game.camera.unproject_position(unit_pos)
		label.visible = not game.camera.is_position_behind(unit_pos) and Rect2(Vector2.ZERO, size).has_point(point)
		if label.visible:
			var width = label.get_combined_minimum_size().x
			label.position = Vector2(clampf(point.x - width * 0.5, 8, maxf(8, size.x - width - 8)), clampf(point.y - 52, 8, maxf(8, size.y - 26)))
	for key in contact_labels.keys():
		if not alive.has(key):
			contact_labels[key].queue_free()
			contact_labels.erase(key)

func _update_map() -> void:
	if not map_panel.visible:
		return
	var entries: Array = []
	entries.append(["PLAYER", game.flight.pos, WHITE])
	for unit in game.squad.units:
		if unit.hp > 0: entries.append([unit.name.to_upper(), unit.pos, game.hud.team_color(unit.team)])
	for i in game.mission.markers.size():
		entries.append(["GOAL %02d" % (i + 1), game.mission.markers[i], GOLD])
	var alive := {}
	for entry in entries:
		var key: String = str(entry[0])
		alive[key] = true
		var label: Label = map_markers.get(key)
		if label == null:
			label = _text("", 11, WHITE)
			map_layer.add_child(label)
			map_markers[key] = label
		label.text = "● " + key
		label.add_theme_color_override("font_color", entry[2])
		var world_position: Vector3 = entry[1]
		var normalized := Vector2(0.5 + world_position.x / 18432.0, 0.5 + world_position.z / 18432.0).clamp(Vector2.ZERO, Vector2.ONE)
		var label_size = label.get_combined_minimum_size()
		label.position = Vector2(normalized.x * map_layer.size.x - label_size.x * 0.5, normalized.y * map_layer.size.y - label_size.y * 0.5)
	for key in map_markers.keys():
		if not alive.has(key):
			map_markers[key].queue_free()
			map_markers.erase(key)

func _update_board() -> void:
	var mission = game.mission
	board_title.text = mission.full_name().to_upper() + "  /  MISSION BOARD"
	board_objective.text = mission.objective
	board_status.text = mission.annotate() + "   /   " + mission.result if not mission.result.is_empty() else mission.annotate()
	var flight = game.flight
	board_metrics.text = "HULL  %03d%%      ENGINE  %03d%%      WINGS  %03d%%      BOOST  %03d%%\nSCORE  %06d      DOWNED  %03d      TIME  %02d:%02d" % [roundi(flight.hp), roundi(flight.engine * 100), roundi(flight.wing * 100), roundi(flight.reserve * 100), game.combat.score, game.combat.kills, int(mission.time / 60), int(mission.time) % 60]

func _update_debug_panels() -> void:
	var hud_debug := bool(_hud_value("debug", false))
	var tuning_debug := bool(_hud_value("tuning_debug", false))
	debug_panel.visible = visible and OS.is_debug_build() and hud_debug
	tuning_panel.visible = visible and OS.is_debug_build() and tuning_debug
	if not debug_panel.visible and not tuning_panel.visible:
		return
	var source = game.input
	var packet = source.packet
	var latency := "--" if source.status in ["offline", "disabled", "port busy"] else "%.1f ms" % source.latency
	debug_text.text = "FPS  %d    /    3D  %d%%\nCAPTURE TO PHYSICS   %s\nTRACKER   %s\nROLL %+0.2f   PITCH %+0.2f   YAW %+0.2f\nTHROTTLE %+.2f  /  SEQ %d\nAOA %.1f DEG  /  ENGINE %d%%" % [Engine.get_frames_per_second(), game.settings.scale * 100, latency, source.status.to_upper(), packet.get("roll", 0), packet.get("pitch", 0), packet.get("yaw", 0), packet.get("throttle", 0), packet.get("seq", 0), rad_to_deg(game.flight.aoa), game.flight.engine * 100]
	if tuning_panel.visible:
		var flight = game.flight
		var labels := ["ROLL RATE", "PITCH RATE", "YAW RATE", "STALL SPEED", "%s G LIMIT" % [ ["ARCADE", "NORMAL", "REALISTIC"][flight.level] ]]
		var values := ["%.2f rad/s" % flight.cfg.roll_rate, "%.2f rad/s" % flight.cfg.pitch_rate, "%.2f rad/s" % flight.cfg.yaw_rate, "%.0f m/s" % flight.cfg.stall_speed, "%.2f g" % flight.cfg.g_limits[flight.level]]
		var rows: Array[String] = ["DEBUG TUNING  /  F4 CLOSE"]
		for index in labels.size():
			rows.append(("> " if index == int(_hud_value("tuning_cursor", 0)) else "  " ) + labels[index] + "    " + values[index])
		rows.append("UP / DOWN SELECT     LEFT / RIGHT ADJUST")
		tuning_text.text = "\n".join(rows)

func _hud_value(key: String, fallback):
	if game == null or game.hud == null:
		return fallback
	if game.hud is Dictionary:
		return game.hud.get(key, fallback)
	var value = game.hud.get(key)
	return fallback if value == null else value
