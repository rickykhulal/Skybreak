extends Node3D
## A bounded bank of instanced sprites and fragments. Simulation uses fixed game
## time, so smoke and hot debris freeze together with the scene in the pause menu.
const FOG = 0
const FIRE = 1
const SPARK = 2
const CHIP = 3
const LIMITS = [440,175,165,80]
var game
var pools = []
var cursor = [0,0,0,0]
var batches = []
var timer = 0.0
var glow: OmniLight3D
var rng = RandomNumberGenerator.new()

func setup(g):
	game = g
	rng.seed = 20261214
	for kind in LIMITS.size():
		var m = MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.use_colors = true
		m.mesh = _particle_mesh(kind)
		m.instance_count = LIMITS[kind]
		m.visible_instance_count = 0
		var n = MultiMeshInstance3D.new()
		n.multimesh = m
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.custom_aabb = AABB(Vector3(-30000,-5000,-30000),Vector3(60000,20000,60000))
		add_child(n)
		batches.append(m)
		var entries = []
		for i in LIMITS[kind]:
			entries.append({"left":0.0,"life":0.0,"pos":Vector3.ZERO,"vel":Vector3.ZERO,"size":0.0,"col":Color.WHITE,"spin":0.0})
		pools.append(entries)
	glow = OmniLight3D.new()
	glow.light_color = Color("ff8d42")
	glow.light_energy = 0.0
	glow.omni_range = 75.0
	add_child(glow)

func _particle_mesh(kind):
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if kind in [FOG,FIRE]:
		var texture = Image.create(96,96,false,Image.FORMAT_RGBA8)
		for x in 96:
			for y in 96:
				var uv = (Vector2(x,y)-Vector2(47.5,47.5))/47.5
				var r = uv.length()
				var w = 0.074*sin(uv.x*11.4+uv.y*4.6)*cos(uv.y*15.0-uv.x*4.3)+0.024*cos(uv.x*28.8)*sin(uv.y*32.4)
				var fade = pow(maxf(0.0,1.0-r+w),1.4 if kind==FIRE else 0.81)
				texture.set_pixel(x,y,Color(1,1,1,fade))
		texture.generate_mipmaps()
		mat.albedo_texture = ImageTexture.create_from_image(texture)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
		if kind==FIRE: mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var q = QuadMesh.new()
		q.size = Vector2.ONE
		q.material = mat
		return q
	if kind==SPARK:
		mat.emission_enabled = true
		mat.emission = Color(1.0,0.45,0.08)
		mat.emission_energy_multiplier = 3.6
	var debris = BoxMesh.new()
	debris.size = Vector3(0.35,0.28,2.2) if kind==SPARK else Vector3(1.3,0.23,0.72)
	debris.material = mat
	return debris

func reset():
	for kind in pools.size():
		for p in pools[kind]: p.left = 0.0
		batches[kind].visible_instance_count = 0
		cursor[kind] = 0
	glow.light_energy = 0.0
	timer = 0.0

func _emit(kind,p,v,seconds,size,color):
	var entry = pools[kind][cursor[kind]]
	cursor[kind] = (cursor[kind]+1)%LIMITS[kind]
	entry.pos = p
	entry.vel = v
	entry.size = size
	entry.col = color
	entry.life = seconds
	entry.left = seconds
	entry.spin = rng.randf_range(-12.0,12.0)

func _random_vec() -> Vector3:
	return Vector3(rng.randf_range(-1,1),rng.randf_range(-1,1),rng.randf_range(-1,1)).normalized()

func explode(pos: Vector3,_kind="aircraft",scale_factor=1.0):
	var r = scale_factor
	glow.position = pos
	glow.light_energy = 14.0
	glow.omni_range = 68.0*r
	game.sound.play_event("burst")
	for i in 19:
		var d = _random_vec()
		_emit(FIRE,pos+d*2.0*r,d*rng.randf_range(8,20)*r,rng.randf_range(0.32,0.98),rng.randf_range(20,40)*r,Color(1.0,0.66,0.15,0.95))
		_emit(FOG,pos+d*5.0*r,(d*12+Vector3.UP*9)*r,rng.randf_range(1.8,3.85),rng.randf_range(8,19)*r,Color(0.14,0.16,0.19,0.86))
		_emit(SPARK,pos,d*rng.randf_range(24,77)*r,rng.randf_range(0.28,1.21),1.62*r,Color.WHITE)
		if i%2==0: _emit(CHIP,pos,d*rng.randf_range(12,45)*r,2.34,r*1.65,Color(0.17,0.19,0.22))

