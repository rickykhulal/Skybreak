extends SceneTree

const CONTROL_SCREENS = preload("res://ui/control_screens.gd")
const PANEL_SCRIPT = preload("res://ui/panel.gd")
const MISSION_SCRIPT = preload("res://core/mission.gd")
const INPUT_SCRIPT = preload("res://core/input.gd")

class FakeCampaign extends RefCounted:
	func is_unlocked(mission_id: int) -> bool:
		return mission_id < 2
	func story_link_for(_mission_id: int) -> String:
		return ""

class FakePilot extends RefCounted:
	const HANGAR := ["Kestrel", "Wasp", "Vector", "Talon"]
	const COSTS := [0, 350, 750, 1200]
	const STATS := [[1.0, 1.0, 1.0], [0.97, 1.25, 0.94], [1.18, 1.0, 0.9], [1.0, 1.05, 1.2]]
	var data := {"xp": 80, "credits": 120, "selected": "Kestrel", "cleared": [], "scores": [], "owned": ["Kestrel"], "upgrades": {}}
	var payout := [0, 0]
	var campaign := FakeCampaign.new()
	func rank_name() -> String:
		return "Cadet"
	func level_of(_key: String) -> int:
		return 1
	func price(_key: String) -> int:
		return 25

class FakeMission extends RefCounted:
	var DATA = MISSION_SCRIPT.DATA
	var id := 0
	var won := true
	var result := "Objective complete"
	var score := 250
	func info() -> Dictionary:
		return DATA[id]
	func full_name() -> String:
		return DATA[id].name

class FakeFlight extends RefCounted:
	var hp := 100.0
	var crashed := false

class FakeCombat extends RefCounted:
	var kills := 2

class FakeInput extends RefCounted:
	var status := "offline"

class FakeSound extends RefCounted:
	func play_event(_event: String) -> void:
		pass

class FakeFleet extends RefCounted:
	func make(_kind: String, _team: int) -> Node3D:
		return Node3D.new()

class FakeGame extends Node:
	var settings: Dictionary = {}
	var pilot := FakePilot.new()
	var mission := FakeMission.new()
	var flight := FakeFlight.new()
	var combat := FakeCombat.new()
	var input := FakeInput.new()
	var sound := FakeSound.new()
	var fleet := FakeFleet.new()
	var testing := true
	var state := "menu"
	var retry_count := 0
	func _init() -> void:
		var tuning = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
		settings = tuning.defaults.duplicate(true)
		settings.bindings = INPUT_SCRIPT.DEFAULT_BINDINGS.duplicate(true)
	func retry_sortie() -> void:
		retry_count += 1

var checks := 0
var failures := 0
var game: FakeGame
var panel

func _initialize() -> void:
	_run_and_finish.call_deferred()

func _run_and_finish() -> void:
	await run()
	await process_frame
	quit(0 if failures == 0 else 1)

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func controls_below(node: Node) -> Array[Control]:
	var result: Array[Control] = []
	for child in node.get_children():
		if child is Control:
			result.append(child)
		result.append_array(controls_below(child))
	return result

func is_inside_scroll_container(node: Node, stop_at: Node) -> bool:
	var ancestor := node.get_parent()
	while ancestor != null and ancestor != stop_at:
		if ancestor is ScrollContainer:
			return true
		ancestor = ancestor.get_parent()
	return false

func control_fits_viewport(control: Control, viewport_size: Vector2i) -> bool:
	var rect := control.get_global_rect()
	return rect.size.x > 0.0 and rect.size.y > 0.0 and rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.end.x <= float(viewport_size.x) + 0.5 and rect.end.y <= float(viewport_size.y) + 0.5

func check_page_basics(screens: Control, page: String) -> void:
	check(screens.current_page == page, "Native UI did not build page %s" % page)
	check(screens.theme != null, "Shared UI theme missing on %s" % page)
	var buttons: Array[Button] = []
	var home_preview: SubViewportContainer
	for control in controls_below(screens):
		if control is Button:
			buttons.append(control)
		if page == "home" and control is SubViewportContainer:
			home_preview = control
	check(not buttons.is_empty(), "Page %s has no native Button" % page)
	var focusable := false
	for button in buttons:
		if button.focus_mode != Control.FOCUS_NONE and button.is_visible_in_tree():
			focusable = true
	check(focusable, "Page %s has no keyboard/gamepad focus target" % page)
	if page == "home":
		check(home_preview != null, "Home screen is missing its live aircraft preview")
		if home_preview != null:
			check(home_preview.get("kind") == game.pilot.data.selected, "Home aircraft preview matches the selected airframe")
			check(home_preview.get("viewport") != null, "Home aircraft preview creates its 3D viewport")
			check(home_preview.get("model") != null, "Home aircraft preview creates the selected aircraft model")

