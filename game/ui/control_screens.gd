extends Control

## Native Control replacements for the first menu and flight screen group.
var panel
var game
var current_page := ""
const PAGES := ["splash", "home", "campaign", "briefing", "loadout", "hangar", "loading", "pause", "quit", "result", "settings", "credits", "help", "bindings", "bindings_keyboard", "bindings_gamepad", "bindings_system"]
const GOLD := Color("ffb338")
const CYAN := Color("79eede")
const WHITE := Color("f9fbfe")
const MUTED := Color("b2c4d4")
var ui_scale := 1.0
var input_device := "KEYBOARD"
var prompt_label: Label

func setup(owner) -> void:
	panel = owner
	game = owner.game
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	if ResourceLoader.exists("res://ui/skybreak_theme.tres"):
		theme = load("res://ui/skybreak_theme.tres")
	sync()
	_apply_ui_scale()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_apply_ui_scale()

func _apply_ui_scale() -> void:
	if game == null:
		return
	ui_scale = clampf(float(game.settings.get("ui_scale", 1.0)), 0.8, 1.3)
	# Scale theme metrics and layout spacing while leaving the full-window scrim
	# in viewport coordinates. Scaling this full-rect node clips content at 1.3x.
	if theme != null:
		if not has_meta("local_theme"):
			theme = theme.duplicate()
			set_meta("local_theme", true)
		theme.default_base_scale = ui_scale
	scale = Vector2.ONE

func owns_page(page: String) -> bool:
	return page in PAGES

func sync() -> void:
	var target = panel.page if owns_page(panel.page) else ""
	if current_page == target:
		return
	current_page = target
	for child in get_children():
		remove_child(child)
		child.queue_free()
	visible = not target.is_empty()
	if target.is_empty():
		return
	_build(target)
	call_deferred("_focus_first_control")

func rebuild() -> void:
	current_page = ""
	sync()

func _build(page: String) -> void:
	var scrim := ColorRect.new()
	scrim.color = Color(0.012, 0.038, 0.071, 0.19 if page == "home" else 0.89)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)
	if page == "home":
		var shade := ColorRect.new()
		shade.color = Color(0.012, 0.038, 0.071, 0.68)
		shade.anchor_right = 0.55
		shade.anchor_bottom = 1.0
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)
	root.add_child(_header())
	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	match page:
		"splash": _splash(body)
		"home": _home(body)
		"campaign": _campaign(body)
		"briefing": _briefing(body)
		"loadout": _loadout(body)
		"hangar": _hangar(body)
		"loading": _loading(body)
		"pause": _modal(body, false)
		"quit": _modal(body, true)
		"result": _result(body)
		"settings": _settings(body)
		"credits": _credits(body)
		"help": _help(body)
		"bindings": _bindings(body, "hub")
		"bindings_keyboard": _bindings(body, "keyboard")
		"bindings_gamepad": _bindings(body, "gamepad")
		"bindings_system": _bindings(body, "system")
	root.add_child(_footer())

func _header() -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 42
	row.add_theme_constant_override("separation", 12)
	var brand := _label("✦  N O R T H S T A R   /   A I R   W I N G", 15, GOLD)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(brand)
	var status := _label("%s   /   %d XP   /   %d CR" % [game.pilot.rank_name().to_upper(), game.pilot.data.xp, game.pilot.data.credits], 14, MUTED)
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(status)
	return row

func _footer() -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 28
	var tracker_text := "●   KEYBOARD  /  GAMEPAD CONTROLS"
	var tracker_color := MUTED
	if bool(game.settings.get("gestures", false)):
		tracker_text = "●   KEYBOARD  +  TRACKER %s" % game.input.status.to_upper()
		tracker_color = CYAN if game.input.status == "tracking" else MUTED
	var tracker := _label(tracker_text, 13, tracker_color)
	tracker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tracker)
	prompt_label = _label(_prompt_text(input_device), 13, MUTED)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(prompt_label)
	return row

func _input(event: InputEvent) -> void:
	var prior := input_device
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		input_device = "MOUSE"
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		input_device = "GAMEPAD"
	elif event is InputEventKey:
		input_device = "KEYBOARD"
	if prior != input_device and is_instance_valid(prompt_label):
		prompt_label.text = _prompt_text(input_device)

func _prompt_text(device: String) -> String:
	if device == "MOUSE":
		return "CLICK SELECT   /   ESC BACK"
	if device == "GAMEPAD":
		return "%s SELECT   /   %s BACK   /   %s PAUSE" % [
			_input_action_label("ui_accept", device, "A"),
			_input_action_label("ui_cancel", device, "B"),
			_system_binding_label("system_pad", "pause", "START")]
	return "%s SELECT   /   %s BACK   /   %s FULLSCREEN" % [
		_input_action_label("ui_accept", device, "ENTER"),
		_input_action_label("ui_cancel", device, "ESC"),
		_system_binding_label("system_keys", "fullscreen", "F11")]

