extends SceneTree
## Headless asset validation. Optional -- --photo requests a rendered study in user://.

const Fleet = preload("res://art/fleet.gd")

func _initialize():
	_check.call_deferred()

func _check():
	var fleet = Fleet.new()
	for kind in Fleet.TYPES+["Unknown"]:
		var model = fleet.make(kind,1)
		var near_count = 0
		var far_count = 0
		var heat_hazes: Array = []
		for child in model.get_children():
			var triangles = child.mesh.surface_get_array_len(0)/3
			if child.name=="Distant":
				far_count += triangles
			else:
				near_count += triangles
			assert(child.mesh.get_aabb().size.is_finite())
			if child.name.begins_with("HeatHaze"):
				heat_hazes.append(child)
		assert(heat_hazes.size()==model.get_meta("exhausts").size(),kind+" has one heat-haze envelope per exhaust")
		for haze in heat_hazes:
			assert(not haze.visible,kind+" heat haze is hidden at idle")
			assert(is_zero_approx(float(haze.get_instance_shader_parameter("effect_strength"))),kind+" idle strength is zero")
			assert(haze.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,kind+" heat haze does not cast shadows")
			assert(haze.mesh.surface_get_material(0).shader==Fleet.HEAT_HAZE,kind+" heat haze uses its dedicated shader")
		assert(far_count>0 and far_count<near_count)
		fleet.animate(model,0.016,{"yaw":1.0,"pitch":1.0,"roll":1.0,"boost":true},1.0,1.0)
		for haze in heat_hazes:
			assert(haze.visible,kind+" heat haze is enabled during boost")
			assert(is_equal_approx(float(haze.get_instance_shader_parameter("effect_strength")),1.0),kind+" boost uses full heat-haze strength")
			assert(haze.scale.x<=1.001 and haze.scale.z<=1.121,kind+" heat haze remains bounded around exhaust")
		fleet.animate(model,0.0,{},0.0,0.65)
		for haze in heat_hazes:
			assert(haze.visible,kind+" heat haze is enabled at high throttle")
			assert(is_equal_approx(float(haze.get_instance_shader_parameter("effect_strength")),0.5),kind+" heat haze strength follows throttle")
		fleet.animate(model,0.0,{},0.0,0.30)
		for haze in heat_hazes:
			assert(not haze.visible,kind+" heat haze stays off below threshold")
			assert(is_zero_approx(float(haze.get_instance_shader_parameter("effect_strength"))),kind+" below-threshold strength is zero")
		fleet.animate(model,0.016,{"yaw":1.0,"pitch":1.0,"roll":1.0,"boost":true},1.0,1.0)
		if kind in ["Kestrel","Wasp","Vector","Talon"]:
			var body_colors: PackedColorArray = model.get_node("Body").mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			var panel_seam_vertices = 0
			for color in body_colors:
				if absf(color.r-Fleet.SEAM.r)<0.01 and absf(color.g-Fleet.SEAM.g)<0.01 and absf(color.b-Fleet.SEAM.b)<0.01:
					panel_seam_vertices += 1
			assert(panel_seam_vertices >= 500, kind+" full-detail fuselage has three access-panel seams")
		if kind=="Kestrel":
			assert(model.get_node("Left").rotation.x>0 and model.get_node("Right").rotation.x<0)
			assert(abs(model.get_node("Rudder").rotation.y)>0.1)
			assert(model.get_node("Gear").visible and model.get_node("Plume").scale.z>3.0)
			assert(model.get_meta("wingtips").size()==2 and model.get_meta("exhausts").size()==2)
			var other = fleet.make(kind,1)
			assert(other.get_node("Body").mesh==model.get_node("Body").mesh)
			assert(not other.get_node("Gear").visible)
			fleet.animate(model,0.0,{"boost":true},0.0,0.0)
			assert(model.get_node("HeatHaze0").visible and not other.get_node("HeatHaze0").visible)
			assert(is_equal_approx(float(model.get_node("HeatHaze0").get_instance_shader_parameter("effect_strength")),1.0))
			assert(is_zero_approx(float(other.get_node("HeatHaze0").get_instance_shader_parameter("effect_strength"))))
			other.free()
		elif kind=="Manta":
			assert(abs(model.get_node("Rotor").rotation.y)>0.1)
		elif kind=="Courier":
			assert(abs(model.get_node("Prop").rotation.z)>0.1)
		print(model.name, "   near / far triangles   ",near_count," / ",far_count)
		model.free()
	if "--photo" in OS.get_cmdline_user_args():
		await _photo(fleet)
	print("Fleet checks passed")
	quit(0)

func _photo(fleet):
	var camera = Camera3D.new()
	root.add_child(camera)
	camera.fov = 37
	var world = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	world.environment = env
	root.add_child(world)
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55,150,0)
	sun.light_energy = 1.68
	sun.shadow_enabled = true
	root.add_child(sun)
	for name in Fleet.TYPES:
		var subject = fleet.make(name,1 if name in ["Kestrel","Courier"] else 0)
		root.add_child(subject)
		fleet.animate(subject,0.017,{"boost":false},0.0,0.7)
		for angle in [0,1] if name=="Kestrel" else [0]:
			var scale = 1.0
			if name=="Atlas": scale = 2.38
			if name=="Leviathan": scale = 6.5
			if name=="Courier": scale = 1.8
			camera.position = (Vector3(13,7,-11) if angle==0 else Vector3(-2,5,17))*scale
			camera.look_at(Vector3(0,3.5,0) if name=="Spire" else Vector3.ZERO,Vector3.UP)
			for i in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			var path = "user://air_"+name+str(angle)+".png"
			root.get_texture().get_image().save_png(path)
			print(ProjectSettings.globalize_path(path))
		subject.free()
