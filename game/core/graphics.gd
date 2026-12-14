extends RefCounted
var game
var mat = ShaderMaterial.new()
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
	mat.set_shader_parameter("flare",flare)
	mat.set_shader_parameter("rush",rush)
	mat.set_shader_parameter("stress",clampf((f.g-4.)*.135,0,.74) if on else 0.)
	mat.set_shader_parameter("redout",clampf((-f.g-1.)*.16+game.combat.hurt*.58,0,.88) if on else 0.)
	mat.set_shader_parameter("blur",(rush*.9+absf(f.rates.y)*.23) if on and game.settings.blur else 0.)