func _input_action_label(action: String, device: String, fallback: String) -> String:
	for event in InputMap.action_get_events(action):
		if device == "KEYBOARD" and event is InputEventKey and event.keycode > 0:
			return OS.get_keycode_string(event.keycode)
		if device == "GAMEPAD" and event is InputEventJoypadButton:
			return panel.pad_button_name(event.button_index)
	return fallback

func _system_binding_label(group: String, slot: String, fallback: String) -> String:
	var bindings: Dictionary = game.settings.get("bindings", {})
	var group_bindings: Dictionary = bindings.get(group, {})
	if not group_bindings.has(slot):
		return fallback
	if group == "system_pad":
		var button_id := int(group_bindings[slot])
		return panel.pad_button_name(button_id) if button_id >= 0 else "Unbound"
	var keycode := int(group_bindings[slot])
	return OS.get_keycode_string(keycode) if keycode > 0 else "Unbound"

func _home(body: Control) -> void:
	var split := HBoxContainer.new()
	split.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	split.add_theme_constant_override("separation", 36)
	body.add_child(split)
	var menu := VBoxContainer.new()
	menu.custom_minimum_size.x = 380
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.alignment = BoxContainer.ALIGNMENT_CENTER
	menu.add_theme_constant_override("separation", 8)
	split.add_child(menu)
	menu.add_child(_label("SKYBREAK", 72, WHITE, true))
	menu.add_child(_label("COMBAT FLIGHT SIMULATOR", 15, GOLD))
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 12
	menu.add_child(spacer)
	var rows := [["Campaign","campaign"],["Dogfight Arena","brief/7"],["Free Flight","brief/6"],["Flight School","brief/8"],["Hangar","hangar"],["Settings","settings"],["Credits","credits"]]
	for i in rows.size():
		var action: String = rows[i][1]
		var button := _button("%02d    %s" % [i + 1, rows[i][0]], i == 0)
		button.pressed.connect(_activate.bind(action))
		menu.add_child(button)
	var exit := _button("EXIT GAME", false)
	exit.pressed.connect(_activate.bind("quit"))
	menu.add_child(exit)
	var hero_panel := PanelContainer.new()
	hero_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hero_style := StyleBoxFlat.new()
	hero_style.bg_color = Color(0.012, 0.025, 0.042, 0.48)
	hero_style.corner_radius_top_left = 6
	hero_style.corner_radius_top_right = 6
	hero_style.corner_radius_bottom_right = 6
	hero_style.corner_radius_bottom_left = 6
	hero_style.content_margin_left = 26.0
	hero_style.content_margin_right = 26.0
	hero_style.content_margin_top = 20.0
	hero_style.content_margin_bottom = 20.0
	hero_panel.add_theme_stylebox_override("panel", hero_style)
	var hero := VBoxContainer.new()
	hero.alignment = BoxContainer.ALIGNMENT_CENTER
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero.add_theme_constant_override("separation", 7)
	hero_panel.add_child(hero)
	split.add_child(hero_panel)
	var eyebrow := _label("ACTIVE AIRCRAFT", 14, WHITE)
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hero.add_child(eyebrow)
	var preview := AircraftPreview.new()
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.custom_minimum_size = Vector2(280, 300)
	preview.game = game
	preview.kind = game.pilot.data.selected
	hero.add_child(preview)
	var airframe := _label(game.pilot.data.selected.to_upper(), 39, WHITE, true)
	airframe.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hero.add_child(airframe)
	var line := _label("The islands are open. Your wing is ready.", 17, MUTED)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hero.add_child(line)

func _campaign(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 8)
	body.add_child(content)
	content.add_child(_label("CAMPAIGN", 48, WHITE, true))
	content.add_child(_label("ARCHIPELAGO   /   SELECT A SORTIE", 15, GOLD))
	var area := HBoxContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_theme_constant_override("separation", 20)
	content.add_child(area)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 380
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	area.add_child(list)
	for i in 6:
		var data = game.mission.DATA[i]
		var cleared: bool = i in game.pilot.data.cleared
		var unlocked: bool = cleared or game.pilot.campaign.is_unlocked(i)
		var state = "CLEARED" if cleared else (data.kind if unlocked else "LOCKED")
		var button := _button("0%d   %s   /   %s" % [i + 1, data.name, state], i == 0)
		button.custom_minimum_size.y = 54
		button.disabled = not unlocked
		if not unlocked:
			button.tooltip_text = "Complete the previous sortie to unlock this flight."
		button.pressed.connect(_activate.bind("brief/" + str(i)))
		list.add_child(button)
	var map := MissionMap.new()
	map.custom_minimum_size = Vector2(300, 230)
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.game = game
	area.add_child(map)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	content.add_child(back)

