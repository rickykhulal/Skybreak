extends SceneTree
func _initialize(): measure.call_deferred()
func measure():
	var g=load("res://main.tscn").instantiate()
	g.testing=true
	g.settings.master=0
	root.add_child(g)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	g.start(0)
	for quality in [2,1,0,3]:
		g.graphics.preset(quality)
		g.graphics.apply()
		Engine.max_fps=0
		g.start(0)
		for i in 180: await process_frame
		var duration=[]
		var stamp=Time.get_ticks_usec()
		var start=stamp
		for i in 300:
			await process_frame
			var now=Time.get_ticks_usec()
			duration.append((now-stamp)*.001)
			stamp=now
		duration.sort()
		print("Preset ",quality," scale ",g.settings.scale," viewport ",root.size," frames 300 fps ",snappedf(300e6/(stamp-start),.1)," p50 ms ",duration[150]," p95 ms ",duration[284]," draw calls ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," tris ",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	g.shutdown()
