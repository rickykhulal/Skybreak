extends Node3D
# A unit can disappear between ticks. Consumers keep a dictionary reference
# for the last known position and test hp before touching the scene node.
var game
var units = []
var target = {}
var clock = 0.0
var uid = 0
var cfg
var reinforcements = false
var wingman_order = "attack"
const AIRFRAME_DAMAGE = preload("res://art/airframe_damage.gd")
const TAGS = ["NOVA","ECHO","FROST","EMBER","ONYX","LIMA","NORTH","CIRRUS","JADE","VIOLET","FABLE","SABLE"]
const DURABILITY = {"Atlas":205,"Manta":95,"Courier":335,"Spire":110,"Leviathan":925,"Wasp":65,"Talon":110,"Vector":85}

func setup(g):
	game = g
	cfg = g.tuning.ai

func reset():
	for u in units: u.model.queue_free()
	units.clear()
	target = {}
	clock = 0
	uid = 0
	reinforcements = false
	wingman_order = "attack"

func spawn(kind,team,pos):
	var model = game.fleet.make(kind,team)
	add_child(model)
	model.position = pos
	var skill = clampi(int(game.settings.difficulty)+uid%3-1,0,2)
	var hp = DURABILITY.get(kind,145)
	var u = {"name":TAGS[uid%TAGS.size()]+"-%02d"%(uid+1),"kind":kind,"id":uid,"team":team,"pos":pos,"vel":Vector3.FORWARD*125.0,"hp":float(hp),"max_hp":float(hp),"engine":1.0,"wing":1.0,"armor":1.0,"model":model,"state":"Patrol","skill":skill,"decoy":0.0,"cool":3.6+uid*0.47,"bank":0.0,"anchor":pos,"evade":0.0,"prev_hp":hp,"role":"fighter","goal":pos,"last_call":0.0,"command":wingman_order if team==1 else ""}
	uid += 1
	units.append(u)
	return u

func has_wingmen() -> bool:
	for u in units:
		if u.team==1 and u.role=="fighter" and u.hp>0: return true
	return false

func issue_wingman_order(order:String) -> bool:
	if order not in ["attack","cover"] or not has_wingmen(): return false
	wingman_order=order
	for u in units:
		if u.team==1 and u.role=="fighter" and u.hp>0: u.command=order
	return true

func nearest(origin,team):
	var best = {}
	var dist = INF
	for u in units:
		if u.team != team or u.hp<=0: continue
		var d = u.pos.distance_squared_to(origin)
		if d < dist:
			best = u
			dist = d
	return best

func cycle():
	var roster = []
	for u in units:
		if u.team==0 and u.hp>0: roster.append(u)
	if not roster:
		target = {}
		return
	if target.is_empty():
		var forward = -game.flight.basis.z
		var best = -INF
		for u in roster:
			var delta = u.pos-game.flight.pos
			var weight = forward.dot(delta.normalized())-delta.length()/13000.0
			if weight>best:
				best = weight
				target = u
	else: target = roster[(roster.find(target)+1)%roster.size()]

func tick(dt):
	clock += dt
	if target.get("hp",0)<=0: target = {}
	if game.controls.get("lock",false): cycle()
	var call = false
	for i in range(units.size()-1,-1,-1):
		var u = units[i]
		if u.hp<=0:
			u.model.queue_free()
			units.remove_at(i)
			continue
		if u.hp < u.prev_hp and u.role=="fighter": u.evade = 1.7
		AIRFRAME_DAMAGE.apply(u.model,u.hp/maxf(1.0,u.max_hp))
		u.prev_hp = u.hp
		if u.team==0 and u.hp<u.max_hp*0.52 and not reinforcements and game.mission.id in [5,7] and not game.slice:
			call = true
			reinforcements = true
		step_unit(u,dt)
	if call:
		spawn("Wasp",0,game.flight.pos+game.flight.basis*Vector3(-520,280,-1850))
		game.notify("Hostile reinforcements detected")