func _briefing(body: Control) -> void:
	var data = game.mission.DATA[panel.choice]
	var outer := HBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 24)
	body.add_child(outer)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 12)
	outer.add_child(details)
	details.add_child(_label("FLIGHT BRIEFING   /   " + data.kind, 15, GOLD))
	details.add_child(_label(data.name.to_upper(), 50, WHITE, true))
	details.add_child(_body(data.brief, 22))
	details.add_child(_body("OBJECTIVE   /   " + data.objective, 19, CYAN))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(spacer)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	details.add_child(actions)
	var launch := _button("LAUNCH FLIGHT", true)
	launch.pressed.connect(_activate.bind("fly"))
	actions.add_child(launch)
	var loadout := _button("LOADOUT", false)
	loadout.pressed.connect(_activate.bind("loadout"))
	actions.add_child(loadout)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)
	var side := PanelContainer.new()
	side.custom_minimum_size.x = 280
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(side)
	var summary := VBoxContainer.new()
	summary.add_theme_constant_override("separation", 12)
	side.add_child(summary)
	summary.add_child(_label("FLIGHT CONFIGURATION", 15, GOLD))
	summary.add_child(_body("AIRCRAFT   /   " + game.pilot.data.selected.to_upper(), 18))
	summary.add_child(_body("FLIGHT MODEL   /   " + panel.OPTIONS.difficulty[int(game.settings.difficulty)], 18))
	var hangar := _button("CHOOSE AIRCRAFT", false)
	hangar.pressed.connect(_activate.bind("hangar"))
	summary.add_child(hangar)

func _splash(body: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 12)
	center.add_child(stack)
	stack.add_child(_label("SKYBREAK", 72, WHITE, true))
	stack.add_child(_label("NORTHSTAR  /  AIR WING", 16, GOLD))
	stack.add_child(_label("PRESS ANY KEY OR BUTTON", 14, MUTED))
	var proceed := _button("CONTINUE TO MENU", true)
	proceed.pressed.connect(_activate.bind("home"))
	stack.add_child(proceed)

