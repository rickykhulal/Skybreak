extends Node3D

var tuning=JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
var settings=tuning.defaults.duplicate(true)
var input=preload("res://core/input.gd").new()
var flight=preload("res://core/flight.gd").new()
var fleet=preload("res://art/fleet.gd").new()
var world=preload("res://world/islands.gd").new()
var squad=preload("res://core/squad.gd").new()
var combat=preload("res://core/combat.gd").new()
var effects=preload("res://core/effects.gd").new()
var mission=preload("res://core/mission.gd").new()
var pilot=preload("res://core/profile.gd").new()
var sound=preload("res://core/sound.gd").new()
var graphics=preload("res://core/graphics.gd").new()
var hud=preload("res://ui/hud.gd").new()
var panel=preload("res://ui/panel.gd").new()
var player
var camera=Camera3D.new()
var state="menu"
var elapsed=0.
var camera_mode=0
var orbit=Vector3(.44,.27,34.)
var controls={}
var slice=0
var death=0.
var notice=""
var notice_time=0.
var clock=0.
var testing=false
var cam_bank=0.
var closing=false

func _notification(what):
	if what==NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree(): shutdown()

func shutdown(exit_code=0):
	if closing: return
	closing=true
	set_process(false)
	set_physics_process(false)
	for track in sound.players.values(): track.stop()
	# Let the audio mix thread release its playback references before teardown.
	await get_tree().create_timer(.18).timeout
	get_tree().quit(exit_code)

func _ready():
	get_tree().auto_accept_quit=false
	for arg in OS.get_cmdline_user_args():
		if arg=="--self-test":
			testing=true
			settings.master=0.0
			export_check.call_deferred()
		if arg.begins_with("--slice="): slice=int(arg.get_slice("=",1))
	if not testing:
		load_settings()
		pilot.load_profile()
	flight.cfg=tuning.flight
	flight.reset()
	input.setup(settings,tuning.input)
	add_child(world)
	world.period=tuning.world.day_seconds
	world.setup(settings)
	camera.near=.24
	camera.far=30000
	add_child(camera)
	camera.current=true
	for node in [squad,effects,combat,sound]:
		add_child(node)
		node.setup(self)
	mission.setup(self)
	graphics.setup(self)
	for layer in [hud,panel]:
		add_child(layer)
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
		layer.setup(self)
	home()
	if slice>0: start(7 if slice==3 else 6)
	print("Skybreak ready | ",Engine.get_version_info().string," | ",RenderingServer.get_video_adapter_name())

func export_check():
	# Also works in a release executable with no editor or source files nearby.
	for i in 36: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://export-menu.png")
	panel.activate("campaign")
	panel.activate("brief/0")
	panel.activate("fly")
	for i in 90: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://export-flight.png")
	pause_game()
	resume_game()
	if state=="playing" and mission.id==0 and elapsed>0.1 and flight.pos.is_finite():
		print("Skybreak self-test PASS | ",elapsed," simulation seconds")
	else:
		push_error("Skybreak self-test failed")
	shutdown()

func load_settings():
	if not FileAccess.file_exists("user://settings.json"): return
	var disk=JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
	if typeof(disk)!=TYPE_DICTIONARY: return
	for key in settings:
		var x=disk.get(key)
		if typeof(settings[key])==TYPE_BOOL:
			if typeof(x)==TYPE_BOOL: settings[key]=x
		elif typeof(x) in [TYPE_INT,TYPE_FLOAT] and is_finite(x): settings[key]=x
	for key in ["quality","weather","time","difficulty"]:
		settings[key]=clampi(int(settings[key]),0,{"quality":3,"weather":4,"time":4,"difficulty":2}[key])
	settings.fps=clampi(settings.fps,30,240)
	for field in panel.SLIDERS:
		var limits=panel.SLIDERS[field]
		settings[field]=clampf(settings[field],limits[0],limits[1])
	settings.preview_x=clampf(settings.preview_x,8,1370)
	settings.preview_y=clampf(settings.preview_y,8,709)

func save_settings():
	if testing: return
	var file=FileAccess.open("user://settings.json",FileAccess.WRITE)
	if file: file.store_string(JSON.stringify(settings,"  "))

func calibrate():
	input.calibrate()
	notify("Hold a neutral hand steady for 3 seconds" if input.status!="offline" else "Start the camera tracker first")

func notify(message):
	notice=str(message)
	notice_time=2.35

func fit_player():
	if is_instance_valid(player): player.queue_free()
	player=fleet.make(pilot.data.selected,1)
	add_child(player)
	pilot.fit(flight)

func start(id):
	state="playing"
	elapsed=0.
	death=0.
	cam_bank=0.
	camera_mode=0
	controls={}
	notice_time=0.
	input.use_missile=false
	squad.reset()
	combat.reset()
	effects.reset()
	flight.reset()
	flight.level=int(settings.difficulty)
	fit_player()
	world.set_slice(slice==1)
	mission.begin(id)
	if slice==2: squad.spawn("Wasp",0,flight.pos+Vector3.FORWARD*730).role="drone"
	player.transform=Transform3D(flight.basis,flight.pos)
	hud.reset()
	panel.show_page("")
	update_camera(0.)
	print("Departure ",id," / ",pilot.data.selected)

func finish(won,reason):
	if state!="playing" and not (state=="pause" and mission.id in [6,7]): return
	state="result"
	notice_time=0.
	mission.won=won
	mission.result=reason
	mission.score=combat.score
	if not testing and slice==0: pilot.reward(won,mission.id,mission.score)
	sound.play_event("win" if won else "fail")
	hud.reset()
	panel.show_page("result")
	print("Return ",reason," / ",mission.score)

