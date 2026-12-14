extends Node3D
## All projectiles share a bounded mesh pool. Game time, contact identity and a
## swept segment test keep hits consistent through pause, restart and low FPS.
var game
var cfg
var ammo = 0
var missiles = 0
var flares = 0
var bombs = 0
var locked = false
var lock_progress = 0.0
var incoming = false
var incoming_pos = Vector3.ZERO
var shake = 0.0
var hurt = 0.0
var hit_flash = 0.0
var kills = 0
var score = 0
var drop_cd = 0.0
var shot_clock = 0.0
var player_decoy = 0.0
var focus = {}
var pool = []
var cursor = 0
var shapes = {}
var colors = {}
var rng = RandomNumberGenerator.new()

func setup(g):
	game = g
	cfg = g.tuning.combat
	rng.seed = 4837
	for kind in ["gun","missile","crate"]:
		var shape = BoxMesh.new()
		shape.size = {"gun":Vector3(0.28,0.28,14.0),"missile":Vector3(0.75,0.75,4.1),"crate":Vector3(2.5,2.5,2.5)}[kind]
		shapes[kind] = shape
	for color in ["ff542f","ffc556","9efaff"]:
		var mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(color)
		mat.emission_enabled = true
		mat.emission = Color(color)
		mat.emission_energy_multiplier = 4.5
		colors[color] = mat
	for i in 88:
		var node = MeshInstance3D.new()
		node.mesh = shapes.gun
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visible = false
		add_child(node)
		pool.append({"node":node,"life":0.0,"target":{},"kind":"gun","pos":Vector3.ZERO,"v":Vector3.ZERO,"power":0.0,"hostile":false,"age":0.0,"trail":0.0,"distracted":false})
	reset()

func stop():
	for p in pool:
		p.life = 0.0
		p.node.visible = false
		p.target = {}
	focus = {}
	incoming = false
	locked = false
	lock_progress = 0.0

func reset():
	stop()
	cursor = 0
	ammo = int(cfg.ammo)
	missiles = int(cfg.missiles)+int(game.pilot.level_of("missiles"))
	flares = int(cfg.flares)+int(game.pilot.level_of("flares"))
	bombs = int(cfg.get("bombs",8))
	incoming_pos = Vector3.ZERO
	shake = 0.0
	hurt = 0.0
	hit_flash = 0.0
	kills = 0
	score = 0
	drop_cd = 0.0
	shot_clock = 0.0
	player_decoy = 0.0

func _allocate(kind,start,velocity,power,life,target={},hostile=false):
	var p = pool[cursor]
	for i in pool.size():
		cursor = (cursor+1)%pool.size()
		if p.life<=0.0: break
		p = pool[cursor]
	p.pos = start
	p.kind = kind
	p.v = velocity
	p.life = life
	p.age = 0.0
	p.trail = 0.0
	p.target = target
	p.hostile = hostile
	p.power = power
	p.distracted = false
	p.node.mesh = shapes[kind]
	p.node.material_override = colors["ff542f" if hostile else ("9efaff" if kind=="missile" else "ffc556")]
	p.node.visible = true
	p.node.position = start
	p.node.basis = _align(velocity)
	return p

func _align(v: Vector3):
	var d = v.normalized()
	return Basis.looking_at(d,Vector3.UP if absf(d.y)<0.999 else Vector3.RIGHT)

func _point(contact):
	if contact.is_empty(): return game.flight.pos
	return contact.pos+Vector3.UP*(3.0 if contact.kind=="Spire" else 0.0)

func _radius(contact):
	return {"Leviathan":53.0,"Atlas":34.0,"Courier":34.0,"Spire":28.0}.get(contact.get("kind",""),21.0)