func check_page_bounds(screens: Control, page: String, viewport_size: Vector2i) -> void:
	var visible_buttons := 0
	for control in controls_below(screens):
		if control is Button and control.is_visible_in_tree() and not is_inside_scroll_container(control, screens):
			visible_buttons += 1
			check(control_fits_viewport(control, viewport_size), "Button '%s' on %s stays inside %s viewport" % [control.text, page, viewport_size])
	check(visible_buttons > 0, "Page %s has a representative unclipped action at %s" % [page, viewport_size])

func count_locked_missions(screens: Control) -> int:
	var locked_count := 0
	for control in controls_below(screens):
		if control is Button and control.text.contains("LOCKED"):
			locked_count += 1
			check(control.disabled, "Locked campaign mission is presented as disabled")
	return locked_count

func run() -> void:
	game = FakeGame.new()
	root.add_child(game)
	var layout_viewport := SubViewport.new()
	layout_viewport.size = Vector2i(1600, 900)
	layout_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(layout_viewport)
	panel = PANEL_SCRIPT.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_viewport.add_child(panel)
	panel.game = game
	panel.setup(game)
	var screens = panel.control_screens
	var expected_pages: Array[String] = ["splash", "home", "campaign", "briefing", "loadout", "hangar", "loading", "pause", "quit", "result", "settings", "credits", "help", "bindings", "bindings_keyboard", "bindings_gamepad", "bindings_system"]
	for page in expected_pages:
		check(screens.owns_page(page), "Native Control layer does not own %s" % page)
	for page in ["home", "campaign", "briefing", "pause", "quit", "result", "settings", "credits"]:
		panel.show_page(page)
		for i in 2:
			await process_frame
		check_page_basics(screens, page)
	var viewport_sizes: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 1000), Vector2i(2560, 1080), Vector2i(3840, 2160)]
	for viewport_size in viewport_sizes:
		layout_viewport.size = viewport_size
		for i in 2:
			await process_frame
		check(layout_viewport.size == viewport_size, "Offscreen viewport applies requested size %s (got %s)" % [viewport_size, layout_viewport.size])
		check(panel.get_rect().size.is_equal_approx(Vector2(viewport_size)), "UI overlay fills %s root viewport" % viewport_size)
		for page in expected_pages:
			panel.show_page(page)
			for i in 2:
				await process_frame
			check_page_bounds(screens, page, viewport_size)
	game.settings.ui_scale = 1.3
	screens._apply_ui_scale()
	check(is_equal_approx(screens.theme.default_base_scale, 1.3), "UI scale preference did not reach the shared theme")
	check(screens.scale == Vector2.ONE, "UI scaling changed the full-screen overlay transform")
	game.settings.bindings = {"system_keys": {"fullscreen": KEY_F12}, "system_pad": {"pause": 9}}
	var keyboard_prompt: String = screens._prompt_text("KEYBOARD")
	var gamepad_prompt: String = screens._prompt_text("GAMEPAD")
	check(keyboard_prompt.contains("F12 FULLSCREEN"), "Keyboard prompt follows the active fullscreen binding")
	check(gamepad_prompt.contains("LB PAUSE"), "Gamepad prompt follows the active pause binding")
	screens._input(InputEventJoypadButton.new())
	check(screens.input_device == "GAMEPAD", "Gamepad activity changes the visible prompt device")
	screens._input(InputEventMouseMotion.new())
	check(screens.input_device == "MOUSE", "Mouse activity changes the visible prompt device")
	panel.show_page("campaign")
	for i in 2:
		await process_frame
	var locked_count := count_locked_missions(screens)
	check(locked_count == 4, "Campaign list identifies all locked missions")
	panel.activate("retry")
	check(game.retry_count == 1, "Fly Again retry action did not reach the game flow")
	print("UI Control checks %d failures %d" % [checks, failures])
	panel.show_page("")
	var focused_control := layout_viewport.gui_get_focus_owner()
	if focused_control != null:
		focused_control.release_focus()
	focused_control = null
	for i in 2:
		await process_frame
	screens.theme = null
	panel.free()
	game.free()
	layout_viewport.free()
	panel = null
	game = null
	screens = null
	layout_viewport = null
	for i in 3:
		await process_frame
