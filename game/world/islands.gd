extends Node3D
## Fixed-point relief feeds both the GPU mesh and flight collision. Each grid
## cell splits along the same diagonal as Godot's PlaneMesh.
var Relief: Texture2D
var Detail: Texture2D
var period = 600.0
var phase = 0.0
var sky_clock = 0.0
var cycling = false
var options = {}
const LandShader = preload("res://world/land.gdshader")
const SkyShader = preload("res://world/sky.gdshader")
const WaterShader = preload("res://world/sea.gdshader")
const CloudShader = preload("res://world/cloud.gdshader")
const ShapeShader = preload("res://world/structures.gdshader")
const Buildings = preload("res://world/scenery.gd")
const HDR = ["res://world/kloppenheim_06_puresky.hdr", "res://world/kloofendal_48d_partly_cloudy_puresky.hdr"]
const SPACING := 24.0
const MAP_HALF := 384
const STRIDE := 769
var env := Environment.new()
var sun := DirectionalLight3D.new()
var ground := Node3D.new()
var sky_mat = ShaderMaterial.new()
var sea_mat = ShaderMaterial.new()
var shapes = ShaderMaterial.new()
var clouds := []
var sky_layers := []
var relief: PackedByteArray
var photos := []
var sea: MeshInstance3D
var rain: GPUParticles3D
var trees := []
var weather := 0
var base_energy := 1.0
var lightning := 3.3
var empty := false
var rng := RandomNumberGenerator.new()

func _init():
	if ResourceLoader.exists("res://world/relief.png"): Relief = load("res://world/relief.png")
	if ResourceLoader.exists("res://world/detail.png"): Detail = load("res://world/detail.png")
	var image = Relief.get_image() if Relief else null
	if image == null or image.get_size() != Vector2i(STRIDE, STRIDE):
		push_warning("Missing terrain. Using the reserve island.")
		image = Image.create(STRIDE,STRIDE,false,Image.FORMAT_RGB8)
		image.fill(Color8(7,0,70))
		image.fill_rect(Rect2i(172,172,424,424),Color8(9,32,138))
		Relief = ImageTexture.create_from_image(image)
	if not Detail:
		image_detail_fallback()
	if image.is_compressed(): image.decompress()
	image.convert(Image.FORMAT_RGB8)
	relief = image.get_data()

func image_detail_fallback():
	var image = Image.create(32,32,false,Image.FORMAT_RGB8)
	image.fill(Color(.5,.5,.5))
	Detail = ImageTexture.create_from_image(image)

func add_ridge_occluders():
	# Each box stays below every vertex in its 32x32 cells. A low flight
	# behind a ridge can skip complete chunks without hiding visible slopes.
	for z in range(0,768,32):
		for x in range(0,768,32):
			var floor_height = 2000.0
			for j in range(z,z+33):
				for i in range(x,x+33):
					floor_height = minf(floor_height,_h((j*STRIDE+i)*3))
					if floor_height < 340: break
				if floor_height < 340: break
			if floor_height < 340: continue
			var node = OccluderInstance3D.new()
			var shape = BoxOccluder3D.new()
			shape.size = Vector3(766,floor_height-4,766)
			node.occluder = shape
			node.position = Vector3((x+16-MAP_HALF)*SPACING,floor_height*.5,(z+16-MAP_HALF)*SPACING)
			ground.add_child(node)

func _h(i: int) -> float:
	return relief[i]*16.0 + relief[i+1]*0.0625 - 128.0

func height_at(x: float,z: float) -> float:
	if empty or relief.is_empty(): return 0.0
	var u = x / SPACING + MAP_HALF
	var v = z / SPACING + MAP_HALF
	if u < 0.0 or u >= STRIDE - 1 or v < 0.0 or v >= STRIDE - 1: return 0.0
	var i = (int(u) + int(v)*STRIDE)*3
	var fx = u - int(u)
	var fz = v - int(v)
	var h1 = _h(i+3)
	var h2 = _h(i+STRIDE*3)
	if fx+fz < 1.0:
		return maxf(0, _h(i)*(1.0-fx-fz) + h1*fx + h2*fz)
	return maxf(0, _h(i+STRIDE*3+3)*(fx+fz-1.0) + h1*(1.0-fz) + h2*(1.0-fx))

