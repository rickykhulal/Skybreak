extends SceneTree
# Exercise the integrated game without opening a camera or touching the pilot save.
var g
var checks=0
var failed=0
func _initialize(): run.call_deferred()
func verify(ok, description):
	checks+=1
	if not ok:
		failed+=1
		push_error(description)
func key(code):
	var e=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=true
	g._input(e)
func hold(code, pressed):
	var e=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func joy_button(button, pressed=true):
	var e=InputEventJoypadButton.new()
	e.button_index=button
	e.pressed=pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func run():
	g=load("res://main.tscn").instantiate()
	g.testing=true
	g.settings.master=0
	root.add_child(g)
	await process_frame
	verify(g.state=="menu" and g.panel.page=="home","Menu boot")
	var original_missile_button=int(g.settings.bindings.pad_actions.missile)
	g.panel.activate("bind/pad/missile")
	joy_button(JOY_BUTTON_BACK)
	verify(g.panel.binding_target.is_empty(),"Gamepad B cancels an armed gamepad binding")
	verify(int(g.settings.bindings.pad_actions.missile)==original_missile_button,"Cancel leaves gamepad binding unchanged")
	var original_pause_key=int(g.settings.bindings.system_keys.pause)
	g.panel.activate("bind/syskey/pause")
	joy_button(JOY_BUTTON_BACK)
	verify(g.panel.binding_target.is_empty(),"Gamepad B cancels an armed system-key binding")
	verify(int(g.settings.bindings.system_keys.pause)==original_pause_key,"Cancel leaves system binding unchanged")
	g.panel.activate("bind/pad/flare")
	joy_button(JOY_BUTTON_X)
	verify(int(g.settings.bindings.pad_actions.flare)==JOY_BUTTON_X and g.panel.binding_target.is_empty(),"Gamepad binding capture still accepts a button")
	g.settings.bindings.pad_actions.flare=int(g.input.DEFAULT_BINDINGS.pad_actions.flare)
	for id in 9:
		if id<6: g.panel.activate("campaign")
		g.panel.activate("brief/"+str(id))
		verify(g.panel.page=="briefing" and g.panel.choice==id,"Briefing %s"%id)
		g.panel.activate("fly")
		for frame in 60:
			await process_frame
			if g.state=="playing": break
		verify(g.state=="playing" and g.mission.id==id and g.elapsed>0.,"Start %s"%id)
		verify(g.flight.pos.is_finite() and g.player.visible,"Aircraft %s"%id)
		if id==6: verify(g.squad.units.is_empty(),"Empty free flight")
		key(KEY_P)
		var at=g.elapsed
		await physics_frame
		verify(g.state=="pause" and g.elapsed==at,"Pause %s"%id)
		g.panel.activate("resume")
		key(KEY_F1)
		verify(g.state=="pause" and g.panel.page=="help","Help %s"%id)
		key(KEY_F1)
		verify(g.state=="playing","Close help %s"%id)
		key(KEY_M)
		verify(g.hud.map_open,"Map")
		key(KEY_TAB)
		verify(g.hud.board_open and not g.hud.map_open,"Score")
		key(KEY_ESCAPE)
		verify(not g.hud.board_open and g.state=="playing","Overlay close")
		for k in [1,2,3,0]:
			key(KEY_V)
			g.update_camera(.017)
			verify(g.camera_mode==k and g.player.visible==(k!=1) and g.camera.transform.is_finite(),"View %s"%k)
		if id in [6,7]:
			key(KEY_P)
			g.panel.activate("end")
			verify(g.mission.won and g.state=="result","End flight from pause")
		else: g.finish(id%2==0,"Test return")
		verify(g.panel.page=="result","Result")
		g.panel.activate("again")
		verify(g.elapsed==0 and g.mission.id==id and g.flight.hp==100,"Restart")
		g.panel.activate("home")
		verify(g.state=="menu" and g.squad.units.is_empty(),"Home cleanup")
	g.start(6)
	key(KEY_F3)
	verify(g.hud.debug,"Telemetry")
	var time=Time.get_unix_time_from_system()*1000.
	var p={"v":1,"seq":1,"t_ms":time,"cal":1,"status":"tracking","gesture":"tilt","confidence":1.,"actions":["gear"],"roll":-.5,"pitch":.35,"yaw":.25,"throttle":.5}
	g.input.accept(p,time,Time.get_ticks_msec())
	hold(KEY_D,true)
	hold(KEY_CTRL,true)
	var c=g.input.poll()
	verify(c.roll==1. and c.throttle==-1. and c.yaw==.25 and c.gear,"Keys override two axes while tracking")
	hold(KEY_D,false)
	hold(KEY_CTRL,false)
	c=g.input.poll()
	verify(c.roll==-.5 and c.throttle==.5 and not c.gear,"Releasing keys restores gesture axes without repeating an edge")
	var bad=p.duplicate(true)
	bad.t_ms=time-5000
	bad.actions=["gun"]
	g.input.accept(bad,time,Time.get_ticks_msec())
	verify(not g.input.poll().gun,"Discard expired input")
	g.input.last_received=-1000
	g.input.last_good=0
	verify(g.input.poll().roll==0.,"No stale steering")
	for quality in 4:
		g.graphics.preset(quality)
		for sky in 5:
			for weather in 5:
				g.settings.time=sky
				g.settings.weather=weather
				g.graphics.apply()
				var phase=g.world.phase
				g.world.tick(.27,g.camera)
				verify(g.world.weather==weather and g.world.sun.transform.is_finite() and ((g.world.phase!=phase)==(sky==4)),"Sky combination")
				if DisplayServer.get_name()!="headless": await process_frame
	print("Smoke checks ",checks," failures ",failed)
	g.shutdown(1 if failed>0 else 0)