func _loadout(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 10)
	body.add_child(content)
	content.add_child(_label("FLIGHT LOADOUT", 48, WHITE, true))
	content.add_child(_label("AIRFRAME AND SORTIE UPGRADES", 15, GOLD))
	var area := HBoxContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_theme_constant_override("separation", 18)
	content.add_child(area)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 10)
	area.add_child(details)
	details.add_child(_label(game.pilot.data.selected.to_upper(), 36, WHITE, true))
	var model: int = game.pilot.HANGAR.find(game.pilot.data.selected)
	var stats: Array = game.pilot.STATS[maxi(0, model)]
	details.add_child(_body("POWER  %.0f%%     AGILITY  %.0f%%     ARMOR  %.0f%%" % [stats[0] * 100.0, stats[1] * 100.0, stats[2] * 100.0], 18, CYAN))
	details.add_child(_body("Upgrade levels change aircraft performance and carry into the next sortie.", 17, MUTED))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 7)
	area.add_child(right)
	for key in ["speed", "armor", "missiles", "flares"]:
		var level: int = game.pilot.level_of(key)
		var cost: int = game.pilot.price(key)
		var text := "%s   /   LEVEL %d OF 4" % [key.to_upper(), level]
		var purchase := "MAX" if level >= 4 else "%d CR" % cost
		var button := _button(text + "     " + purchase, false)
		button.disabled = level >= 4
		button.pressed.connect(_activate.bind("buy/" + key))
		right.add_child(button)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	var hangar := _button("CHOOSE AIRCRAFT", true)
	hangar.pressed.connect(_activate.bind("hangar"))
	actions.add_child(hangar)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _hangar(body: Control) -> void:
	var outer := HBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 18)
	body.add_child(outer)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 300
	left.add_theme_constant_override("separation", 7)
	outer.add_child(left)
	left.add_child(_label("HANGAR", 42, WHITE, true))
	left.add_child(_label("SELECT AN AIRCRAFT", 15, GOLD))
	for i in game.pilot.HANGAR.size():
		var kind: String = game.pilot.HANGAR[i]
		var owned: bool = kind in game.pilot.data.owned
		var selected: bool = kind == game.pilot.data.selected
		var status := "ACTIVE" if selected else ("OWNED" if owned else "%d CR" % game.pilot.COSTS[i])
		var button := _button(kind + "   /   " + status, selected)
		button.pressed.connect(_activate.bind("buy/" + kind))
		left.add_child(button)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	left.add_child(back)
	var display := VBoxContainer.new()
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	display.add_theme_constant_override("separation", 8)
	outer.add_child(display)
	var aircraft := AircraftPreview.new()
	aircraft.size_flags_vertical = Control.SIZE_EXPAND_FILL
	aircraft.custom_minimum_size = Vector2(240, 250)
	aircraft.game = game
	aircraft.kind = game.pilot.data.selected
	display.add_child(aircraft)
	var title := _label(game.pilot.data.selected.to_upper(), 30, WHITE, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	display.add_child(title)
	var rotate := HBoxContainer.new()
	rotate.add_theme_constant_override("separation", 8)
	display.add_child(rotate)
	var left_turn := _button("ROTATE LEFT", false)
	left_turn.pressed.connect(aircraft.rotate_by.bind(-0.45))
	rotate.add_child(left_turn)
	var right_turn := _button("ROTATE RIGHT", false)
	right_turn.pressed.connect(aircraft.rotate_by.bind(0.45))
	rotate.add_child(right_turn)

func _loading(body: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 10)
	center.add_child(stack)
	stack.add_child(_label("PREPARING SORTIE", 38, WHITE, true))
	stack.add_child(_label("CHECKING AIRFRAME  /  LOADING ARCHIPELAGO", 15, GOLD))
	var cancel := _button("CANCEL", false)
	cancel.pressed.connect(_activate.bind("back"))
	stack.add_child(cancel)

func _credits(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 10)
	body.add_child(content)
	content.add_child(_label("CREDITS", 50, WHITE, true))
	content.add_child(_label("SKYBREAK  /  NORTHSTAR AIR WING", 16, GOLD))
	var summary := _body("Original single-player flight game.", 20, WHITE)
	content.add_child(summary)
	content.add_child(_body("Development assistance: GPT-6.3 Astra xhigh.", 17, MUTED))
	content.add_child(_body("Project-created art and audio are listed in the asset notices.", 16, MUTED))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(spacer)
	var splash := _button("VIEW SPLASH SCREEN", false)
	splash.pressed.connect(_activate.bind("splash"))
	content.add_child(splash)
	var back := _button("BACK", true)
	back.pressed.connect(_activate.bind("back"))
	content.add_child(back)

func _help(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 8)
	body.add_child(content)
	content.add_child(_label("FLIGHT CONTROLS", 44, WHITE, true))
	content.add_child(_label("KEYBOARD AND GAMEPAD BINDINGS", 15, GOLD))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	var controls := [["Pitch down / up","key/pitch_negative","pad/pitch"],["Roll left / right","key/roll_negative","pad/roll"],["Yaw left / right","key/yaw_negative","pad/yaw"],["Throttle down / up","key/throttle_negative","pad/throttle"],["Fire guns","key/gun","pad/gun"],["Launch missile","key/missile","pad/missile"],["Lock target","key/lock","pad/lock"],["Release flares","key/flare","pad/flare"],["Boost","key/boost","pad/boost"],["Landing gear","key/gear","pad/gear"],["Previous / next weapon","key/prev","pad/prev"]]
	for row in controls:
		var line := HBoxContainer.new()
		line.custom_minimum_size.y = 34
		var name := _label(row[0], 16, WHITE)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var key_name := _label(panel.binding_label(row[1]), 15, CYAN)
		key_name.custom_minimum_size.x = 110
		line.add_child(key_name)
		var pad_name := _label(panel.binding_label(row[2]), 15, GOLD)
		pad_name.custom_minimum_size.x = 110
		line.add_child(pad_name)
		rows.add_child(line)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	var keys := _button("KEYBOARD BINDINGS", true)
	keys.pressed.connect(_activate.bind("bindings_keyboard"))
	actions.add_child(keys)
	var pad := _button("GAMEPAD BINDINGS", false)
	pad.pressed.connect(_activate.bind("bindings_gamepad"))
	actions.add_child(pad)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _bindings(body: Control, device: String) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 7)
	body.add_child(content)
	var heading := HBoxContainer.new()
	content.add_child(heading)
	heading.add_child(_label("INPUT BINDINGS", 40, WHITE, true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(spacer)
	for item in [["KEYBOARD","bindings_keyboard"],["GAMEPAD","bindings_gamepad"],["SYSTEM","bindings_system"]]:
		var tab := _button(item[0], (device == "keyboard" and item[1] == "bindings_keyboard") or (device == "gamepad" and item[1] == "bindings_gamepad") or (device == "system" and item[1] == "bindings_system"))
		tab.pressed.connect(_activate.bind(item[1]))
		heading.add_child(tab)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	if device == "hub":
		rows.add_child(_body("Choose a device below. Select a row and press a key or move the required controller control. Escape cancels capture.", 19, MUTED))
		for item in [["Keyboard and mouse","bindings_keyboard"],["Gamepad","bindings_gamepad"],["System shortcuts","bindings_system"]]:
			var button := _button(item[0], item[0] == "Keyboard and mouse")
			button.pressed.connect(_activate.bind(item[1]))
			rows.add_child(button)
	else:
		var labels := {}
		var slots: Array = []
		if device == "keyboard":
			labels = {"pitch_negative":"Pitch down","pitch_positive":"Pitch up","roll_negative":"Roll left","roll_positive":"Roll right","yaw_negative":"Yaw left","yaw_positive":"Yaw right","throttle_negative":"Throttle down","throttle_positive":"Throttle up"}
			for slot in labels: slots.append(["key", slot, labels[slot]])
			for slot in panel.ACTION_SLOTS: slots.append(["key", slot, panel.ACTION_LABELS[slot]])
		elif device == "gamepad":
			for slot in panel.AXIS_SLOTS: slots.append(["pad", slot, panel.AXIS_LABELS[panel.AXIS_SLOTS.find(slot)]])
			for slot in panel.ACTION_SLOTS: slots.append(["pad", slot, panel.ACTION_LABELS[slot]])
		else:
			for slot in panel.SYSTEM_SLOTS: slots.append(["syskey", slot, panel.SYSTEM_LABELS[slot]])
		for entry in slots:
			var prefix: String = entry[0]
			var slot: String = entry[1]
			var line := HBoxContainer.new()
			line.custom_minimum_size.y = 44
			var name := _label(entry[2], 16, WHITE)
			name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(name)
			var target := prefix + "/" + slot
			if device == "system":
				var key_button := _button(panel.binding_label("syskey/" + slot), false)
				key_button.pressed.connect(_activate.bind("bind/syskey/" + slot))
				line.add_child(key_button)
				var pad_button := _button(panel.binding_label("syspad/" + slot), false)
				pad_button.pressed.connect(_activate.bind("bind/syspad/" + slot))
				line.add_child(pad_button)
			else:
				var binding := _button(panel.binding_label(target), false)
				binding.pressed.connect(_activate.bind("bind/" + target))
				line.add_child(binding)
			rows.add_child(line)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	if device != "hub":
		var reset := _button("RESTORE DEFAULTS", false)
		reset.pressed.connect(_activate.bind("reset_system" if device == "system" else ("reset_gamepad" if device == "gamepad" else "reset_keyboard")))
		actions.add_child(reset)
	var back := _button("BACK", true)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _modal(body: Control, quitting: bool) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(420, 300)
	center.add_child(card)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	card.add_child(stack)
	stack.add_child(_label("NORTHSTAR  /  " + ("EXIT FLIGHT" if quitting else "FLIGHT PAUSED"), 15, GOLD))
	stack.add_child(_label("LEAVE THE SKY?" if quitting else "PAUSED", 40, WHITE, true))
	var resume := _button("CANCEL" if quitting else "RESUME FLIGHT", true)
	resume.pressed.connect(_activate.bind("back"))
	stack.add_child(resume)
	if not quitting:
		var settings := _button("SETTINGS", false)
		settings.pressed.connect(_activate.bind("settings"))
		stack.add_child(settings)
	var final := _button("QUIT GAME" if quitting else "MAIN MENU", false)
	final.pressed.connect(_activate.bind("exit" if quitting else "home"))
	stack.add_child(final)

func _result(body: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 330)
	center.add_child(card)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	card.add_child(stack)
	stack.add_child(_label(game.mission.info().kind + "  /  DEBRIEF", 15, GOLD))
	stack.add_child(_label(game.mission.result.to_upper(), 42, WHITE, true))
	stack.add_child(_body("SCORE  %d     /     DESTROYED  %d" % [game.mission.score, game.combat.kills], 19))
	stack.add_child(_body("XP EARNED  %d     /     CREDITS  %d" % [game.pilot.payout[0], game.pilot.payout[1]], 19, CYAN))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	stack.add_child(actions)
	if game.mission.won and game.mission.id < 5:
		var next := _button("NEXT MISSION", true)
		next.pressed.connect(_activate.bind("next"))
		actions.add_child(next)
	var retry := _button("FLY AGAIN", false)
	retry.pressed.connect(_activate.bind("retry"))
	actions.add_child(retry)
	var home := _button("MAIN MENU", false)
	home.pressed.connect(_activate.bind("home"))
	actions.add_child(home)

func _settings(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 8)
	body.add_child(content)
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override("separation", 8)
	content.add_child(heading)
	var title_row := HBoxContainer.new()
	heading.add_child(title_row)
	title_row.add_child(_label("SETTINGS", 42, WHITE, true))
	var title_spacer := Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title_spacer)
	var tab_row := HBoxContainer.new()
	tab_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_theme_constant_override("separation", 8)
	heading.add_child(tab_row)
	var names := ["GRAPHICS", "CONTROLS", "AUDIO", "ACCESSIBILITY"]
	for i in names.size():
		var tab := _button(names[i], i == panel.section)
		tab.custom_minimum_size.x = 0
		tab.add_theme_font_size_override("font_size", 15)
		tab.clip_text = false
		tab.pressed.connect(_select_settings_section.bind(i))
		tab_row.add_child(tab)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var columns := HBoxContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 64)
	scroll.add_child(columns)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 0
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	columns.add_child(left)
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 0
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	columns.add_child(right)
	var fields := _setting_fields(panel.section)
	for i in fields.size():
		var host: VBoxContainer = left if i < int(ceil(float(fields.size()) / 2.0)) else right
		var field: Array = fields[i]
		host.add_child(_setting_row(str(field[0]), str(field[1])))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)
	if panel.section == 1:
		var bindings := _button("CONFIGURE INPUT BINDINGS", true)
		bindings.pressed.connect(_activate.bind("bindings"))
		actions.add_child(bindings)
		var recalibrate := _button("RECALIBRATE HAND INPUT", false)
		recalibrate.pressed.connect(_activate.bind("calibrate"))
		actions.add_child(recalibrate)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _setting_fields(section: int) -> Array:
	match section:
		0: return [["Quality","quality"],["3D upscaler","upscaler"],["Anti-aliasing","antialiasing"],["Render scale","scale"],["Frame cap","fps"],["Time of day","time"],["Weather","weather"],["Sun shadows","shadows"],["Ambient occlusion","ssao"],["Bloom","bloom"],["Motion blur","blur"],["Tone mapping","tonemap"],["Lens flare","lens"],["Film grain","grain"],["Camera shake","shake"]]
		1: return [["Flight model","difficulty"],["Gesture input","gestures"],["Camera preview","preview"],["Mouse aim","mouse_aim"],["Invert pitch","pitch_invert"],["Roll sensitivity","roll"],["Pitch sensitivity","pitch"],["Yaw sensitivity","yaw"],["Controller dead zone","dead_zone"],["Response curve","response_curve"],["Camera FOV","camera_fov"],["Shake strength","shake_strength"],["VSync","vsync"]]
		2: return [["Master volume","master"],["Music volume","music"],["Flight and radio","sfx"]]
		_: return [["UI scale","ui_scale"],["HUD display","hud_mode"],["Subtitles","subtitles"],["Colorblind aid","colorblind"],["Reduce flashing","reduce_flashing"],["Reduce camera shake","shake"]]

