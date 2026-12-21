extends RefCounted

# Reduced-order flight dynamics. Pitch of the airframe and the flight path
# are integrated separately, so angle of attack also affects speed and lift.
var cfg
var pos: Vector3
var vel: Vector3
var basis: Basis
var speed: float
var pitch: float
var roll: float
var heading: float
var path_pitch: float
var aoa: float
var g: float
var throttle: float
var fuel: float
var hp: float
var engine: float
var wing: float
var armor: float
var gear: bool
var gear_pos: float
var stall: bool
var crashed: bool
var boost: bool
var reserve: float
var grounded: bool
var level = 1
var power = 1.0
var agility = 1.0
var held_alt = -1.0
var rates = Vector3.ZERO

func reset():
	pos = Vector3(0,420,1350)
	speed = 190.0
	vel = Vector3.FORWARD*speed
	basis = Basis.IDENTITY
	pitch = 0
	roll = 0
	heading = 0
	path_pitch = 0
	aoa = 0
	g = 1
	throttle = 0.48
	fuel = 1
	hp = 100
	engine = 1
	wing = 1
	armor = 1
	gear = false
	gear_pos = 0
	stall = false
	crashed = false
	boost = false
	reserve = 1
	grounded = false
	held_alt = -1
	rates = Vector3.ZERO

func step(dt,c,ground):
	if crashed: return
	if c.get("gear",false) and not grounded: gear = not gear
	gear_pos = move_toward(gear_pos,float(gear),dt*0.82)
	var a = Vector3(c.get("pitch",0),c.get("roll",0),c.get("yaw",0))
	var lever = c.get("throttle",0)
	if c.get("assist",false):
		if held_alt < 0: held_alt = pos.y
		var goal = clampf((maxf(held_alt,ground+160)-pos.y)*0.004,-0.18,0.25)
		a = Vector3(clampf((goal-pitch)*5,-1,1),clampf(-roll*2,-1,1),0)
		lever = clampf((0.54-throttle)*6,-1,1)
	else: held_alt = -1
	throttle = clampf(throttle+lever*dt*0.46,0,1)
	boost = c.get("boost",false) and reserve>0 and fuel>0 and not grounded
	reserve = clampf(reserve + dt*(-1.0/cfg.boost_time if boost else (0 if c.get("boost",false) else 0.105)),0,1)
	fuel = maxf(0,fuel-dt*(0.3+throttle+float(boost)*1.5)/cfg.fuel_seconds)
	rates = rates.lerp(a,1-exp(-dt*10.5))
	var grav = cfg.gravity
	var density = exp(-maxf(pos.y,0)/14000.0)
	var q = speed*speed*density/(cfg.stall_speed*cfg.stall_speed)
	var authority = clampf(q,0.15,1.0)*wing*agility
	var limit = cfg.g_limits[level]
	var rate_limit = (limit-1.0)*grav/maxf(30,speed)
	var rate = minf(cfg.pitch_rate*authority,rate_limit)
	roll = wrapf(roll+rates.y*cfg.roll_rate*authority*dt,-PI,PI)
	# Keep the bank while pitching through a turn. Arcade recenters after the
	# player releases both axes. Normal only recenters a shallow bank, which
	# leaves larger banks stable when the player releases the controls.
	if absf(a.y)<0.025 and absf(a.x)<0.025 and level<2:
		var bank_angle = absf(wrapf(roll,-PI,PI))
		if level == 0 or bank_angle < deg_to_rad(25.0):
			roll = lerp_angle(roll,0,dt*[1.6,0.58][level])
	var bank = sin(roll)
	var turn = bank*grav*[5.8,4.4,2.7][level]/maxf(65,speed)
	heading = wrapf(heading+(turn+rates.z*minf(cfg.yaw_rate*authority,rate_limit)+rates.x*bank*rate)*dt,-PI,PI)
	pitch += rates.x*cos(roll)*rate*dt
	if level<2 and absf(a.x)<0.02: pitch = lerpf(pitch,0,dt*[0.5,0.22][level])
	if pos.y > cfg.ceiling: pitch = move_toward(pitch,-0.12,dt*0.38)
	pitch = clampf(pitch,-1.39,1.39)
	aoa = pitch-path_pitch
	stall = not grounded and (q<1 or absf(aoa)>0.4)
	var attached = clampf(1.0-maxf(absf(aoa)-0.24,0)*2.8,0.15,1)
	var trim = clampf(q*wing,0,1)*cos(path_pitch)
	var lift = (trim+aoa*minf(q*2.5,38)*wing)*attached
	lift -= (1-cos(roll))*[0.03,0.22,0.8][level]
	g = clampf(lift,-limit*0.64,limit)
	var climb = (g-cos(path_pitch))*grav/maxf(speed,25)
	path_pitch = clampf(path_pitch+climb*dt,-1.49,1.49)
	if stall: pitch = move_toward(pitch,-0.42,0.34*dt)
	var thrust = engine*power*(throttle*cfg.thrust+float(boost)*cfg.boost_thrust)*sqrt(density) if fuel>0 else 0.0
	var drag = cfg.drag*density*speed*speed*(1+gear_pos*0.6+absf(aoa)*1.25+absf(bank)*0.12)
	if lever<0 and throttle<0.05: drag += 13.0
	speed = clampf(speed+dt*(thrust-drag-grav*sin(path_pitch)),0 if grounded else 21,415)
	basis = Basis(Vector3.UP,-heading)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,-roll)
	vel = Vector3(sin(heading)*cos(path_pitch),sin(path_pitch),-cos(heading)*cos(path_pitch))*speed
	pos += vel*dt
	if pos.y<=ground+1.705:
		var runway = absf(pos.x)<39 and absf(pos.z)<830
		if not grounded and (not runway or gear_pos<0.96 or vel.y < -9 or absf(roll)>0.24 or speed>138):
			crashed = true
			hp = 0
			return
		grounded = true
		pos.y = ground+1.7
		path_pitch = 0
		pitch = clampf(pitch,0,0.18)
		roll = 0
		if not runway: crashed = true
		if speed>78 and pitch>0.055:
			grounded = false
			path_pitch = pitch
			pos.y += 0.25
	else: grounded = false
