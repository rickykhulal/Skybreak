extends RefCounted
var game
var mat = ShaderMaterial.new()
const ADAPTER_TYPE_OTHER = 0
const ADAPTER_TYPE_INTEGRATED = 1
const ADAPTER_TYPE_DISCRETE = 2
const ADAPTER_TYPE_CPU = 4

static func recommend_quality(adapter_type: int, processor_count: int, physical_memory_bytes: int) -> int:
	# Keep integrated and unknown hardware conservative. Owners can always raise the preset.
	var cores = maxi(1, processor_count)
	var has_eight_gib = physical_memory_bytes >= 8 * 1024 * 1024 * 1024
	var has_sixteen_gib = physical_memory_bytes >= 16 * 1024 * 1024 * 1024
	if adapter_type == ADAPTER_TYPE_DISCRETE:
		return 2 if cores >= 4 and has_eight_gib else 1
	if adapter_type == ADAPTER_TYPE_INTEGRATED:
		return 1 if cores >= 6 and has_sixteen_gib else 0
	if adapter_type == ADAPTER_TYPE_OTHER:
		return 1 if cores >= 8 and has_sixteen_gib else 0
	if adapter_type == ADAPTER_TYPE_CPU:
		return 0
	return 0

static func detect_first_run_quality() -> int:
	var memory = OS.get_memory_info()
	return recommend_quality(
		RenderingServer.get_video_adapter_type(),
		OS.get_processor_count(),
		int(memory.get("physical", 0))
	)

func setup(g):
	game=g
	mat.shader=preload("res://ui/post.gdshader")
	var rect=ColorRect.new()
	rect.material=mat
	rect.mouse_filter=Control.MOUSE_FILTER_IGNORE
	game.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	apply()

func preset(index):
	var s=game.settings
	s.quality=index
	s.scale=[.56,.74,.90,1.0][index]
	s.shadows=index>0
	s.ssao=index>=2
	s.bloom=index>0
	s.grain=index>=2
	s.blur=index>=2
	s.lens=index>0

func apply():
	var s=game.settings
	var view=game.get_viewport()
	view.scaling_3d_scale=clampf(s.scale,0.45,1)
	view.scaling_3d_mode=[Viewport.SCALING_3D_MODE_BILINEAR,Viewport.SCALING_3D_MODE_FSR,Viewport.SCALING_3D_MODE_FSR2][clampi(int(s.upscaler),0,2)]
	view.fsr_sharpness=0.16
	view.screen_space_aa=[Viewport.SCREEN_SPACE_AA_DISABLED,Viewport.SCREEN_SPACE_AA_FXAA,Viewport.SCREEN_SPACE_AA_SMAA][clampi(int(s.antialiasing),0,2)]
	view.use_occlusion_culling=true
	Engine.max_fps=int(s.fps)
	game.world.configure(s)
	var env=game.world.env
	env.ssao_enabled=s.ssao
	env.glow_enabled=s.bloom
	env.glow_intensity=.41
	env.glow_bloom=.025
	env.glow_hdr_threshold=1.35
	env.tonemap_mode=Environment.TONE_MAPPER_ACES if s.tonemap else Environment.TONE_MAPPER_LINEAR
	game.world.sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if s.quality>=2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	mat.set_shader_parameter("grain",.022 if s.grain else 0.)

func tick(_dt):
	var cam=game.camera
	var f=game.flight
	var u=game.world.sun.global_basis.z
	var on=game.state=="playing"
	var rush=float(on and f.boost)
	var flare=0.
	if game.settings.lens and -cam.global_basis.z.dot(u)>.56:
		var uv=cam.unproject_position(cam.global_position+u*10000.)/game.get_viewport().get_visible_rect().size
		mat.set_shader_parameter("sun",uv)
		flare=clampf((.67-uv.distance_to(Vector2(.5,.5)))*2.,0.,1.)*game.world.sun.light_energy*.19
	mat.set_shader_parameter("flare",0.0 if game.settings.get("reduce_flashing",false) else flare)
	mat.set_shader_parameter("rush",rush)
	var flash_limit=0.32 if game.settings.get("reduce_flashing",false) else 0.74
	mat.set_shader_parameter("stress",clampf((f.g-4.)*.135,0,flash_limit) if on else 0.)
	mat.set_shader_parameter("redout",clampf((-f.g-1.)*.16+game.combat.hurt*.58,0,flash_limit) if on else 0.)
	mat.set_shader_parameter("blur",(rush*.9+absf(f.rates.y)*.23) if on and game.settings.blur else 0.)
	var heat_uv=Vector2(2.,2.)
	var heat=0.
	if on and game.camera_mode==0 and is_instance_valid(game.player) and game.player.visible:
		var exhausts=game.player.get_meta("exhausts",PackedVector3Array())
		var size=game.get_viewport().get_visible_rect().size
		var center=Vector2.ZERO
		var count=0
		for exhaust in exhausts:
			var point=game.player.global_transform*exhaust
			if game.camera.is_position_behind(point): continue
			center+=game.camera.unproject_position(point)
			count+=1
		if count>0 and size.x>0. and size.y>0:
			heat_uv=(center/float(count))/size
			heat=clampf(pow(float(f.throttle),3.)*.22+float(f.boost)*.48,0.,.68)
	mat.set_shader_parameter("heat_uv",heat_uv)
	mat.set_shader_parameter("heat",heat)
	var canopy_rain=game.state=="playing" and game.camera_mode==1 and game.settings.weather in [2,4]
	mat.set_shader_parameter("canopy_rain",.72 if canopy_rain else 0.)
