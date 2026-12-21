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
	check(g.state=="result" and g.mission.won and g.mission.stage==17,"Flight School completion")
	check(g.combat.score>=425,"Exercise score")
	print("Flight School ",g.mission.stage,"/17 | ",g.combat.score," points | failures ",failures)
	if times.size()>20:
		times.sort()
		print("Training frames, including key waits ",times.size()," median ms ",times[times.size()/2]," p95 ms ",times[int(.95*times.size())])
	g.shutdown(1 if failures else 0)
