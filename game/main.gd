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
const SAVE_STORE = preload("res://core/save_store.gd")
const SETTINGS_VERSION = 2
const AIRFRAME_DAMAGE = preload("res://art/airframe_damage.gd")
var sound=preload("res://core/sound.gd").new()
var graphics=preload("res://core/graphics.gd").new()
var hud=preload("res://ui/hud.gd").new()
var panel=preload("res://ui/panel.gd").new()
var player
var camera=Camera3D.new()
var cockpit_view=preload("res://art/cockpit.gd").new()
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
var camera_velocity=Vector3.ZERO
var camera_spring_pos=Vector3.ZERO
var camera_reset_pending=true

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
	apply_sync_settings()
	add_child(world)
	world.period=tuning.world.day_seconds
	world.setup(settings)
	camera.near=.24
	camera.far=30000
	add_child(camera)
	camera.current=true
	cockpit_view.visible=false
	add_child(cockpit_view)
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
		panel.show_page("splash")
		await capture_export_image("splash")
		home()
		await capture_export_image("menu")
		panel.activate("campaign")
		await capture_export_image("campaign")
		panel.activate("brief/0")
		await capture_export_image("briefing")
		panel.show_page("loadout")
		await capture_export_image("loadout")
		panel.activate("hangar")
		await capture_export_image("hangar", 12)
		panel.show_page("settings")
		for section in 4:
			panel.section=section
			panel.control_screens.rebuild()
			var section_names=["graphics","controls","audio","accessibility"]
			await capture_export_image("settings-"+section_names[section])
		for binding_page in ["bindings_keyboard","bindings_gamepad","bindings_system"]:
			panel.show_page(binding_page)
			await capture_export_image(binding_page.replace("_","-"))
		panel.show_page("help")
		await capture_export_image("help")
		panel.show_page("loading")
		await capture_export_image("loading")
		panel.show_page("credits")
		await capture_export_image("credits")
	panel.activate("campaign")
	panel.activate("brief/0")
	panel.activate("fly")
	for i in 90: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		settings.hud_mode=0
		hud.queue_redraw()
		await capture_export_image("flight-full")
		settings.hud_mode=1
		hud.queue_redraw()
		await capture_export_image("flight-minimal")
		settings.hud_mode=2
		hud.queue_redraw()
		await capture_export_image("flight-off")
		settings.hud_mode=0
		camera_mode=1
		update_camera(0.0)
		for i in 12: await get_tree().process_frame
		await capture_export_image("cockpit")
		camera_mode=0
		update_camera(0.0)
		pause_game()
		await capture_export_image("pause")
		resume_game()
		finish(true,"Export verification")
		await capture_export_image("debrief")
		start(8)
		for i in 36: await get_tree().process_frame
		await capture_export_image("flight-school", 12)
		start(0)
		for i in 36: await get_tree().process_frame
	if state=="playing" and mission.id==0 and elapsed>0.1 and flight.pos.is_finite():
		print("Skybreak self-test PASS | ",elapsed," simulation seconds")
	else:
		push_error("Skybreak self-test failed | state=%s mission=%d elapsed=%.3f finite=%s"%[state,mission.id,elapsed,str(flight.pos.is_finite())])
	shutdown()

func capture_export_image(name: String, settle_frames: int = 3) -> void:
	for i in settle_frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image=get_viewport().get_texture().get_image()
	var size=image.get_size()
	image.save_png("user://export-"+name+"-"+str(size.x)+"x"+str(size.y)+".png")

