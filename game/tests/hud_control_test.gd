extends SceneTree

const HUD_CONTROLS = preload("res://ui/hud_controls.gd")
const CONTROL_SCREENS = preload("res://ui/control_screens.gd")

class FakeFlight:
	var speed := 190.0
	var pos := Vector3(0, 1200, 0)
	var heading := 0.0
	var hp := 100.0
	var throttle := 0.7
	var fuel := 0.85
	var grounded := true
	var gear := false
	var stall := false
	var vel := Vector3.ZERO
	var engine := 1.0
	var wing := 1.0
	var reserve := 1.0

class FakeMission:
	var markers: Array[Vector3] = []
	var result := ""
	var objective := "Protect the flight and reach the island beacon."
	var time := 12.0
	func info() -> Dictionary: return {"kind": "Escort"}
	func annotate() -> String: return "STAGE 1 / 4"
	func full_name() -> String: return "Glass Harbor"

class FakeCombat:
	var ammo := 240
	var missiles := 4
	var flares := 6
	var score := 450
	var hurt := 0.0
	var incoming := false
	var locked := false
	var lock_progress := 0.0
	var kills := 2

class FakeSquad:
	var units: Array = []
	var target: Dictionary = {}
	var wingman_order := "cover"
	var wingmen := false
	func has_wingmen() -> bool: return wingmen

class FakeInput:
	var status := "offline"
	var packet := {"light": true}
	var preview
	var last_video := 0

class FakeSound:
	var subtitle_line := ""

class FakeWorld:
	func height_at(_x: float, _z: float) -> float: return 0.0

class FakePanel:
	var s := {}
	var control_screens: Control
	var labels := {
		"key/lock": "Q", "key/missile": "M", "key/flare": "Z",
		"syskey/camera": "V", "syskey/help": "F1",
		"syskey/wing_attack": "F5", "syskey/wing_cover": "F6",
		"pad/lock": "X", "pad/missile": "B", "pad/flare": "Y",
		"syspad/camera": "BACK", "syspad/help": "START",
		"syspad/wing_attack": "LS", "syspad/wing_cover": "RS"
	}
	func binding_label(action: String) -> String: return str(labels.get(action, "UNBOUND"))

class FakeGame:
	var state := "playing"
	var settings := {"hud_mode": 0, "subtitles": true, "preview": false, "gestures": false, "colorblind": 0}
	var flight := FakeFlight.new()
	var mission := FakeMission.new()
	var combat := FakeCombat.new()
	var squad := FakeSquad.new()
	var input := FakeInput.new()
	var sound := FakeSound.new()
	var world := FakeWorld.new()
	var controls := {}
	var notice := ""
	var notice_time := 0.0
	var panel := FakePanel.new()
	var hud

var checks := 0
var failures := 0
var viewport: SubViewport
var fake_game: FakeGame
var hud

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func fits(control: Control, viewport_size: Vector2i) -> bool:
	var rect := control.get_global_rect()
	return rect.size.x > 0 and rect.size.y > 0 and rect.position.x >= -1 and rect.position.y >= -1 and rect.end.x <= viewport_size.x + 1 and rect.end.y <= viewport_size.y + 1

func _run() -> void:
	fake_game = FakeGame.new()
	viewport = SubViewport.new()
	viewport.size = Vector2i(1600, 900)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var control_screens := CONTROL_SCREENS.new()
	viewport.add_child(control_screens)
	fake_game.panel.control_screens = control_screens
	hud = HUD_CONTROLS.new()
	viewport.add_child(hud)
	fake_game.hud = {"map_open": false, "board_open": false, "team_color": func(_team: int) -> Color: return Color.WHITE}
	hud.setup(fake_game)
	fake_game.squad.wingmen = true
	control_screens._input(InputEventKey.new())
	hud.refresh_state()
	check(control_screens.input_device == "KEYBOARD", "Keyboard activity is recognized by the shared device tracker")
	check(hud.prompt_text.text == "Q TARGET    M MISSILE    Z FLARE    V VIEW    F1 HELP", "Full HUD uses customized keyboard action bindings")
	check(hud.wingman_text.text == "WINGMAN  COVER   /   F5 ATTACK   ·   F6 COVER", "Wingman prompt uses customized keyboard system bindings")
	var pad_activity := InputEventJoypadButton.new()
	pad_activity.pressed = true
	control_screens._input(pad_activity)
	hud.refresh_state()
	check(control_screens.input_device == "GAMEPAD", "Gamepad activity is recognized by the shared device tracker")
	check(hud.prompt_text.text == "X TARGET    B MISSILE    Y FLARE    BACK VIEW    START HELP", "Full HUD changes to customized gamepad action bindings")
	check(hud.wingman_text.text == "WINGMAN  COVER   /   LS ATTACK   ·   RS COVER", "Wingman prompt changes to customized gamepad system bindings")
	control_screens._input(InputEventKey.new())
	hud.refresh_state()
	check(hud.prompt_text.text == "Q TARGET    M MISSILE    Z FLARE    V VIEW    F1 HELP", "Full HUD returns to keyboard prompts after keyboard activity")
	var sizes: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1600, 1000), Vector2i(2560, 1080), Vector2i(3840, 2160)]
	for viewport_size in sizes:
		viewport.size = viewport_size
		for frame in 2: await process_frame
		check(viewport.size == viewport_size, "HUD viewport applies %s" % viewport_size)
		check(hud.get_rect().size.is_equal_approx(Vector2(viewport_size)), "Native flight HUD fills %s" % viewport_size)
		for mode in 3:
			fake_game.settings.hud_mode = mode
			hud.refresh_state()
			for frame in 2: await process_frame
			check(hud.full_group.visible == (mode == 0), "Full HUD group follows mode %d at %s" % [mode, viewport_size])
			check(hud.minimal_group.visible == (mode == 1), "Minimal HUD group follows mode %d at %s" % [mode, viewport_size])
			check(hud.off_objective_title.visible == (mode == 2), "Objective remains visible in Off mode at %s" % viewport_size)
			check(fits(hud.full_group, viewport_size), "Full HUD group fits %s" % viewport_size)
			check(fits(hud.minimal_group, viewport_size), "Minimal HUD group fits %s" % viewport_size)
			check(fits(hud.vital_group, viewport_size), "Status HUD group fits %s" % viewport_size)
		fake_game.hud.map_open = true
		fake_game.settings.hud_mode = 0
		hud.refresh_state()
		for frame in 2: await process_frame
		check(hud.map_panel.visible, "Sector map is available in Full HUD mode at %s" % viewport_size)
		check(fits(hud.map_panel, viewport_size), "Sector map panel stays in bounds at %s" % viewport_size)
		fake_game.hud.map_open = false
		fake_game.hud.board_open = true
		hud.refresh_state()
		for frame in 2: await process_frame
		check(hud.board_panel.visible, "Mission board is available at %s" % viewport_size)
		check(fits(hud.board_panel, viewport_size), "Mission board stays in bounds at %s" % viewport_size)
		fake_game.hud.board_open = false
	print("HUD Control checks %d failures %d" % [checks, failures])
	hud.free()
	viewport.free()
	await process_frame
	quit(0 if failures == 0 else 1)