func home():
	state="menu"
	notice_time=0.
	squad.reset()
	combat.reset()
	effects.reset()
	flight.reset()
	fit_player()
	world.set_slice(false)
	camera_mode=0
	hud.reset()
	panel.show_page("home")
	update_camera(0.)

func pause_game():
	if state=="playing" and death==0:
		state="pause"
		notice_time=0.
		hud.reset()
		panel.show_page("pause")

func resume_game():
	if state=="pause":
		state="playing"
		flight.level=int(settings.difficulty)
		panel.show_page("")

func _input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_F11:
			var full=DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
			return
		if event.keycode==KEY_F1:
			if state=="playing": pause_game()
			panel.toggle_help()
			return
		if event.keycode==KEY_F3: hud.debug=not hud.debug
		if event.keycode==KEY_P:
			if state=="pause": resume_game()
			else: pause_game()
			return
	if state!="playing":
		panel.handle(event)
		return
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index==JOY_BUTTON_START: pause_game()
		if event.button_index==JOY_BUTTON_BACK: camera_mode=(camera_mode+1)%4
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				if hud.map_open or hud.board_open: hud.reset()
				else: pause_game()
			KEY_M: hud.map_open=not hud.map_open; hud.board_open=false
			KEY_TAB: hud.board_open=not hud.board_open; hud.map_open=false
			KEY_V:
				camera_mode=(camera_mode+1)%4
				notify(["Chase","Cockpit","Cinematic","Free orbit   /   Right drag + wheel"][camera_mode])
			KEY_J: calibrate()
			KEY_I: settings.preview=not settings.preview; save_settings()
	if hud.handle(event): return
	if camera_mode==3:
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			orbit.x-=event.relative.x*.008
			orbit.y=clampf(orbit.y+event.relative.y*.008,-1.3,1.3)
		if event is InputEventMouseButton and event.pressed:
			if event.button_index==MOUSE_BUTTON_WHEEL_UP: orbit.z=maxf(12,orbit.z-3)
			if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: orbit.z=minf(145,orbit.z+3)

func _physics_process(dt):
	controls=input.poll()
	if state!="playing": return
	if death>0:
		death-=dt
		effects.tick(dt)
		if death<=0: finish(false,"Aircraft lost on impact" if flight.crashed else "Airframe integrity lost")
		return
	elapsed+=dt
	flight.step(dt,controls,world.height_at(flight.pos.x,flight.pos.z))
	player.transform=Transform3D(flight.basis,flight.pos)
	fleet.animate(player,dt,controls,flight.gear_pos,flight.throttle)
	squad.tick(dt)
	if mission.id==1 and Input.is_physical_key_pressed(KEY_H): combat.drop()
	combat.tick(dt)
	effects.tick(dt)
	if flight.hp<=0 or flight.crashed:
		death=1.35
		player.visible=false
		effects.explode(flight.pos)
		return
	mission.tick(dt)

func update_camera(dt):
	if state=="menu":
		# Place the featured airframe against the sunset and keep the left third clear.
		var a=clock*.23
		var center=Vector3(-650,665,1850+120*sin(a*.3))
		var view=Vector3(.12,-.165,-1).normalized()
		camera.fov=39
		camera.position=center-view*23.0
		camera.look_at(center,Vector3.UP)
		var p=center+camera.basis.x*5.46+Vector3.UP*(.26*sin(a)-.2)
		player.transform=Transform3D(Basis(Vector3.UP,2.17+.068*sin(a))*Basis(Vector3.RIGHT,-.082)*Basis(Vector3.BACK,.37+.046*cos(a)),p)
		fleet.animate(player,dt,{},0.,.7)
		return
	if state!="playing" or death>0: return
	var f=flight
	var t=f.pos
	var b=f.basis
	var desired_bank=sin(f.roll)*.53
	cam_bank=lerp_angle(cam_bank,desired_bank,1.-exp(-8.*dt))
	var up=(Basis(Vector3.UP,-f.heading)*Basis(Vector3.RIGHT,f.pitch)*Basis(Vector3.BACK,-cam_bank)).y
	player.visible=camera_mode!=1
	match camera_mode:
		0:
			camera.fov=63.+(6. if f.boost else 0.)
			camera.position=t+b.z*23.5+up*6.8
			camera.look_at(t-b.z*120.-up*1.9,up)
		1:
			camera.fov=78.
			camera.transform=Transform3D(b,t+b*player.get_meta("cockpit",Vector3.ZERO))
		2:
			camera.fov=46.
			camera.position=t+Vector3(sin(elapsed*.31)*30.,9.,cos(elapsed*.31)*30.)
			camera.look_at(t-b.z*1.3,Vector3.UP)
		3:
			camera.fov=57.
			camera.position=t+Vector3.BACK.rotated(Vector3.RIGHT,-orbit.y).rotated(Vector3.UP,orbit.x)*orbit.z
			camera.look_at(t,Vector3.UP)
	camera.position.y=maxf(camera.position.y,world.height_at(camera.position.x,camera.position.z)+1.5)
	if settings.shake: camera.position+=b*Vector3(sin(clock*109),cos(clock*87),0)*(.16*combat.shake+float(f.boost)*.039)

func _process(dt):
	clock+=dt
	notice_time-=dt
	update_camera(dt)
	world.tick(dt,camera)
	graphics.tick(dt)
	sound.tick(dt)
	hud.refresh()
	panel.refresh()