func load_settings():
	var result = SAVE_STORE.read_json("user://settings.json",SETTINGS_VERSION)
	if not result.found:
		graphics.preset(graphics.detect_first_run_quality())
		if not SAVE_STORE.write_json("user://settings.json",settings,SETTINGS_VERSION):
			push_warning("Could not save detected graphics preset")
		return
	var disk=result.data
	for key in settings:
		var x=disk.get(key)
		if typeof(settings[key])==TYPE_BOOL:
			if typeof(x)==TYPE_BOOL: settings[key]=x
		elif typeof(settings[key])==TYPE_DICTIONARY and typeof(x)==TYPE_DICTIONARY:
			for subkey in settings[key]:
				var sub=x.get(subkey)
				if typeof(sub)==typeof(settings[key][subkey]): settings[key][subkey]=sub
		elif typeof(x) in [TYPE_INT,TYPE_FLOAT] and is_finite(x): settings[key]=x
	for key in ["quality","weather","time","difficulty","upscaler","antialiasing","hud_mode","colorblind"]:
		settings[key]=clampi(int(settings[key]),0,{"quality":3,"weather":4,"time":4,"difficulty":2,"upscaler":2,"antialiasing":2,"hud_mode":2,"colorblind":3}[key])
	settings.fps=clampi(settings.fps,30,240)
	for field in panel.SLIDERS:
		var limits=panel.SLIDERS[field]
		settings[field]=clampf(settings[field],limits[0],limits[1])
	settings.preview_x=clampf(settings.preview_x,8,1370)
	settings.preview_y=clampf(settings.preview_y,8,709)
	settings.dead_zone=clampf(float(settings.dead_zone),0.0,0.4)
	settings.response_curve=clampf(float(settings.response_curve),0.5,2.0)
	settings.camera_fov=clampf(float(settings.camera_fov),55.0,78.0)
	settings.shake_strength=clampf(float(settings.shake_strength),0.0,1.0)
	settings.ui_scale=clampf(float(settings.ui_scale),0.8,1.3)

func save_settings():
	if testing: return
	if not SAVE_STORE.write_json("user://settings.json",settings,SETTINGS_VERSION):
		push_warning("Could not save settings")

func apply_sync_settings():
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.get("vsync",true) else DisplayServer.VSYNC_DISABLED)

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

func start(id, resume_campaign: bool = false):
	if not testing and id in [0,1,2,3,4,5] and not pilot.campaign.is_unlocked(id):
		notify("Campaign checkpoint locked")
		return
	var is_story_sortie = id in [0,1,2,3,4,5] and not testing
	var saved_stage = 0
	var resume_saved_sortie = false
	if is_story_sortie and int(pilot.campaign.state.active_mission) == int(id):
		var has_saved_progress = int(pilot.campaign.state.checkpoint_stage) > 0
		var retrying_failed_sortie = state == "result" and mission.id == id and not mission.won
		resume_saved_sortie = resume_campaign or retrying_failed_sortie or (has_saved_progress and state != "pause")
		if resume_saved_sortie:
			saved_stage = int(pilot.campaign.state.checkpoint_stage)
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
	if is_story_sortie:
		if resume_saved_sortie:
			mission.restore_checkpoint(saved_stage)
		pilot.campaign.begin_sortie(id, resume_saved_sortie)
		pilot.save()
	var initial_up=(Basis(Vector3.UP,-flight.heading)*Basis(Vector3.RIGHT,flight.pitch)).y
	camera_spring_pos=flight.pos+flight.basis.z*23.5+initial_up*6.8
	camera_velocity=Vector3.ZERO
	camera_reset_pending=true
	if slice==2: squad.spawn("Wasp",0,flight.pos+Vector3.FORWARD*730).role="drone"
	player.transform=Transform3D(flight.basis,flight.pos)
	player.reset_physics_interpolation()
	hud.reset()
	panel.show_page("")
	print("Departure ",id," / ",pilot.data.selected)

func retry_sortie() -> void:
	if mission.id in [0,1,2,3,4,5] and not mission.won and int(pilot.campaign.state.active_mission) == mission.id:
		start(mission.id, true)
	else:
		start(mission.id)

func finish(won,reason):
	if state!="playing" and not (state=="pause" and mission.id in [6,7]): return
	state="result"
	notice_time=0.
	mission.won=won
	mission.result=reason
	mission.score=combat.score
	if not testing and slice==0: pilot.reward(won,mission.id,mission.score)
	if mission.id in [0,1,2,3,4,5] and not testing:
		pilot.campaign.finish_sortie(mission.id,won)
		pilot.save()
	sound.play_event("win" if won else "fail")
	hud.reset()
	panel.show_page("result")
	print("Return ",reason," / ",mission.score)