func impact(pos: Vector3):
	_emit(FIRE,pos,Vector3.ZERO,0.19,12.0,Color(1.0,0.65,0.16,0.94))
	for i in 7: _emit(SPARK,pos,_random_vec()*rng.randf_range(32,63),0.32,0.95,Color.WHITE)

func trail(pos: Vector3,hostile=false):
	var tint = Color(0.81,0.84,0.85,0.41) if not hostile else Color(0.85,0.54,0.42,0.56)
	_emit(FOG,pos,Vector3.UP,1.27,4.7,tint)
	_emit(FIRE,pos,Vector3.ZERO,0.105,4.8,Color(1.0,0.50,0.14,0.76))

func flare(pos: Vector3,basis: Basis):
	for side in [-1,1]:
		for i in 7:
			var v = basis*Vector3(side*rng.randf_range(22,51),rng.randf_range(-23,11),rng.randf_range(6,44))
			_emit(SPARK,pos,v,1.34,1.55,Color.WHITE)
			_emit(FIRE,pos,v,1.29,6.6,Color(1.0,0.78,0.37,0.84))

func _vapor(model,health,load):
	if not is_instance_valid(model) or not model.visible: return
	if health<0.69:
		var p = model.position+model.basis.z*4.09
		_emit(FOG,p+_random_vec(),Vector3.UP*6,1.8,4.6,Color(0.112,0.136,0.17,0.83))
		if health<0.34: _emit(FIRE,p,Vector3.UP*2,0.26,5.8,Color(1.0,0.48,0.04,0.83))
	if model.position.y>1800.0:
		for point in model.get_meta("exhausts",PackedVector3Array()):
			_emit(FOG,model.transform*point,Vector3.UP*0.51,2.72,3.55,Color(0.92,0.94,1.0,0.36))
	if absf(load)>3.1:
		for point in model.get_meta("wingtips",PackedVector3Array()):
			_emit(FOG,model.transform*point,Vector3.UP*0.29,0.40,2.64,Color(0.89,0.94,1.0,0.53))

func tick(dt):
	glow.light_energy = move_toward(glow.light_energy,0.0,dt*31.0)
	timer -= dt
	if timer<=0.0:
		timer = 1.0/40.0
		if game.flight.hp>0: _vapor(game.player,game.flight.hp*0.01,game.flight.g)
		for unit in game.squad.units:
			if unit.hp>0.0 and unit.pos.distance_squared_to(game.flight.pos)<4200000:
				_vapor(unit.model,unit.hp/unit.max_hp,unit.bank*3.35)
	for kind in pools.size():
		var mesh = batches[kind]
		var count = 0
		for p in pools[kind]:
			if p.left<=0.0: continue
			p.left = maxf(0.0,p.left-dt)
			p.pos += p.vel*dt
			var t = p.left/p.life
			var col: Color = p.col
			var size = p.size
			var b = Basis.IDENTITY
			match kind:
				FOG:
					col.a *= t
					size *= 2.42-t*1.4
				FIRE:
					col.g *= t
					col.a *= t
					size *= 0.5+0.55*t
				SPARK:
					p.vel.y -= dt*18.5
					size *= t
					b = Basis.looking_at(p.vel.normalized(),Vector3.UP)
				CHIP:
					p.vel.y -= dt*19.0
					b = Basis(Vector3(1.0,0.57,0.18).normalized(),p.spin*p.left)
			mesh.set_instance_transform(count,Transform3D(b.scaled(Vector3.ONE*maxf(0.01,size)),p.pos))
			mesh.set_instance_color(count,col)
			count += 1
		mesh.visible_instance_count = count