func tick(dt):
	shot_clock = maxf(-dt,shot_clock-dt)
	drop_cd = maxf(0.0,drop_cd-dt)
	player_decoy = maxf(0.0,player_decoy-dt)
	shake = maxf(0.0,shake-dt*2.8)
	hurt = maxf(0.0,hurt-dt*0.86)
	hit_flash = maxf(0.0,hit_flash-dt*5.7)
	for u in game.squad.units: u.decoy = maxf(0.0,u.decoy-dt)
	_update_lock(dt)
	var c = game.controls
	if game.flight.hp>0 and not game.flight.crashed:
		if c.get("gun",false) and ammo>0 and shot_clock<=0.0: _fire()
		if c.get("missile",false):
			if missiles>0 and locked: _launch()
			elif missiles<=0: game.notify("Missiles depleted")
			else: game.notify("Select with R and hold the target ahead")
		if c.get("flare",false):
			if flares>0: _flare()
			else: game.notify("Flares depleted")
	incoming = false
	var nearest = INF
	for p in pool:
		if p.life<=0.0: continue
		p.age += dt
		p.life -= dt
		if p.kind=="missile": _guide(p,dt)
		var old = p.pos
		p.pos += p.v*dt
		p.node.position = p.pos
		if p.kind=="crate":
			if p.pos.y<=game.world.height_at(p.pos.x,p.pos.z)+2.0 or p.life<=0: _land_crate(p)
		elif _collide(p,old): p.life = 0.0
		elif p.pos.y<game.world.height_at(p.pos.x,p.pos.z):
			game.effects.impact(p.pos)
			p.life = 0.0
		if p.life<=0.0:
			p.node.visible = false
			p.target = {}
		elif p.kind=="missile" and p.hostile and p.target.is_empty() and not p.distracted:
			incoming = true
			var distance = game.flight.pos.distance_squared_to(p.pos)
			if distance<nearest:
				nearest = distance
				incoming_pos = p.pos

func _update_lock(dt):
	var target = game.squad.target
	if not is_same(focus,target):
		focus = target
		lock_progress = 0.0
	locked = false
	if focus.is_empty() or focus.hp<=0 or focus.team!=0 or focus.decoy>0.0:
		lock_progress = 0.0
		return
	var delta = _point(focus)-game.flight.pos
	if delta.length()<cfg.lock_range and (-game.flight.basis.z).dot(delta.normalized())>0.60:
		lock_progress = minf(1.0,lock_progress+dt/maxf(0.2,cfg.lock_seconds))
		locked = lock_progress>=1.0
	else: lock_progress = maxf(0.0,lock_progress-dt*1.35)

func lead_point():
	var u = game.squad.target
	if u.is_empty(): return game.flight.pos-game.flight.basis.z*900.0
	var p = _point(u)
	return p+u.vel*clampf(game.flight.pos.distance_to(p)/cfg.gun_speed,0.0,cfg.gun_lifetime)

func get_lead_point():
	return lead_point()

func _fire():
	shot_clock += 1.0/maxf(1.0,cfg.gun_rate)
	ammo -= 1
	game.sound.play_event("gun")
	var b = game.flight.basis
	var direction = -b.z
	if locked:
		var hint = game.flight.pos.direction_to(lead_point())
		if direction.dot(hint)>0.99: direction = direction.slerp(hint,0.57)
	var random_offset = Vector3(rng.randf_range(-cfg.spread,cfg.spread),rng.randf_range(-cfg.spread,cfg.spread),0)
	direction = (direction+b*random_offset).normalized()
	var origin = game.flight.pos+b*Vector3(0.61 if ammo%2==0 else -0.61,0.0,-6.0)
	_allocate("gun",origin,direction*cfg.gun_speed,cfg.gun_damage,cfg.gun_lifetime)
	shake = maxf(shake,0.15)

func _launch():
	missiles -= 1
	locked = false
	lock_progress = 0.0
	var b = game.flight.basis
	var start = game.flight.pos+b*Vector3(2.02 if missiles%2==0 else -2.02,-0.62,1.0)
	_allocate("missile",start,-b.z*cfg.missile_speed,cfg.missile_damage,cfg.missile_life,focus)
	game.sound.play_event("launch")
	shake = maxf(shake,0.44)

func _flare():
	flares -= 1
	player_decoy = cfg.flare_time
	game.sound.play_event("flare")
	game.effects.flare(game.flight.pos+game.flight.basis.z*4.8,game.flight.basis)
	game.notify("Flares deployed")

func drop():
	if bombs<=0 or drop_cd>0.0 or game.state!="playing": return false
	bombs -= 1
	drop_cd = 0.74
	var origin = game.flight.pos-Vector3.UP*1.4
	var height = maxf(0.5,origin.y-game.world.height_at(origin.x,origin.z))
	_allocate("crate",origin,Vector3.DOWN*height/0.65,9999.0,0.67)
	game.sound.play_event("launch")
	return true

func _land_crate(p):
	p.life = 0.0
	var found = false
	for u in game.squad.units:
		if u.kind=="Spire" and u.team==0 and u.hp>0:
			if Vector2(u.pos.x-p.pos.x,u.pos.z-p.pos.z).length()<=cfg.get("drop_radius",135):
				hit(u,p.power)
				found = true
	if not found: game.effects.explode(p.pos,"crate",0.72)

