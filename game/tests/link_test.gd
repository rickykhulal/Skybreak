extends SceneTree
# Run alongside the tracker demo for a real loopback integration check.
var receiver = preload("res://core/input.gd").new()
var plane = preload("res://core/flight.gd").new()
var start_time
var samples = []
var observed = {}
var max_bank = 0
var assist_seen = false
var preview_seen = false
var demo_complete = false
func _initialize():
	var config = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
	receiver.setup(config.defaults,config.input)
	plane.cfg = config.flight
	plane.reset()
	plane.pos.y = 3500
	var stage = Node3D.new()
	root.add_child(stage)
	var eye = Camera3D.new()
	stage.add_child(eye)
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	eye.environment = env
	var ship = preload("res://art/fleet.gd").new().make("Kestrel",1)
	stage.add_child(ship)
	ship.name = "Player"
	start_time = Time.get_ticks_msec()

func _physics_process(dt):
	var c = receiver.poll()
	plane.step(dt,c,0)
	var stage = root.get_child(0)
	stage.get_node("Player").transform = Transform3D(plane.basis,plane.pos)
	stage.get_child(0).transform = Transform3D(plane.basis,plane.pos+plane.basis*Vector3(0,5,22))
	max_bank = maxf(max_bank,absf(plane.roll))
	if receiver.preview: preview_seen = true
	if c.assist: assist_seen = true
	if receiver.status == "tracking":
		if assist_seen: demo_complete = true
		observed[receiver.packet.gesture] = true
		if receiver.packet.seq != observed.get("last",0):
			observed.last = receiver.packet.seq
			samples.append(receiver.latency)
	if demo_complete or Time.get_ticks_msec()-start_time>27000:
		samples.sort()
		print("Tracker samples ",samples.size()," median ms ",samples[samples.size()/2] if samples else -1," p95 ms ",samples[int(samples.size()*0.95)] if samples else -1," max bank ",max_bank," preview ",preview_seen," assist ",assist_seen," recovered ",demo_complete," gestures ",observed)
		quit(0 if samples.size()>120 and max_bank>0.1 and preview_seen and demo_complete else 1)
	return false
