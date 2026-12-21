extends RefCounted
# Bake scenery into draw batches so individual trees, windows and lights never
# require per-frame script updates. Positions are metres in world coordinates.
var world
var rng = RandomNumberGenerator.new()
var items := []
var asphalt := Color("393e44")
var concrete := Color("939283")
var ivory := Color("ede7d3")
var hangar := Color("687582")
var stripe := Color("f6a345")
var glass := Color("164053")

func _batch(mesh: Mesh, data: Array, material: Material, casts := true):
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.use_colors = true
	mm.use_custom_data = true
	mm.instance_count = data.size()
	for i in data.size():
		var item = data[i]
		mm.set_instance_transform(i,item[0])
		mm.set_instance_color(i,item[1].srgb_to_linear())
		mm.set_instance_custom_data(i,Color(item[2],0,0))
	var group = MultiMeshInstance3D.new()
	group.multimesh = mm
	group.material_override = material
	if not casts: group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.ground.add_child(group)
	return group

func _box(x,y,z,w,h,d,tint,kind:=0.,tilt:=0.):
	var transform = Transform3D(Basis(Vector3.BACK,tilt).scaled_local(Vector3(w,h,d)),Vector3(x,y,z))
	items.append([transform,tint,kind])

func _lamp(x,y,z,tint):
	_box(x,y,z,1.45,1.03,1.45,tint,1.)

func _shed(x,y,z,tint):
	_box(x,y+9,z,57,18,74,tint)
	for side in [-1.,1.]:
		_box(x+side*15,y+20,z,31,1.4,76,concrete,0.,-side*.16)
		_box(x+side*28.6,y+7,z,.7,14,61,asphalt)
		_box(x+side*28.8,y+12,z,.8,2,59,glass)
		_box(x+side*28.9,y+15,z,.8,.95,69,stripe)
	for i in 7:
		_box(x,y+12,z+9*i-27,58,10,.55,tint)

func _runway_digit(x,z,digit):
	var segments=[]
	match digit:
		0: segments=["top","upper_left","upper_right","lower_left","lower_right","bottom"]
		2: segments=["top","upper_right","middle","lower_left","bottom"]
		7: segments=["top","upper_right","lower_right"]
		9: segments=["top","upper_left","upper_right","middle","lower_right","bottom"]
	for segment in segments:
		match segment:
			"top": _box(x,18.31,z-5.2,7.7,.10,.8,ivory)
			"middle": _box(x,18.31,z,7.7,.10,.8,ivory)
			"bottom": _box(x,18.31,z+5.2,7.7,.10,.8,ivory)
			"upper_left": _box(x-3.45,18.31,z-2.6,.8,.10,5.2,ivory)
			"upper_right": _box(x+3.45,18.31,z-2.6,.8,.10,5.2,ivory)
			"lower_left": _box(x-3.45,18.31,z+2.6,.8,.10,5.2,ivory)
			"lower_right": _box(x+3.45,18.31,z+2.6,.8,.10,5.2,ivory)

func _airfield():
	_box(0,18.015,0,100,.05,1680,concrete)
	_box(0,18.07,0,84,.08,1660,asphalt)
	_box(170,18.06,0,204,.1,1160,Color("73767a"))
	_box(96,18.17,0,32,.12,1540,asphalt)
	for z in [-746,-410,0,410,746]:
		_box(68,18.24,z,63,.11,34,asphalt)
		_box(67,18.36,z,58,.12,.8,stripe)
	_box(96,18.36,0,.8,.12,1494,stripe)
	for i in range(-18,19): _box(0,18.21,i*40,1.4,.09,25,ivory)
	# Add touchdown blocks and runway designators to the existing single batch.
	for direction in [-1.,1.]:
		for distance in [420.,515.,610.]:
			for side in [-1.,1.]:
				_box(side*11,18.25,direction*distance,1.7,.10,14,ivory)
	for runway in 2:
		var direction=-1. if runway==0 else 1.
		var digits=[0,9] if runway==0 else [2,7]
		var z=direction*672.
		_runway_digit(-5.6,z,digits[0])
		_runway_digit(5.6,z,digits[1])
	for s in [-1,1]:
		_box(s*39,18.21,0,1.15,.12,1655,ivory)
		_box(s*16,18.21,-535,6.3,.12,58,ivory)
		_box(s*16,18.21,535,6.3,.12,58,ivory)
		for i in 12:
			_box((i-5.5)*5.5,18.21,s*788,2.8,.12,33,ivory)
		for i in range(-23,24):
			_lamp(42*s,18.47,i*35,Color("ddefff") if abs(i)<19 else stripe)
			_lamp(96+s*15,18.61,i*33,Color("5389ff"))
		for i in 20: _lamp((i-9.5)*4,18.5,s*823,Color("3dffc5") if s>0 else Color("ff6351"))
	for i in range(-17,18): _box(170,18.24,i*34,1.0,.08,14,stripe)
	for i in range(-3,4):
		var stand_z=i*112
		_box(134,18.24,stand_z-29,38,.08,.9,stripe)
		_box(134,18.24,stand_z+29,38,.08,.9,stripe)
		_box(115,18.24,stand_z,.9,.08,58,stripe)
		_box(153,18.24,stand_z,.9,.08,58,stripe)
	for i in range(-4,5):
		if i: _shed(232,18,i*114,hangar)
	_box(221,26,10,42,16,81,ivory,.5)
	_box(191,38,10,15,40,15,concrete)
	_box(191,57,10,26,3,26,ivory)
	_box(191,62,10,21,7,21,glass)
	_box(191,66,10,24,1.4,24,concrete)
	_box(191,72,10,1,12,1,ivory)
	_lamp(191,79,10,Color("ff4727"))
	for i in 26:
		_box(-149,19,26*i-340,82,2,1.3,concrete)
		_box(-149,20,26*i-340,83,1,21,Color("233d55"),0.,.013)
	_batch(BoxMesh.new(),items,world.shapes)
	items.clear()

