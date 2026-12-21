extends SceneTree

var game
var checks=0
var failures=0

func _initialize(): run.call_deferred()

func check(value,label):
	checks+=1
	if not value:
		failures+=1
		printerr("FAIL ",label)

func send_key(code):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=true
	game._input(event)

func send_pad(button_id):
	var event=InputEventJoypadButton.new()
	event.button_index=button_id
	event.pressed=true
	game._input(event)

func run():
	game=load("res://main.tscn").instantiate()
	game.testing=true
	game.settings.master=0.0
	root.add_child(game)
	await process_frame
	game.start(0)
	var wingman={}
	for unit in game.squad.units:
		if unit.team==1 and unit.role=="fighter": wingman=unit
	check(not wingman.is_empty() and game.squad.has_wingmen(),"Campaign mission with Kite exposes a commandable wingman")
	check(wingman.get("command","")=="attack","Wingman starts in the default attack order")
	send_key(KEY_F6)
	check(game.squad.wingman_order=="cover" and wingman.command=="cover","Keyboard changes the wingman order to cover")
	send_pad(JOY_BUTTON_LEFT_STICK)
	check(game.squad.wingman_order=="attack" and wingman.command=="attack","Gamepad changes the wingman order back to attack")
	game.start(1)
	check(not game.squad.has_wingmen(),"Mission without an active wingman reports no available wingman")
	send_key(KEY_F6)
	check(game.squad.wingman_order=="attack" and game.notice=="No wingman available","Order request without a wingman is safe and reported")
	print("Wingman command checks complete, checks = ",checks,", failures = ",failures)
	game.squad.reset()
	game.queue_free()
	for _i in 5: await process_frame
	quit(failures)