func step_unit(u,dt):
	var f = game.flight
	var victim = {}
	var goal = f.pos
	var active = true
	var speed = cfg.speeds[u.skill]
	var turn = cfg.turn[u.skill]
	u.cool -= dt
	u.evade -= dt
	if u.team==1:
		if u.role=="fighter" and u.get("command","attack")=="cover":
			active = false
			goal = f.pos+f.basis*Vector3(-72,18,53)
		else:
			victim = nearest(u.pos,0)
			active = not victim.is_empty()
			if not active: goal = f.pos+f.basis*Vector3(-72,18,53)
	elif u.role=="hunter" and game.mission.protected.get("hp",0)>0:
		victim = game.mission.protected
	if victim: goal = victim.pos
	var distance = goal.distance_to(u.pos)
	var aim = (goal-u.pos).normalized()
	var dir = u.vel.normalized()
	var stationary = u.kind=="Spire"
	var heavy = u.kind in ["Atlas","Leviathan","Manta"]
	var can_fire = (stationary or heavy or dir.dot(aim)>0.72) and active and distance<cfg.range
	u.state = "Chase"
	if u.role in ["cargo","objective","civilian"]:
		goal = u.goal
		speed = 115 if u.role=="cargo" else 78
		u.state = "Patrol"
		can_fire = false
	elif u.role=="drone":
		goal = u.pos+Vector3.FORWARD*900
		speed = 125
		can_fire = false
		u.state = "Patrol"
	elif stationary:
		u.state = "Attack" if can_fire else "Patrol"
	elif u.kind=="Leviathan":
		goal = u.anchor+Vector3(1000*sin(clock*0.08),80*sin(clock*0.15),1200*cos(clock*0.08))
		speed = 87
		u.state = "Attack" if can_fire else "Patrol"
	elif u.role=="bomber":
		goal = Vector3(0,260,0)
		speed = 87
		u.state = "Attack"
	elif u.hp < u.max_hp*0.24 and u.last_call < 5.5:
		u.state = "Retreat"
		goal = u.pos-aim*700+Vector3.UP*300
		u.last_call += dt
		can_fire = false
	elif u.evade>0 or distance<155:
		u.state = "Evade"
		goal = u.pos+(dir+Vector3.UP*0.27+dir.cross(Vector3.UP)*(1 if u.id%2 else -1))*780
		can_fire = false
	elif not active or (distance>3100 and clock<8):
		u.state = "Patrol"
		if active: goal = u.anchor+Vector3(480*cos(clock*0.1),0,900*sin(clock*0.1))
	elif can_fire: u.state = "Attack"
	if can_fire and u.cool<=0 and (not victim.is_empty() or game.mission.id!=8):
		game.combat.enemy_attack(u,victim)
		u.cool = cfg.reaction[u.skill]*randf_range(0.84,1.28)
	if not stationary:
		var ahead = u.pos+dir*365
		var floor_y = game.world.height_at(ahead.x,ahead.z)+115
		goal.y = maxf(goal.y,floor_y)
		if u.pos.y<floor_y: goal = ahead+Vector3.UP*(floor_y-u.pos.y+90)
		var intended = (goal-u.pos).normalized()
		var axis = dir.cross(intended)
		if axis.length_squared()<0.000001: axis = Vector3.UP
		var rate = turn*u.wing*(0.5 if heavy else 1.0)
		var course = dir.rotated(axis.normalized(),minf(dir.angle_to(intended),dt*rate))
		u.bank = lerpf(u.bank,clampf(axis.y*1.6,-1.14,1.14),dt*2.9)
		if u.kind=="Manta": speed = 48
		u.vel = course*speed*maxf(0.45,u.engine)
		u.pos += u.vel*dt
		u.pos.y = maxf(u.pos.y,game.world.height_at(u.pos.x,u.pos.z)+48)
		if absf(course.y)<0.999:
			u.model.basis = Basis.looking_at(course,Vector3.UP)*Basis(Vector3.BACK,u.bank)
	else: u.vel = Vector3.ZERO
	u.model.position = u.pos
	if f.pos.distance_squared_to(u.pos)<500000: game.fleet.animate(u.model,dt,{"roll":-u.bank},0.0,0.7)
