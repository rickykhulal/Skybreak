extends "res://ui/ink.gd"
var debug=false
var tuning_debug=false
var tuning_cursor=0
var map_open=false
var board_open=false
var dragging=false
var grab_offset=Vector2.ZERO
var chart
var f
var m
var c
var viewport_center=Vector2(800,450)
var colors=[RED,BLUE,GOLD]
var occupied=[]
var zoom=3800.
const NativeHUD = preload("res://ui/hud_controls.gd")
var native_hud: Control

func setup(g):
	super.setup(g)
	f=g.flight
	m=g.mission
	c=g.combat
	# Precompute the moving map once, from the same height field as collisions.
	var img=Image.create(384,384,false,Image.FORMAT_RGB8)
	for z in 384:
		for x in 384:
			var h=g.world.height_at((x-192)*48,(z-192)*48)
			var col=Color("0e2438") if h<=0 else Color("246064").lerp(Color("95ad96"),clampf(h/1250.,0.,1.))
			if h>85 and fmod(h,105)<10: col=col.lightened(.12)
			img.set_pixel(x,z,col)
	chart=ImageTexture.create_from_image(img)
	native_hud=NativeHUD.new()
	native_hud.name="NativeFlightHUD"
	add_child(native_hud)
	native_hud.setup(g)
	native_hud.set_chart(chart)

func refresh():
	if native_hud != null: native_hud.refresh_state()
	queue_redraw()

func reset():
	map_open=false
	board_open=false
	dragging=false

func preview_rect(): return Rect2(game.settings.preview_x,game.settings.preview_y,222,167)
func has_video(): return game.settings.preview and game.settings.gestures and game.input.preview!=null and Time.get_ticks_msec()-game.input.last_video<900
func handle(e):
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		if e.pressed and has_video() and preview_rect().has_point(e.position):
			dragging=true
			grab_offset=e.position-preview_rect().position
		elif dragging:
			dragging=false
			game.save_settings()
	if e is InputEventMouseMotion and dragging:
		var p=(e.position-grab_offset).clamp(Vector2(8,8),Vector2(1370,709))
		game.settings.preview_x=p.x
		game.settings.preview_y=p.y
	return dragging

func _draw():
	if game.state!="playing": return
	var mode=int(game.settings.get("hud_mode",0))
	if game.camera_mode in [0,1]: horizon()
	if mode==0:
		contacts()
		radar(Vector2(size.x*0.105,size.y*0.81),size.y*0.105)
		tracking()
	else:
		offscreen_cues(true)

func offscreen_cues(essential_only:=false):
	for unit in game.squad.units:
		if unit.hp<=0: continue
		if essential_only and not is_same(unit,game.squad.target): continue
		project(unit.pos,team_color(unit.team),unit.team)
	if m.markers.size()>0: project(m.markers[0],GOLD)

func team_color(team:int) -> Color:
	var index=clampi(team,0,2)
	var mode=int(game.settings.get("colorblind",0))
	if mode<=0: return colors[index]
	var palettes=[
		[Color("e69f00"),Color("0072b2"),Color("999999")],
		[Color("d55e00"),Color("56b4e9"),Color("f0e442")],
		[Color("aa4499"),Color("009e73"),Color("ddcc77")]
	]
	return palettes[clampi(mode-1,0,palettes.size()-1)][index]

func team_marker(p:Vector2,team:int,col:Color,radius:=9.0) -> void:
	if team==0:
		var diamond_points=PackedVector2Array([p+Vector2.UP*radius,p+Vector2.RIGHT*radius,p+Vector2.DOWN*radius,p+Vector2.LEFT*radius,p+Vector2.UP*radius])
		draw_colored_polygon(PackedVector2Array([p+Vector2.UP*radius,p+Vector2.RIGHT*radius,p+Vector2.DOWN*radius,p+Vector2.LEFT*radius]),col)
		draw_polyline(diamond_points,WHITE,1.5,true)
	elif team==1:
		draw_circle(p,radius,col)
		draw_arc(p,radius,0,TAU,24,WHITE,1.5,true)
		line(p+Vector2(-radius*.5,0),p+Vector2(radius*.5,0),WHITE,1.5)
		line(p+Vector2(0,-radius*.5),p+Vector2(0,radius*.5),WHITE,1.5)
	else:
		var triangle=PackedVector2Array([p+Vector2(0,-radius),p+Vector2(radius*.86,radius*.5),p+Vector2(-radius*.86,radius*.5)])
		draw_colored_polygon(triangle,col)
		draw_polyline(PackedVector2Array([triangle[0],triangle[1],triangle[2],triangle[0]]),WHITE,1.5,true)

func horizon():
	var look=f.pos-f.basis.z*1200
	var center=game.camera.unproject_position(look)
	var col=Color(.7,1.,.93,.85)
	# Projected world horizon in the camera's own frame.
	var tangent=Vector3(cos(f.heading),0,sin(f.heading))
	var screen_up=game.camera.global_basis.x.dot(tangent)
	var screen_down=-game.camera.global_basis.y.dot(tangent)
	var bank=atan2(screen_down,screen_up)
	var scale_px=size.y*.5/tan(deg_to_rad(game.camera.fov*.5))
	for i in range(-85,86,5):
		var d=f.pitch-deg_to_rad(i)
		if absf(d)>.19: continue
		var p=center+Vector2(0,tan(d)*scale_px).rotated(bank)
		var dx=Vector2.RIGHT.rotated(bank)
		for sign_x in [-1,1]:
			var v=dx*sign_x
			var left=p+v*89
			var right=p+v*(189 if i==0 else 151)
			line(left,right,Color(0,.057,.093,.6),4.)
			line(left,right,col,1.65)
			if i!=0: line(right,right+v.rotated(PI/2)*sign_x*signi(i)*9,col,1.5)
	var t=GOLD if c.locked else WHITE
	for h in [-1,1]:
		line(center+Vector2(h*16,0),center+Vector2(h*41,0),t,2.6)
		line(center+Vector2(0,h*16),center+Vector2(0,h*27),t,2.)
	draw_arc(center,13,0,TAU,32,t,1.8,true)
	draw_circle(center,2.5,t)
	if c.hit_flash>0:
		for i in 4:
			var v=Vector2.RIGHT.rotated(PI*.25+i*PI*.5)
			line(center+v*21,center+v*33,RED,3)
	if f.vel.length()>15:
		var p=game.camera.unproject_position(f.pos+f.vel.normalized()*900)
		if p.distance_to(center)>23:
			draw_arc(p,8,0,TAU,24,CYAN,2,true)
			for v in [Vector2.UP,Vector2.LEFT,Vector2.RIGHT]: line(p+v*8,p+v*18,CYAN,2)

