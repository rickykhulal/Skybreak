extends SceneTree

var failures = 0
func check(test,label):
	if not test:
		failures += 1
		printerr("FAIL ",label)

func _initialize():
	var f = preload("res://core/flight.gd").new()
	f.cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json")).flight
	var dt = 1.0/60.0
	for level in range(3):
		f.level = level
		f.reset()
		for i in range(600): f.step(dt,{},0)
		check(absf(f.pos.y-420)<0.1 and f.pos.z<0,"trim")
		for i in range(60): f.step(dt,{"roll":0.3,"pitch":1,"yaw":0.6},0)
		check(f.pos.y>420 and f.roll>0 and f.heading>0 and f.vel.x>0,"direction")
		check(f.g<=f.cfg.g_limits[level],"g clamp")
		for i in range(600): f.step(dt,{"assist":true},0)
		check(absf(f.roll)<0.03 and absf(f.pitch)<0.1,"assist")
		f.reset()
		f.speed = 50
		for i in range(12): f.step(dt,{},0)
		check(f.stall and f.vel.y<0,"stall")
		for i in range(180): f.step(dt,{"throttle":1},0)
		check(not f.stall,"recover")
		f.reset()
		f.pos = Vector3(0,19.7,0)
		f.speed = 90
		f.gear = true
		f.gear_pos = 1
		f.step(dt,{},18)
		check(f.grounded and not f.crashed,"landing")
		f.reset()
		f.step(dt,{},421)
		check(f.crashed,"terrain collision")
	print("Flight checks complete, failures = ",failures)
	quit(failures)