func home():
	state="menu"
	camera_reset_pending=true
	notice_time=0.
	squad.reset()
	combat.reset()
	effects.reset()
	flight.reset()
	fit_player()
	player.reset_physics_interpolation()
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
	# Binding capture gets first refusal so a key being assigned cannot also
	# pause the flight or trigger another global shortcut.
	if panel.binding_target:
		panel.handle(event)
		return
	if input.matches_system_action("fullscreen",event):
		var full=DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	if input.matches_system_action("help",event):
		if state=="playing": pause_game()
		panel.toggle_help()
		return
	if input.matches_system_action("calibrate",event):
		calibrate()
		return
	if input.matches_system_action("preview",event):
		settings.preview=not settings.preview
		save_settings()
		return
	if input.matches_system_action("pause",event):
		if state=="pause": resume_game()
		elif state=="playing": pause_game()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_F4 and hud.tuning_debug:
			hud.tuning_debug=false
			hud.queue_redraw()
			return
		if event.keycode==KEY_F3 and OS.is_debug_build(): hud.debug=not hud.debug
		if event.keycode==KEY_F4 and OS.is_debug_build():
			hud.tuning_debug=not hud.tuning_debug
			hud.queue_redraw()
			return
		if OS.is_debug_build() and hud.tuning_debug and event.keycode in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]:
			if event.keycode==KEY_UP: hud.tuning_cursor=posmod(hud.tuning_cursor-1,5)
			elif event.keycode==KEY_DOWN: hud.tuning_cursor=posmod(hud.tuning_cursor+1,5)
			else: hud.adjust_tuning(1 if event.keycode==KEY_RIGHT else -1)
			hud.queue_redraw()
			return
	if state!="playing":
		panel.handle(event)
		return
	if input.matches_system_action("wing_attack",event):
		notify("Wingman order: Attack" if squad.issue_wingman_order("attack") else "No wingman available")
		return
	if input.matches_system_action("wing_cover",event):
		notify("Wingman order: Cover" if squad.issue_wingman_order("cover") else "No wingman available")
		return
	if input.matches_system_action("camera",event):
		camera_mode=(camera_mode+1)%4
		notify(["Chase","Cockpit","Cinematic","Free orbit   /   Right drag + wheel"][camera_mode])
		return
	if input.matches_system_action("map",event):
		hud.map_open=not hud.map_open; hud.board_open=false
		return
	if input.matches_system_action("board",event):
		hud.board_open=not hud.board_open; hud.map_open=false
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		if hud.map_open or hud.board_open: hud.reset()
		else: pause_game()
		return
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
	if state!="playing":
		update_camera(dt)
		return
	if death>0:
		death-=dt
		effects.tick(dt)
		if death<=0: finish(false,"Aircraft lost on impact" if flight.crashed else "Airframe integrity lost")
		return
	elapsed+=dt
	if settings.get("mouse_aim",false) and input.status!="tracking": apply_mouse_aim()
	flight.step(dt,controls,world.height_at(flight.pos.x,flight.pos.z))
	player.transform=Transform3D(flight.basis,flight.pos)
	fleet.animate(player,dt,controls,flight.gear_pos,flight.throttle)
	squad.tick(dt)
	if mission.id==1 and controls.get("bomb",false): combat.drop()
	combat.tick(dt)
	AIRFRAME_DAMAGE.apply(player,flight.hp/100.0)
	effects.tick(dt)
	if flight.hp<=0 or flight.crashed:
		death=1.35
		player.visible=false
		effects.explode(flight.pos)
		return
	mission.tick(dt)
	var mission_stage = maxi(int(mission.stage), int(mission.wave))
	if not testing and mission.id in [0,1,2,3,4,5] and pilot.campaign.record_stage(mission.id,mission_stage):
		pilot.save()
	update_camera(dt)

