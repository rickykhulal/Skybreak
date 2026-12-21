extends SceneTree

var checks=0
var failures=0

func check(value,label):
	checks+=1
	if not value:
		failures+=1
		printerr("FAIL ",label)

func _initialize():
	var input=preload("res://core/input.gd").new()
	input.settings={"dead_zone":0.2,"response_curve":2.0}
	input.bindings=input.DEFAULT_BINDINGS.duplicate(true)
	check(input.bindings.pad_axes.pitch==[JOY_AXIS_LEFT_Y,-1.0],"left stick up commands nose up by default")
	check(input.bindings.system_keys.wing_attack==KEY_F5 and input.bindings.system_keys.wing_cover==KEY_F6,"wingman orders have distinct keyboard defaults")
	check(input.bindings.system_pad.wing_attack==JOY_BUTTON_LEFT_STICK and input.bindings.system_pad.wing_cover==JOY_BUTTON_RIGHT_STICK,"wingman orders have distinct gamepad defaults")
	check(is_equal_approx(input.shape_axis(0.1),0.0),"controller axis stays inside the dead zone")
	check(is_equal_approx(input.shape_axis(0.6),0.25),"response curve applies after dead zone")
	check(is_equal_approx(input.shape_axis(-0.6),-0.25),"response curve preserves negative direction")

	var custom={
		"keyboard_axes":{"pitch":[KEY_UP,KEY_DOWN]},
		"keyboard_actions":{"gun":KEY_X},
		"system_keys":{"pause":KEY_O},
		"system_pad":{"camera":JOY_BUTTON_Y},
		"pad_axes":{"roll":[JOY_AXIS_RIGHT_Y,-1.0]}
	}
	input.merge_bindings(custom)
	check(input.bindings.keyboard_axes.pitch==[KEY_UP,KEY_DOWN],"keyboard flight axis rebind")
	check(input.bindings.keyboard_actions.gun==KEY_X,"keyboard action rebind")
	check(input.bindings.system_keys.pause==KEY_O,"system shortcut rebind")
	check(input.bindings.system_pad.camera==JOY_BUTTON_Y,"gamepad system shortcut rebind")
	check(input.bindings.pad_axes.roll==[JOY_AXIS_RIGHT_Y,-1.0],"signed controller axis rebind")

	var key_event=InputEventKey.new()
	key_event.pressed=true
	key_event.physical_keycode=KEY_O
	check(input.matches_system_action("pause",key_event),"configured keyboard shortcut matches event")
	key_event.physical_keycode=KEY_P
	check(not input.matches_system_action("pause",key_event),"old shortcut stops matching after rebind")
	var pad_event=InputEventJoypadButton.new()
	pad_event.pressed=true
	pad_event.button_index=JOY_BUTTON_Y
	check(input.matches_system_action("camera",pad_event),"configured gamepad system shortcut matches event")
	key_event.physical_keycode=KEY_F5
	check(input.matches_system_action("wing_attack",key_event),"wingman attack keyboard shortcut matches")
	pad_event.button_index=JOY_BUTTON_RIGHT_STICK
	check(input.matches_system_action("wing_cover",pad_event),"wingman cover gamepad shortcut matches")

	var saved=JSON.parse_string(JSON.stringify({"bindings":input.bindings})).bindings
	var restored=preload("res://core/input.gd").new()
	restored.settings={}
	restored.bindings=restored.DEFAULT_BINDINGS.duplicate(true)
	restored.merge_bindings(saved)
	check(restored.bindings.system_keys.pause==KEY_O and restored.bindings.system_pad.camera==JOY_BUTTON_Y,"binding schema survives JSON save and reload")
	check(restored.bindings.system_keys.wing_attack==KEY_F5 and restored.bindings.system_pad.wing_cover==JOY_BUTTON_RIGHT_STICK,"wingman order defaults survive JSON save and reload")
	check(restored.bindings.keyboard_axes.pitch==[KEY_UP,KEY_DOWN],"saved axis binding survives JSON reload")
	check(restored.bindings.keyboard_actions.missile==KEY_F,"missing saved fields retain defaults")
	print("Input checks complete, checks = ",checks,", failures = ",failures)
	quit(failures)
