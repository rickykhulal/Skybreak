extends SceneTree
const Fleet = preload("res://art/fleet.gd")
const Flight = preload("res://core/flight.gd")
const Combat = preload("res://core/combat.gd")
const Effects = preload("res://core/effects.gd")
const Squad = preload("res://core/squad.gd")
var combat = Combat.new()
var effects = Effects.new()
var squad = Squad.new()
var fleet = Fleet.new()
var flight = Flight.new()
var player = fleet.make("Kestrel",1)
var camera = Camera3D.new()
var settings = {"difficulty":1}
var controls = {}
var state = "playing"
var mission = {"id":0}
var tuning = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
var pilot = self
var sound = self
var world = self
func _initialize(): run.call_deferred()
func level_of(_key): return 0
func height_at(_x,_z): return 0.0
func play_event(_name): pass
func notify(s): print(s)
func step(count=1):
	for i in count:
		combat.tick(1.0/60)
		effects.tick(1.0/60)
var failures = 0
func check(condition):
	if not condition:
		printerr("Combat check failed, line ",get_stack()[1].line)
		failures+=1
func run():
	flight.cfg = tuning.flight
	flight.reset()
	flight.pos=Vector3(0,400,0)
	root.add_child(player)
	player.position=flight.pos
	root.add_child(camera)
	camera.position=flight.pos+Vector3(0,10,35)
	camera.look_at(flight.pos)
	for obj in [squad,combat,effects]:
		root.add_child(obj)
		obj.setup(self)
	var u = squad.spawn("Wasp",0,flight.pos+Vector3.FORWARD*410.0)
	controls.gun=true
	step(60)
	controls.gun=false
	check(combat.kills==1 and combat.ammo==944 and u.hp==0)
	combat.reset()
	effects.reset()
	squad.reset()
	var a=squad.spawn("Wasp",0,flight.pos+Vector3(110,40,-808))
	var b=squad.spawn("Vector",0,flight.pos+Vector3(-90,-70,-869))
	squad.target=a
	step(75)
	check(combat.locked)
	squad.target=b
	step()
	check(not combat.locked)
	step(75)
	check(combat.locked)
	controls.missile=true
	step()
	controls.missile=false
	step(125)
	check(b.hp==0 and combat.kills==1 and combat.missiles==9)
	var tower=squad.spawn("Spire",0,Vector3(8,4,-3))
	check(combat.drop())
	check(not combat.drop())
	step(45)
	check(tower.hp==0 and combat.bombs==7 and combat.drop_cd==0.0)
	tower=squad.spawn("Spire",0,flight.pos+Vector3(0,0,-900))
	combat.enemy_attack(tower,{})
	step(3)
	check(combat.incoming)
	controls.flare=true
	step()
	controls.flare=false
	check(combat.flares==7 and not combat.incoming)
	step(410)
	check(flight.hp==100)
	combat.enemy_attack(tower,{})
	step(220)
	check(flight.hp<100 and flight.wing<1.0 and flight.engine<1.0)
	var before=combat.get_child_count()
	controls.gun=true
	step(900)
	check(combat.get_child_count()==before)
	controls.gun=false
	step(220)
	for p in combat.pool: check(not p.node.visible)
	combat.reset()
	effects.reset()
	squad.reset()
	check(combat.ammo==960 and combat.kills==0)
	for i in 5: effects.explode(flight.pos+Vector3(20,5,-45))
	step(15)
	if DisplayServer.get_name()!="headless" and "--photo" in OS.get_cmdline_user_args():
		for i in 4: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://air_explode.png")
	print("Combat and effects failures = ",failures)
	quit(failures)