func update_camera(dt):
	cockpit_view.visible=state=="playing" and death<=0.0 and camera_mode==1
	if state=="menu":
		# Place the featured airframe against the sunset and keep the left third clear.
		var a=clock*.23
		var center=Vector3(-650,665,1850+120*sin(a*.3))
		var view=Vector3(.12,-.165,-1).normalized()
		camera.fov=39
		camera.position=center-view*23.0
		camera_spring_pos=camera.position
		camera_velocity=Vector3.ZERO
		camera.look_at(center,Vector3.UP)
		var p=center+camera.basis.x*5.46+Vector3.UP*(.26*sin(a)-.2)
		player.transform=Transform3D(Basis(Vector3.UP,2.17+.068*sin(a))*Basis(Vector3.RIGHT,-.082)*Basis(Vector3.BACK,.37+.046*cos(a)),p)
		fleet.animate(player,dt,{},0.,.7)
		reset_camera_interpolation_if_pending()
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
			var desired=t+b.z*23.5+up*6.8
			var look_at=t-b.z*120.-up*1.9+b.x*clampf(f.roll*20.0,-20.0,20.0)
			if dt<=0.0:
				camera_spring_pos=desired
				camera_velocity=Vector3.ZERO
			else:
				var omega=5.5
				var offset=camera_spring_pos-desired
				var spring=camera_velocity+omega*offset
				var decay=exp(-omega*dt)
				camera_spring_pos=desired+(offset+spring*dt)*decay
				camera_velocity=(camera_velocity-omega*spring*dt)*decay
			camera.position=camera_spring_pos
			camera.look_at(look_at,up)
			camera.fov=clampf(float(settings.camera_fov)+clampf((f.speed-190.0)*0.035,0.0,9.0)+(5.0 if f.boost else 0.0),50.0,100.0)
		1:
			camera_velocity=Vector3.ZERO
			camera.fov=clampf(float(settings.camera_fov)+15.0,60.0,105.0)
			camera.transform=Transform3D(b,t+b*player.get_meta("cockpit",Vector3.ZERO))
		2:
			camera_velocity=Vector3.ZERO
			camera.fov=clampf(float(settings.camera_fov)-17.0,40.0,80.0)
			camera.position=t+Vector3(sin(elapsed*.31)*30.,9.,cos(elapsed*.31)*30.)
			camera.look_at(t-b.z*1.3,Vector3.UP)
		3:
			camera_velocity=Vector3.ZERO
			camera.fov=clampf(float(settings.camera_fov)-6.0,45.0,90.0)
			camera.position=t+Vector3.BACK.rotated(Vector3.RIGHT,-orbit.y).rotated(Vector3.UP,orbit.x)*orbit.z
			camera.look_at(t,Vector3.UP)
	if camera_mode!=0: camera_spring_pos=camera.position
	camera_spring_pos.y=maxf(camera_spring_pos.y,world.height_at(camera_spring_pos.x,camera_spring_pos.z)+1.5)
	var shake=1.0 if settings.shake else 0.0
	shake*=float(settings.get("shake_strength",0.8))
	camera.position=camera_spring_pos+b*Vector3(sin(clock*109),cos(clock*87),0)*shake*(.16*combat.shake+float(f.boost)*.039)
	if cockpit_view.visible:
		cockpit_view.global_transform=camera.global_transform
		cockpit_view.update_instruments(f.speed,f.pos.y,f.heading,f.throttle)
	reset_camera_interpolation_if_pending()

func reset_camera_interpolation_if_pending() -> void:
	if not camera_reset_pending: return
	camera.reset_physics_interpolation()
	camera_reset_pending=false

# The optional position lets headless tests exercise the live cursor mapping.
func apply_mouse_aim(mouse_position=null):
	if state!="playing": return
	var size=get_viewport().get_visible_rect().size
	if size.x<1.0 or size.y<1.0: return
	var pointer=get_viewport().get_mouse_position() if mouse_position==null else Vector2(mouse_position)
	if pointer.x<0.0 or pointer.y<0.0 or pointer.x>=size.x or pointer.y>=size.y: return
	var offset=(pointer-size*.5)/(size*.5)
	var target_roll=clampf(offset.x*float(settings.roll),-1.0,1.0)
	var pitch_direction=-1.0 if settings.get("pitch_invert",false) else 1.0
	var target_pitch=clampf(-offset.y*float(settings.pitch)*pitch_direction,-1.0,1.0)
	if absf(controls.get("roll",0.0))<0.001: controls.roll=target_roll
	if absf(controls.get("pitch",0.0))<0.001: controls.pitch=target_pitch

func _process(dt):
	clock+=dt
	notice_time-=dt
	world.tick(dt,camera)
	graphics.tick(dt)
	sound.tick(dt)
	hud.refresh()
	panel.refresh()