func set_slice(enabled: bool):
	empty = enabled
	ground.visible = not enabled

func _surface(geometry: Mesh, material: Material, pos: Vector3, parent: Node) -> MeshInstance3D:
	var mesh = MeshInstance3D.new()
	mesh.mesh = geometry
	mesh.material_override = material
	mesh.position = pos
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	return mesh

func _plane(width: float, resolution := 1):
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE*width
	plane.subdivide_depth = resolution-1
	plane.subdivide_width = resolution-1
	return plane

func _set_params(mat: ShaderMaterial, params: Dictionary):
	for key in params: mat.set_shader_parameter(key, params[key])

func setup(settings: Dictionary):
	rng.seed = 261106
	var world = WorldEnvironment.new()
	world.environment = env
	add_child(world)
	add_child(sun)
	add_child(ground)
	for path in HDR:
		photos.append(load(path) if ResourceLoader.exists(path) else null)
	sky_mat.shader = SkyShader
	env.sky = Sky.new()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.07
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 1250
	sun.directional_shadow_split_1 = .03
	sun.directional_shadow_split_2 = .12
	sun.directional_shadow_split_3 = .4
	sun.directional_shadow_blend_splits = true
	sun.shadow_normal_bias = 0.65
	sun.shadow_bias = .024
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sea_mat.shader = WaterShader
	_set_params(sea_mat,{"heights":Relief,"detail":Detail})
	sea = _surface(_plane(64000),sea_mat,Vector3.ZERO,ground)
	var terrain = ShaderMaterial.new()
	terrain.shader = LandShader
	_set_params(terrain,{"heights":Relief,"detail":Detail})
	var tile = _plane(64.0*SPACING,64)
	for x in range(-6,6):
		for z in range(-6,6):
			var at = Vector3(x+.5,0,z+.5)*64.0*SPACING
			var obj = _surface(tile,terrain,at,ground)
			obj.custom_aabb = AABB(Vector3(-768,-125,-768), Vector3(1536,1980,1536))
			obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	shapes.shader = ShapeShader
	add_ridge_occluders()
	Buildings.new().build(self)
	for index in 2:
		var cloud = ShaderMaterial.new()
		cloud.shader = CloudShader
		_set_params(cloud,{"detail":Detail,"layer":float(index)})
		clouds.append(cloud)
		sky_layers.append(_surface(_plane(29500),cloud,Vector3(0,1750+index*1290,0),self))
	_make_rain()
	configure(settings)

func _make_rain():
	rain = GPUParticles3D.new()
	rain.amount = 1900
	rain.lifetime = .66
	rain.local_coords = true
	rain.visibility_aabb = AABB(Vector3(-26,-21,-26), Vector3(52,48,52))
	var process = ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(22,1,22)
	process.direction = Vector3(.11,-1,.03)
	process.spread = 4
	process.gravity = Vector3(1,-9,0)
	process.initial_velocity_min = 37
	process.initial_velocity_max = 43
	rain.process_material = process
	var drop = BoxMesh.new()
	drop.size = Vector3(.009,.52,.009)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(.68,.81,.92,.26)
	drop.material = mat
	rain.draw_pass_1 = drop
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rain)

func shade(stops):
	var idx = int(phase) % 4
	var amount = smoothstep(0.,1.,phase-idx)
	return lerp(stops[idx],stops[(idx+1)%4],amount)

