extends SceneTree
var g
func _initialize(): run.call_deferred()
func snap(tag,frames=16):
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	img.save_png("user://"+tag+".png")
	print(tag,"  ",img.get_size(),"  FPS ",Engine.get_frames_per_second())
func run():
	g=load("res://main.tscn").instantiate()
	g.testing=true
	g.tuning.defaults.master=0
	g.settings.master=0
	root.add_child(g)
	await snap("sky_home",40)
	g.panel.activate("campaign")
	await snap("sky_missions",21)
	g.panel.activate("brief/0")
	await snap("sky_brief",20)
	g.panel.activate("fly")
	await snap("sky_flight",55)
	g.squad.cycle()
	await snap("sky_target",75)
	g.hud.map_open=true
	await snap("sky_map",5)
	g.hud.reset()
	g.pause_game()
	g.panel.activate("settings")
	await snap("sky_settings",20)
	g.panel.activate("section/1")
	await snap("sky_controls")
	g.resume_game()
	g.start(4)
	await snap("sky_gates",36)
	g.start(7)
	g.camera_mode=1
	await snap("sky_cockpit",30)
	g.finish(true,"Sortie ended by pilot")
	await snap("sky_done",21)
	g.home()
	g.panel.activate("help")
	await snap("sky_help",24)
	g.panel.activate("hangar")
	await snap("sky_hangar",24)
	g.shutdown()
