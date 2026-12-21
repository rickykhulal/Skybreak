extends SceneTree
# Send real engine key events through the full training loop. The verifier
# uses a fresh profile in memory and disables live gestures for this run.
var g
var failures=0
func _initialize(): run.call_deferred()
func check(ok, message):
	if not ok:
		failures+=1
		push_error(message)
func send_key(code, pressed):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
func send_mouse_motion(position):
	var event=InputEventMouseMotion.new()
	event.position=position
	event.global_position=position
	g.controls={"roll":0.0,"pitch":0.0}
	g.apply_mouse_aim(event.position)
func run():
	g=load("res://main.tscn").instantiate()
	g.testing=true
	g.settings.master=0
	g.settings.gestures=false
	root.add_child(g)
	g.panel.activate("brief/8")
	g.panel.activate("fly")
	for frame in 60:
		await process_frame
		if g.state=="playing": break
	check(g.state=="playing", "Flight School launch")
	var taps=[KEY_D,KEY_A,KEY_S,KEY_W,KEY_E,KEY_Q,KEY_SHIFT,KEY_CTRL,KEY_B,KEY_G,KEY_SPACE,KEY_R,KEY_F,KEY_C,KEY_BRACKETRIGHT]
	var start=Time.get_ticks_msec()
	var times=[]
	var last=Time.get_ticks_usec()
	var count=0
	var mouse_done=false
	while g.state=="playing" and Time.get_ticks_msec()-start<18000:
		await process_frame
		var stamp=Time.get_ticks_usec()
		if g.elapsed>1.0: times.append((stamp-last)/1000.)
		last=stamp
		if g.mission.stage==count+1 and count<taps.size():
			var code=taps[count]
			send_key(code,true)
			for j in 3: await physics_frame
			send_key(code,false)
			count+=1
			check(g.mission.stage==count+1,"Exercise input "+str(count))
		elif g.mission.stage==16 and count==taps.size() and not mouse_done:
			mouse_done=true
			var size=g.get_viewport().get_visible_rect().size
			g.settings.mouse_aim=true
			send_mouse_motion(size*0.5)
			g.mission.tick(0.0)
			check(g.mission.stage==16 and absf(g.controls.roll)<0.18 and absf(g.controls.pitch)<0.18,"Centered mouse does not complete the lesson")
			g.controls={"roll":0.5,"pitch":-0.25}
			g.apply_mouse_aim(Vector2(20000,20000))
			check(is_equal_approx(g.controls.roll,0.5) and is_equal_approx(g.controls.pitch,-0.25),"Out-of-bounds mouse preserves keyboard axes")
			send_mouse_motion(Vector2(20000,20000))
			g.mission.tick(0.0)
			check(g.mission.stage==16 and absf(g.controls.roll)<0.18 and absf(g.controls.pitch)<0.18,"Out-of-bounds mouse is ignored")
			send_mouse_motion(size*Vector2(0.72,0.40))
			check(g.controls.roll>0.18,"Off-center mouse steers the aircraft")
			g.mission.tick(0.016)
			check(g.mission.stage==17,"Mouse aim exercise input")
	check(g.state=="result" and g.mission.won and g.mission.stage==18,"Flight School completion")
	check(g.combat.score>=425,"Exercise score")
	print("Flight School ",g.mission.stage,"/18 | ",g.combat.score," points | failures ",failures)
	if times.size()>20:
		times.sort()
		print("Training frames, including key waits ",times.size()," median ms ",times[times.size()/2]," p95 ms ",times[int(.95*times.size())])
	g.shutdown(1 if failures else 0)