func _city():
	_box(1150,13,-900,711,.19,811,asphalt)
	var palette = [Color("889ca9"),Color("bdc6cc"),Color("6a7981"),Color("dcc49e"),Color("817969")]
	for col in range(-5,6):
		for row in range(-6,7):
			var x = 1150+col*63
			var z = -900+row*61
			var dist = sqrt(float(col*col+row*row))
			_box(x,13.22,z,54,.35,52,concrete)
			_lamp(x-28,16,z+24,stripe)
			if rng.randf()<.14:
				_box(x,13.56,z,48,.43,45,Color("5e753f"))
				continue
			var w = rng.randf_range(21,43)
			var d = rng.randf_range(24,44)
			var h = 8+rng.randf_range(20.,148.)*clampf(1.1-dist*.14,.12,1.)
			var tint = palette[rng.randi_range(0,palette.size()-1)]
			_box(x,13+h/2.,z,w,h,d,tint,.5)
			_box(x,13.5+h,z,w+1.8,1.2,d+1.8,tint.lightened(.13))
			_box(x+6,15+h,z,w*.31,4.,d*.33,asphalt)
			if h>64:
				_box(x,21+h,z,w*.68,14.,d*.64,tint,.5)
				_box(x,34+h,z,.9,21.,.9,concrete)
				_lamp(x,44.5+h,z,Color("ff503b"))
	for i in 4:
		_box(900+i*102,8,-361,62,11,171,concrete)
		_box(885+i*102,35,-371,5,48,6,stripe)
		_box(885+i*102,57,-340,5,5,87,stripe)
		_box(885+i*102,43,-307,1,26,1,asphalt)
		for j in 6:
			_box(919+i*102,17,-371+j*14,14,6,7,palette[(i+j)%5])
	_batch(BoxMesh.new(),items,world.shapes)
	items.clear()

func _camp():
	_box(2200,35,-3500,591,.29,566,Color("545653"))
	for s in [-1,1]:
		_box(2200+297*s,37,-3500,4,5,569,concrete)
		_box(2200,37,-3500+284*s,591,5,4,concrete)
		for i in 4: _shed(2200+216*s,35,-3680+115*i,Color("675d48"))
		for t in [-1,1]:
			_box(2200+286*s,46,-3500+t*273,13,22,13,asphalt)
			_box(2200+286*s,57,-3500+t*273,17,8,17,concrete,.5)
			_lamp(2200+286*s,63,-3500+t*273,Color("ff5327"))
		_box(2200+105*s,35.31,-3500,29,.2,548,asphalt)
	for i in range(-4,5):
		_box(2200,35.4,-3500+i*53,167,.33,22,asphalt)
		for s in [-1,1]: _lamp(2200+86*s,35.9,-3500+i*53,stripe)
	_batch(BoxMesh.new(),items,world.shapes)
	items.clear()

func _forest():
	var tree = CylinderMesh.new()
	tree.top_radius = .035
	tree.bottom_radius = .5
	tree.height = 1
	tree.radial_segments = 5
	tree.rings = 0
	tree.cap_bottom = false
	tree.cap_top = false
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.
	var sectors = {}
	for i in 755:
		var cx = rng.randf_range(-4900.,5100.)
		var cz = rng.randf_range(-5300.,4070.)
		var base = world.height_at(cx,cz)
		if base<15 or base>585: continue
		var tint = Color("305037").lerp(Color("677239"),rng.randf()*.74)
		for k in 175:
			var x = cx + rng.randfn(0.,122.)
			var z = cz + rng.randfn(0.,103.)
			var y = world.height_at(x,z)
			if y<10. or y>590.: continue
			if absf(x)<335 and absf(z)<963: continue
			if absf(x-1150)<399 and absf(z+900)<480: continue
			if absf(x-2200)<382 and absf(z+3500)<380: continue
			var cell = Vector2i(floori(x/1340.),floori(z/1340.))
			if not sectors.has(cell): sectors[cell]=[]
			var h = rng.randf_range(10.,26.)
			var width = h*rng.randf_range(.35,.66)
			var transform = Transform3D(Basis.from_scale(Vector3(width,h,width)),Vector3(x,y+h*.27,z))
			sectors[cell].append([transform,tint.darkened(rng.randf()*.32),0.])
	for cell in sectors:
		world.trees.append(_batch(tree,sectors[cell],mat,false))

func build(owner):
	world = owner
	rng.seed = 183752
	_airfield()
	_city()
	_camp()
	_forest()