func enemy_attack(attacker,victim):
	var ally = attacker.team==1
	var point = _point(victim)
	var distance = point.distance_to(attacker.pos)
	if distance<0.01: return
	var direction = attacker.pos.direction_to(point)
	var origin = attacker.pos+direction*4.0
	var skill = int(attacker.skill)
	var use_guidance = not ally and victim.is_empty() and distance>320.0 and (attacker.kind in ["Leviathan","Spire"] or rng.randf()<0.18+skill*0.12)
	if use_guidance:
		_allocate("missile",origin,direction*minf(340.0,distance*0.49),12.0+skill*1.5,7.4,victim,true)
		game.notify("Incoming missile   •   C for flares")
	else:
		var speed = 650.0
		var movement = game.flight.vel if victim.is_empty() else victim.vel
		var guess = point+movement*minf(distance/speed,1.55)
		var spread = 0.044-skill*0.014
		for i in 3:
			var aim = origin.direction_to(guess)+Vector3(rng.randf_range(-spread,spread),rng.randf_range(-spread,spread),rng.randf_range(-spread,spread))
			_allocate("gun",origin+direction*i*16.0,aim.normalized()*speed,8.0 if ally else 2.2+skill*0.8,2.7,victim,not ally)

func _guide(p,dt):
	var t = p.target
	if not p.distracted:
		var lost = player_decoy>0.0 if t.is_empty() else (t.hp<=0 or t.decoy>0.0)
		if not lost and not t.is_empty() and t.skill==2 and t.kind in ["Wasp","Vector","Talon"] and p.age>0.48 and not t.get("flared",false):
			t.flared = true
			if rng.randf()<0.37:
				t.decoy = 1.1
				game.effects.flare(t.pos,t.model.basis)
				game.notify("Target released flares")
				lost = true
		if lost:
			p.distracted = true
			p.life = minf(p.life,0.72)
			p.v = p.v.rotated(Vector3.UP,0.74)
		else:
			var goal = p.pos.direction_to(_point(t))
			if not goal.is_zero_approx():
				var dir = p.v.normalized()
				var axis = dir.cross(goal)
				if axis.length_squared()>0.0000001:
					var speed = p.v.length()
					var angle = minf(dir.angle_to(goal),(2.45 if p.hostile else 6.75)*dt)
					p.v = dir.rotated(axis.normalized(),angle)*speed
	p.node.basis = _align(p.v)
	p.trail -= dt
	if p.trail<=0:
		p.trail = 0.035
		game.effects.trail(p.pos,p.hostile)

func _collide(p,old):
	if p.distracted: return false
	if p.target.is_empty() and not p.hostile:
		for u in game.squad.units:
			if u.team==0 and u.hp>0 and _touch(_point(u),old,p.pos,_radius(u)):
				hit(u,p.power)
				game.effects.impact(p.pos)
				return true
	else:
		var u = p.target
		if not u.is_empty() and u.hp<=0: return false
		var radius = _radius(u) if not u.is_empty() else 11.0
		if _touch(_point(u),old,p.pos,radius):
			hit(u,p.power)
			game.effects.impact(p.pos)
			return true
	return false

func _touch(point: Vector3,a: Vector3,b: Vector3,radius: float):
	var nearest = Geometry3D.get_closest_point_to_segment(point,a,b)
	return point.distance_squared_to(nearest)<=radius*radius

func hit(target: Dictionary,amount: float):
	if target.is_empty():
		var f = game.flight
		if f.hp<=0.0 or f.crashed: return
		var loss = amount / maxf(0.5,f.armor)
		f.hp = maxf(0.0,f.hp-loss)
		f.engine = maxf(0.43,f.engine-loss*0.005)
		f.wing = maxf(0.53,f.wing-loss*0.004)
		hurt = minf(1.0,hurt+loss*0.06)
		shake = minf(1.0,shake+loss*0.10)
		return
	if target.hp<=0.0: return
	var loss = minf(target.hp,amount/maxf(0.5,target.get("armor",1.0)))
	target.hp = maxf(0.0,target.hp-loss)
	var fraction = loss/maxf(1.0,target.max_hp)
	target.engine = maxf(0.44,target.engine-fraction*0.49)
	target.wing = maxf(0.49,target.wing-fraction*0.41)
	if target.team==0:
		hit_flash = 1.0
		score += roundi(loss*0.5)
	if target.hp<=0:
		if target.team==0:
			kills += 1
			var value = {"Leviathan":1600,"Atlas":400,"Spire":250}.get(target.kind,200)
			score += value
			game.notify("%s down   +%d"%[target.name,value])
		if is_same(target,game.squad.target):
			game.squad.target = {}
			lock_progress = 0.0
			locked = false
		game.effects.explode(target.pos,target.kind,clampf(target.max_hp/120.0,0.9,3.6))