func configure(settings: Dictionary):
	options = settings
	weather = clampi(settings.get("weather",0),0,4)
	var time = clampi(settings.get("time",2),0,4)
	cycling = time == 4
	if not cycling: phase = float(time)
	var quality = clampi(settings.get("quality",2),0,3)
	var night = shade([0.,0.,0.,1.])
	var day = shade([0.,1.,0.,0.])
	var photo = photos[0] if photos[0] else photos[1]
	var daylight = photos[1] if photos[1] else photo
	var cloud = [0.,.83,.89,.67,.97][weather]
	var storm = float(weather == 4)
	var azimuth = shade([-.71,.46,.57,.79])
	var elevation = shade([.157,.831,.15,.43])
	var sun_dir = Vector3(sin(azimuth)*cos(elevation),sin(elevation),-cos(azimuth)*cos(elevation))
	var offset = lerpf(.613,.595,day) - azimuth/TAU
	var tint = shade([Vector3(1.07,.81,.79),Vector3(.98,1,1.08),Vector3(1.18,.75,.52),Vector3(.13,.24,.43)])
	var exposure = shade([.36,.85,.31,.075])
	var haze = shade([Color("d2bac1"),Color("a9cae6"),Color("d4b6ac"),Color("334b73")])
	var overcast = Color("869cb2").lerp(Color("344968"),storm).lerp(Color("273750"),night)
	haze = haze.lerp(overcast,cloud)
	var mist = haze.srgb_to_linear()
	var sky_params = {"has_photo": photo != null,"panorama":photo,"daylight":daylight,"blend":day,"offset":offset,"exposure":exposure,
		"sun_dir":sun_dir,"tint":tint,"haze":Vector3(mist.r,mist.g,mist.b),"cloud":cloud,"night":night,"storm":storm}
	_set_params(sky_mat,sky_params)
	var sea_light = shade([Vector3(.88,.83,.98),Vector3(1.12,1.24,1.33),Vector3(.95,.85,.85),Vector3(.18,.24,.34)])
	sea_light *= 1.0-cloud*.39-storm*.35
	_set_params(sea_mat,{"panorama":photo,"daylight":daylight,"blend":day,"offset":offset,"exposure":exposure,"sun_dir":sun_dir,"sky_tint":tint,
		"roughness":1.0+cloud*.39,"sea_light":sea_light,"cloud":cloud})
	_set_params(shapes,{"night":shade([.35,0.,.32,1.])})
	for i in 2:
		_set_params(clouds[i],{"density":cloud,"sun_dir":sun_dir,"cloud_light":Vector3(mist.r,mist.g,mist.b)*1.3,
			"shadow":Vector3(.22,.255,.37)*(1.0-.8*night-.35*cloud)*(1.0-.64*storm)})
		sky_layers[i].position.y = 1790. + i*1290.-cloud*720.
		sky_layers[i].visible = quality > i or (i == 0 and weather != 0)
	for tree_group in trees:
		tree_group.visibility_range_end = [1280,2200,3400,4900][quality]
		tree_group.multimesh.visible_instance_count = int(tree_group.multimesh.instance_count*[.33,.66,.88,1.0][quality])
	sun.look_at_from_position(sun_dir*100.,Vector3.ZERO,Vector3.UP)
	sun.shadow_enabled = settings.get("shadows",true)
	sun.light_color = shade([Color("ffe1bd"),Color("fff8eb"),Color("ffd09c"),Color("94c8ff")]).lerp(Color("c4d6e8"),cloud)
	base_energy = shade([2.37,2.29,2.8,.83])*(1.-.86*cloud)
	sun.light_energy = base_energy
	env.ambient_light_color = shade([Color("bbcbef"),Color("c2dcf7"),Color("c8d4ed"),Color("7f9dd3")])
	env.ambient_light_energy = shade([.58,.52,.57,.27])*(1.-.49*storm)
	env.fog_density = [.000104,.00023,.00038,.000755,.00049][weather]
	env.fog_light_color = haze
	env.fog_light_energy = shade([.7,.75,.63,.59])
	env.fog_sun_scatter = .074*(1.-cloud)
	rain.emitting = weather == 2 or weather == 4
	rain.visible = rain.emitting
	rain.amount_ratio = [.24,.38,.71,1.0][quality]

func tick(dt: float, camera: Camera3D):
	if cycling:
		sky_clock += dt
		if sky_clock >= .2:
			phase = fposmod(phase + 4.*sky_clock/maxf(period,4.),4.)
			sky_clock = 0.
			configure(options)
	var pos = camera.global_position
	sea.position = Vector3(pos.x,0,pos.z)
	for layer in sky_layers:
		layer.position = Vector3(pos.x,layer.position.y,pos.z)
	if rain.emitting:
		rain.position = pos + Vector3(-2,13,0)
		rain.visible = pos.y < 2000
	if weather == 4:
		lightning -= dt
		if lightning < 0.0: lightning = rng.randf_range(5.3,14.6)
		var flash = exp(-absf(lightning-.32)*23.)+.57*exp(-absf(lightning-.11)*33.)
		sun.light_energy = base_energy+flash*5.1
		env.fog_light_energy = .83+flash*2.75