func _setting_row(label_text: String, key: String) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 50
	row.add_theme_constant_override("separation", 8)
	var label := _label(label_text, 16, WHITE)
	label.custom_minimum_size.x = 150
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	if key in panel.OPTIONS or key in ["hud_mode", "colorblind"]:
		var option := OptionButton.new()
		option.custom_minimum_size.x = 132
		option.size_flags_horizontal = Control.SIZE_SHRINK_END
		option.focus_mode = Control.FOCUS_ALL
		var values: Array = panel.OPTIONS[key] if key in panel.OPTIONS else (["Full","Minimal","Off"] if key == "hud_mode" else ["Off","Protanopia","Deuteranopia","Tritanopia"])
		for value in values: option.add_item(str(value))
		var selected := int(game.settings[key])
		if key == "fps":
			selected = values.find(selected)
		option.select(maxi(0, selected))
		option.item_selected.connect(_set_option.bind(key))
		row.add_child(option)
	elif key in panel.SLIDERS or key == "ui_scale":
		var slider := HSlider.new()
		var bounds: Array = panel.SLIDERS.get(key, [0.8, 1.3])
		slider.min_value = bounds[0]
		slider.max_value = bounds[1]
		slider.step = 0.01
		slider.value = float(game.settings.get(key, 1.0))
		slider.custom_minimum_size.x = 132
		slider.size_flags_horizontal = Control.SIZE_SHRINK_END
		slider.focus_mode = Control.FOCUS_ALL
		slider.value_changed.connect(_set_slider.bind(key))
		row.add_child(slider)
	else:
		var toggle := OptionButton.new()
		toggle.custom_minimum_size.x = 132
		toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
		toggle.focus_mode = Control.FOCUS_ALL
		toggle.add_item("Off")
		toggle.add_item("On")
		toggle.select(1 if bool(game.settings.get(key, false)) else 0)
		toggle.item_selected.connect(_set_boolean_option.bind(key))
		row.add_child(toggle)
	return row