func project(pos,col,team:=-1):
	var cam=game.camera
	var local=cam.to_local(pos)
	if local.z<-.1:
		var p=cam.unproject_position(pos)
		if Rect2(Vector2.ZERO,size).has_point(p): return p
	var v=Vector2(local.x,-local.y)
	if v.length_squared()<.01: v=Vector2.DOWN
	if local.z>0: v.y+=.33*local.z
	var d=v.normalized()
	var center=size*.5
	var half=size*.5-Vector2(22,22)
	var tip=center+d*minf(half.x/maxf(.001,absf(d.x)),half.y/maxf(.001,absf(d.y)))
	var b=tip-d*20
	var a=d.orthogonal()*9
	draw_colored_polygon([tip,b-a,b+d*6,b+a],col)
	if team>=0: team_marker(tip,team,col,5.0)
	return null

func contacts():
	for u in game.squad.units:
		if u.hp<=0: continue
		var p=project(u.pos,team_color(u.team),u.team)
		if p==null: continue
		var selected=is_same(game.squad.target,u)
		if selected:
			var tint=CYAN if c.locked else GOLD
			edge(p.x-25,p.y-25,50,50,tint,2.2)
			draw_arc(p,31,-PI/2,TAU*c.lock_progress-PI/2,36,tint,2.2,true)
			var lead=c.lead_point()
			if not game.camera.is_position_behind(lead):
				var q=game.camera.unproject_position(lead)
				line(p,q,Color(tint,.62),1.5)
				draw_arc(q,7,0,TAU,20,tint,2,true)
		team_marker(p,u.team,team_color(u.team),12.0 if selected else 8.0)
	if m.id==4:
		for i in mini(3,m.markers.size()):
			var pt=m.markers[i]
			if game.camera.is_position_behind(pt): continue
			var projected=game.camera.unproject_position(pt)
			var radius=game.camera.unproject_position(pt+game.camera.basis.x*game.tuning.mission.course_radius).distance_to(projected)
			if radius<=1500: draw_arc(projected,radius,0,TAU,64,GOLD if i==0 else Color(1.,.9,.65,.45),4 if i==0 else 1.6,true)
	elif m.markers and not game.slice:
		var p=project(m.markers[0],GOLD)
		if p!=null: diamond(p,16,GOLD)
func radar(center,r):
	draw_circle(center,r+8,Color(.012,.042,.067,.72))
	for j in [1.,.65,.33]: draw_arc(center,r*j,0,TAU,64,Color(.4,.78,.78,.46),1.2,true)
	for i in 36:
		var v=Vector2.UP.rotated(i*TAU/36.-f.heading)
		line(center+v*r,center+v*(r-5),WHITE,.8)
	for d in [-1,1]: line(center,center+Vector2.UP.rotated(.76*d)*r,LINE,1.2)
	plane(center,10,0,WHITE)
	for u in game.squad.units:
		var v=Vector2(u.pos.x-f.pos.x,u.pos.z-f.pos.z).rotated(-f.heading)
		var p=center+(v*r/zoom).limit_length(r-5)
		team_marker(p,u.team,team_color(u.team),4.0)
		if is_same(u,game.squad.target): diamond(p,8,GOLD)
	if m.markers:
		var v=Vector2(m.markers[0].x-f.pos.x,m.markers[0].z-f.pos.z).rotated(-f.heading)
		diamond(center+(v*r/zoom).limit_length(r-4),7,GOLD)
func tracking():
	# The movable camera preview remains available in the full HUD mode.
	if not has_video(): return
	var rectangle=preview_rect()
	draw_texture_rect(game.input.preview,rectangle,false)
	draw_rect(rectangle,CYAN,false,2.)
func missile_direction() -> String:
	var local=game.camera.to_local(c.incoming_pos)
	var parts=[]
	parts.append("REAR" if local.z>0.1 else "AHEAD")
	var depth=maxf(absf(local.z),1.0)
	if absf(local.x)/depth>.14: parts.append("RIGHT" if local.x>0.0 else "LEFT")
	if absf(local.y)/depth>.12: parts.append("HIGH" if local.y>0.0 else "LOW")
	return " ".join(parts)

func adjust_tuning(direction):
	match tuning_cursor:
		0: f.cfg.roll_rate=clampf(f.cfg.roll_rate+direction*.1,.8,3.5)
		1: f.cfg.pitch_rate=clampf(f.cfg.pitch_rate+direction*.02,.2,.8)
		2: f.cfg.yaw_rate=clampf(f.cfg.yaw_rate+direction*.02,.2,.8)
		3: f.cfg.stall_speed=clampf(f.cfg.stall_speed+direction,48,80)
		4: f.cfg.g_limits[f.level]=clampf(f.cfg.g_limits[f.level]+direction*.25,4,12)
