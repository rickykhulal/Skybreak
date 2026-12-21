extends SceneTree

var checks = 0
var failures = 0
func check(test,label):
	checks += 1
	if not test:
		failures += 1
		printerr("FAIL ",label)

func make_flight(level):
	var f = preload("res://core/flight.gd").new()
	f.cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json")).flight
	f.level = level
	f.reset()
	return f

func bank_for(f,dt,frames):
	for i in range(frames): f.step(dt,{"roll":1.0},0)

func _initialize():
	var dt = 1.0/60.0
	for level in range(3):
		var f = make_flight(level)
		for i in range(600): f.step(dt,{},0)
		check(absf(f.pos.y-420)<0.1 and f.pos.z<0,"trim level="+str(level))
		for i in range(60): f.step(dt,{"roll":0.3,"pitch":1,"yaw":0.6},0)
		check(f.pos.y>420 and f.roll>0 and f.heading>0 and f.vel.x>0,"direction level="+str(level))
		check(f.g<=f.cfg.g_limits[level],"g clamp level="+str(level))
		for i in range(600): f.step(dt,{"assist":true},0)
		check(absf(f.roll)<0.03 and absf(f.pitch)<0.1,"assist level="+str(level))
		f.reset()
		f.speed = 50
		for i in range(12): f.step(dt,{},0)
		check(f.stall and f.vel.y<0,"stall entry level="+str(level))
		for i in range(180): f.step(dt,{"throttle":1},0)
		check(not f.stall and f.speed>f.cfg.stall_speed and f.speed<415,"stall recovery speed="+str(snappedf(f.speed,0.1))+" level="+str(level))
		f.reset()
		f.pos = Vector3(0,19.7,0)
		f.speed = 90
		f.gear = true
		f.gear_pos = 1
		f.step(dt,{},18)
		check(f.grounded and not f.crashed and absf(f.pos.y-19.7)<0.01,"safe landing level="+str(level))
		f.reset()
		f.step(dt,{},421)
		check(f.crashed,"terrain collision level="+str(level))

	# Pulling through a bank must not invoke roll auto-leveling.
	for level in [0,1]:
		var f = make_flight(level)
		bank_for(f,dt,25)
		# Let the filtered roll command settle while pitch remains engaged so
		# this assertion isolates auto-leveling from ordinary input momentum.
		for i in range(60): f.step(dt,{"pitch":0.1},0)
		var bank_before_pull = f.roll
		check(bank_before_pull>0.50 and bank_before_pull<0.90,"entry bank radians="+str(snappedf(bank_before_pull,0.01))+" level="+str(level))
		for i in range(60): f.step(dt,{"pitch":0.8},0)
		check(absf(f.roll-bank_before_pull)<0.06 and f.pitch>0.12,"bank preserved while pulling level="+str(level))

	# Normal holds a large bank after release, while a small bank eases to level.
	var normal = make_flight(1)
	bank_for(normal,dt,25)
	for i in range(60): normal.step(dt,{"pitch":0.1},0)
	var large_bank = normal.roll
	for i in range(120): normal.step(dt,{},0)
	check(absf(normal.roll)>deg_to_rad(25.0) and absf(normal.roll-large_bank)<0.10,"large Normal bank held radians="+str(snappedf(normal.roll,0.01)))
	var small = make_flight(1)
	bank_for(small,dt,12)
	var small_bank = absf(small.roll)
	for i in range(120): small.step(dt,{},0)
	check(small_bank>deg_to_rad(5.0) and small_bank<deg_to_rad(25.0),"small Normal bank starts in shallow range radians="+str(snappedf(small_bank,0.01)))
	check(absf(small.roll)<small_bank*0.65 and absf(small.roll)>deg_to_rad(1.0),"small Normal bank eases gradually start="+str(snappedf(small_bank,0.01))+" end="+str(snappedf(absf(small.roll),0.01)))

	# A steady Normal bank produces a stable quarter-turn in the measured window.
	var turn = make_flight(1)
	bank_for(turn,dt,25)
	for i in range(60): turn.step(dt,{"pitch":0.1},0)
	for i in range(480): turn.step(dt,{},0)
	var quarter_turn = absf(rad_to_deg(wrapf(turn.heading,-PI,PI)))
	check(quarter_turn>=80.0 and quarter_turn<=100.0,"90-degree turn measured="+str(snappedf(quarter_turn,0.1))+" degrees in 8.0 s")

	# Both assisted difficulties gently return pitch toward neutral after release.
	for level in [0,1]:
		var centered = make_flight(level)
		centered.pitch = 0.30
		var pitch_start = absf(centered.pitch)
		for i in range(120): centered.step(dt,{},0)
		check(absf(centered.pitch)<pitch_start*0.75,"pitch centering start="+str(snappedf(pitch_start,0.01))+" end="+str(snappedf(absf(centered.pitch),0.01))+" level="+str(level))

	# A deterministic 45-degree bank stays within five degrees while pulling for two seconds.
	var pull_bank = make_flight(1)
	pull_bank.roll = deg_to_rad(45.0)
	for i in range(120): pull_bank.step(dt,{"pitch":0.8},0)
	var pull_bank_error = absf(rad_to_deg(wrapf(pull_bank.roll-deg_to_rad(45.0),-PI,PI)))
	check(pull_bank_error<=5.0,"45-degree bank while pulling 2 seconds, drift="+str(snappedf(pull_bank_error,0.01))+" degrees")

	# On Normal, a released 45-degree bank holds within five degrees for three seconds.
	var held_bank = make_flight(1)
	held_bank.roll = deg_to_rad(45.0)
	for i in range(180): held_bank.step(dt,{},0)
	var held_bank_error = absf(rad_to_deg(wrapf(held_bank.roll-deg_to_rad(45.0),-PI,PI)))
	check(held_bank_error<=5.0,"Normal 45-degree released bank 3 seconds, drift="+str(snappedf(held_bank_error,0.01))+" degrees")

	# A released shallow 10-degree bank settles to within three degrees in five seconds.
	var settle_bank = make_flight(1)
	settle_bank.roll = deg_to_rad(10.0)
	for i in 300: settle_bank.step(dt,{},0)
	var settle_error = absf(rad_to_deg(settle_bank.roll))
	check(settle_error<=3.0,"Normal 10-degree released bank after 5 seconds="+str(snappedf(settle_error,0.01))+" degrees")

	# Pin the measured speed and bank to isolate each difficulty's turn response.
	var turn_ranges = [[6.0,10.0],[8.0,13.0],[13.0,20.0]]
	for level in 3:
		var measured_turn = make_flight(level)
		measured_turn.speed = 190.0
		measured_turn.roll = deg_to_rad(45.0)
		var turn_seconds = 0.0
		while absf(measured_turn.heading)<PI*0.5 and turn_seconds<21.0:
			measured_turn.step(dt,{"pitch":0.03} if level==0 else {},0)
			turn_seconds += dt
			measured_turn.speed = 190.0
			measured_turn.roll = deg_to_rad(45.0)
			measured_turn.pitch = 0.0
			measured_turn.path_pitch = 0.0
		var accepted = turn_seconds>=turn_ranges[level][0] and turn_seconds<=turn_ranges[level][1]
		check(accepted,"45-degree bank 90-degree turn difficulty="+str(level)+" measured="+str(snappedf(turn_seconds,0.01))+" seconds range="+str(turn_ranges[level]))

	# A deliberate pull-up raises pitch and flight path before stall recovery.
	var pullup = make_flight(1)
	for i in range(90): pullup.step(dt,{"pitch":1.0},0)
	check(pullup.pitch>0.20 and pullup.path_pitch>0.05 and pullup.pos.y>420.0 and pullup.pitch<0.65,"90-frame pull-up pitch="+str(snappedf(pullup.pitch,0.01))+" rad, path="+str(snappedf(pullup.path_pitch,0.01))+" rad, height="+str(snappedf(pullup.pos.y,0.1))+" m")

	# Begin on the runway, accelerate, rotate, and verify a clean liftoff.
	var takeoff = make_flight(1)
	takeoff.pos = Vector3(0,19.7,0)
	takeoff.speed = 70.0
	takeoff.throttle = 1.0
	takeoff.gear = true
	takeoff.gear_pos = 1.0
	takeoff.grounded = true
	for i in range(60): takeoff.step(dt,{"pitch":1.0,"throttle":1.0},18.0)
	check(not takeoff.crashed and not takeoff.grounded and takeoff.speed>78.0 and takeoff.pos.y>21.0,"60-frame takeoff speed="+str(snappedf(takeoff.speed,0.1))+" m/s, height="+str(snappedf(takeoff.pos.y,0.1))+" m")

	print("Flight checks complete, checks = ",checks,", failures = ",failures)
	quit(failures)