func _select_settings_section(section: int) -> void:
	panel.section = section
	rebuild()

func _set_option(index: int, key: String) -> void:
	if key == "quality":
		game.graphics.preset(index)
	else:
		var values: Array = panel.OPTIONS[key] if key in panel.OPTIONS else ([0, 1, 2] if key == "hud_mode" else [0, 1, 2, 3])
		game.settings[key] = values[index] if key == "fps" else index
	_apply_setting(key)

func _set_slider(value: float, key: String) -> void:
	game.settings[key] = value
	_apply_setting(key)

func _set_toggle(enabled: bool, key: String) -> void:
	game.settings[key] = enabled
	_apply_setting(key)

func _set_boolean_option(index: int, key: String) -> void:
	game.settings[key] = index == 1
	_apply_setting(key)

func _apply_setting(key: String) -> void:
	game.graphics.apply()
	if key == "vsync":
		game.apply_sync_settings()
	if key == "ui_scale":
		_apply_ui_scale()
	game.save_settings()

func _focus_first_control() -> void:
	if not is_inside_tree() or not visible:
		return
	var pending: Array[Node] = [self]
	while not pending.is_empty():
		var node: Node = pending.pop_front()
		if node is Control and node != self and node.focus_mode != Control.FOCUS_NONE and node.is_visible_in_tree() and not node is Label:
			node.grab_focus()
			return
		for child in node.get_children():
			pending.append(child)

func _label(text: String, font_size: int, color: Color, display := false) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_color_override("font_color", color)
	result.add_theme_font_size_override("font_size", font_size)
	if display:
		result.add_theme_font_override("font", load("res://fonts/Display.ttf"))
	return result

func _body(text: String, font_size: int, color := WHITE) -> Label:
	var result := _label(text, font_size, color)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return result

func _button(text: String, primary: bool) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size.y = 48
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.focus_mode = Control.FOCUS_ALL
	result.add_theme_font_size_override("font_size", 17)
	if primary:
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color("ffb338")
		normal.border_color = Color("ffd27a")
		normal.border_width_left = 1
		normal.border_width_top = 1
		normal.border_width_right = 1
		normal.border_width_bottom = 2
		normal.corner_radius_top_left = 3
		normal.corner_radius_top_right = 3
		normal.corner_radius_bottom_right = 3
		normal.corner_radius_bottom_left = 3
		normal.content_margin_left = 16.0
		normal.content_margin_right = 16.0
		normal.content_margin_top = 8.0
		normal.content_margin_bottom = 8.0
		var hover: StyleBoxFlat = normal.duplicate()
		hover.bg_color = Color("ffd27a")
		var pressed: StyleBoxFlat = normal.duplicate()
		pressed.bg_color = Color("dc8a24")
		var focused := StyleBoxFlat.new()
		focused.bg_color = Color(0, 0, 0, 0)
		focused.border_color = CYAN
		focused.border_width_left = 2
		focused.border_width_top = 2
		focused.border_width_right = 2
		focused.border_width_bottom = 2
		focused.corner_radius_top_left = 4
		focused.corner_radius_top_right = 4
		focused.corner_radius_bottom_right = 4
		focused.corner_radius_bottom_left = 4
		result.add_theme_stylebox_override("normal", normal)
		result.add_theme_stylebox_override("hover", hover)
		result.add_theme_stylebox_override("pressed", pressed)
		result.add_theme_stylebox_override("hover_pressed", pressed)
		result.add_theme_stylebox_override("focus", focused)
		result.add_theme_color_override("font_color", Color("111c27"))
		result.add_theme_color_override("font_hover_color", Color("111c27"))
		result.add_theme_color_override("font_pressed_color", Color("111c27"))
		result.add_theme_color_override("font_focus_color", Color("111c27"))
	return result

func _activate(action: String) -> void:
	panel.activate(action)
	rebuild()

class AircraftPreview extends SubViewportContainer:
	var game
	var kind := "Kestrel"
	var viewport: SubViewport
	var model: Node3D
	var camera: Camera3D
	var drag := false
	var last_mouse := Vector2.ZERO

	func _ready() -> void:
		stretch = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		viewport = SubViewport.new()
		viewport.size = Vector2i(960, 540)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		viewport.transparent_bg = false
		viewport.own_world_3d = true
		add_child(viewport)
		var environment := WorldEnvironment.new()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("101e2b")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.42, 0.49, 0.59)
		env.ambient_light_energy = 0.42
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.glow_enabled = false
		environment.environment = env
		viewport.add_child(environment)
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-38, -32, 0)
		light.light_energy = 0.72
		light.shadow_enabled = true
		viewport.add_child(light)
		camera = Camera3D.new()
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = 42.0
		camera.position = Vector3(0.0, 7.5, 15.0)
		viewport.add_child(camera)
		camera.current = true
		camera.look_at(Vector3(0.0, 0.0, 0.0))
		show_aircraft()

	func show_aircraft() -> void:
		if model != null:
			model.queue_free()
		model = game.fleet.make(kind, 1)
		model.rotation.y = -0.4
		viewport.add_child(model)
		_frame_aircraft()
		queue_redraw()

	func _frame_aircraft() -> void:
		if camera == null or model == null:
			return
		var bounds := AABB()
		var found := false
		for child in model.get_children():
			if child is MeshInstance3D and child.mesh != null:
				var mesh_bounds: AABB = child.mesh.get_aabb()
				for corner in [
					mesh_bounds.position,
					mesh_bounds.position + Vector3(mesh_bounds.size.x, 0.0, 0.0),
					mesh_bounds.position + Vector3(0.0, mesh_bounds.size.y, 0.0),
					mesh_bounds.position + Vector3(0.0, 0.0, mesh_bounds.size.z),
					mesh_bounds.position + Vector3(mesh_bounds.size.x, mesh_bounds.size.y, 0.0),
					mesh_bounds.position + Vector3(mesh_bounds.size.x, 0.0, mesh_bounds.size.z),
					mesh_bounds.position + Vector3(0.0, mesh_bounds.size.y, mesh_bounds.size.z),
					mesh_bounds.position + mesh_bounds.size
				]:
					var point: Vector3 = model.transform * child.transform * corner
					if not found:
						bounds = AABB(point, Vector3.ZERO)
						found = true
					else:
						bounds = bounds.expand(point)
		if not found:
			return
		var target := bounds.position + bounds.size * 0.5
		var vertical_half_tangent := tan(deg_to_rad(camera.fov) * 0.5)
		var aspect := float(viewport.size.x) / maxf(float(viewport.size.y), 1.0)
		var horizontal_half_tangent := vertical_half_tangent * aspect
		var horizontal_span := maxf(bounds.size.x, bounds.size.z)
		var distance := maxf(7.0, horizontal_span * 0.5 / maxf(horizontal_half_tangent, 0.01) * 0.72)
		distance = maxf(distance, bounds.size.y * 0.5 / maxf(vertical_half_tangent, 0.01) * 0.72)
		var view_direction := Vector3(0.0, 0.38, 1.0).normalized()
		camera.position = target + view_direction * distance
		camera.look_at(target, Vector3.UP)

	func rotate_by(amount: float) -> void:
		if model != null:
			model.rotation.y += amount
			_frame_aircraft()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			drag = event.pressed
			last_mouse = event.position
			accept_event()
		elif event is InputEventMouseMotion and drag and model != null:
			model.rotation.y += (event.position.x - last_mouse.x) * 0.012
			last_mouse = event.position
			_frame_aircraft()
			accept_event()

class MissionMap extends Control:
	var game
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.08, 0.12, 0.92), true)
		var center := size * 0.5
		var extent := minf(size.x, size.y)
		for i in 5:
			draw_arc(center, extent * (0.10 + float(i) * 0.065), 0.0, TAU, 72, Color(0.47, 0.8, 0.79, 0.17), 1.0, true)
		var anchors := [Vector2(0.39,0.68),Vector2(0.58,0.55),Vector2(0.69,0.38),Vector2(0.47,0.34),Vector2(0.3,0.47),Vector2(0.57,0.77)]
		var previous := Vector2.ZERO
		for i in anchors.size():
			var point := Vector2(anchors[i].x * size.x, anchors[i].y * size.y)
			if i > 0:
				draw_line(previous, point, Color(0.37, 0.75, 0.8, 0.48), 2.0, true)
			var cleared: bool = i in game.pilot.data.cleared
			draw_circle(point, 7.0, CYAN if cleared else GOLD)
			draw_arc(point, 13.0, 0.0, TAU, 32, WHITE, 1.2, true)
			previous = point
		draw_string(ThemeDB.fallback_font, Vector2(12, size.y - 12), "NORTHSTAR   /   ROUTE MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MUTED)
