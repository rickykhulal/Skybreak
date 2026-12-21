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
	if mode==2:
		objective_cue()
		offscreen_cues(true)
		warnings()
		missile_cue()
		critical_status()
		damage_status()
		wingman_prompt()
		radio_subtitle()
		return
	if game.camera_mode in [0,1]: horizon()
	if mode==1:
		objective_cue()
		offscreen_cues(true)
		minimal_instruments()
		critical_status()
		damage_status()
	else:
		contacts()
		compass()
		instruments()
		radar(Vector2(166,728),111.)
		tracking()
	wingman_prompt()
	warnings()
	missile_cue()
	if map_open: map_screen()
	if board_open: board()
	if debug and OS.is_debug_build(): telemetry()
	if tuning_debug and OS.is_debug_build(): tuning_panel()
	radio_subtitle()

func wingman_prompt() -> void:
	if not game.squad.has_wingmen(): return
	var attack=game.panel.binding_label("syskey/wing_attack")+" / "+game.panel.binding_label("syspad/wing_attack")
	var cover=game.panel.binding_label("syskey/wing_cover")+" / "+game.panel.binding_label("syspad/wing_cover")
	box(420,119,760,34,SHADE)
	micro(800,142,"WINGMAN  %s   /   %s ATTACK   ·   %s COVER"%[game.squad.wingman_order.to_upper(),attack,cover],WHITE,14,1)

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

func minimal_instruments() -> void:
	box(42,754,212,104,Color(.015,.045,.072,.78))
	box(1346,754,212,104,Color(.015,.045,.072,.78))
	micro(60,779,"SPEED  /  KT",CYAN,14)
	title(148,837,str(roundi(f.speed*1.94384)),39,WHITE,1)
	micro(1364,779,"ALTITUDE  /  M",CYAN,14)
	title(1470,837,str(roundi(f.pos.y)),39,WHITE,1)
	var hull=clampf(f.hp/100.0,0.0,1.0)
	micro(800,863,"HULL  %03d%%"%roundi(f.hp),RED if hull<.35 else WHITE,14,1)
	bar(710,872,180,4,hull,RED if hull<.35 else CYAN)

func team_label(team:int) -> String:
	return ["HOSTILE","FRIENDLY","NEUTRAL"][clampi(team,0,2)]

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

func compass():
	var head=fposmod(rad_to_deg(f.heading),360.)
	var col=Color(.9,1.,.98,.86)
	box(558,27,484,65,Color(.02,.055,.09,.46))
	for i in range(-6,7):
		var d=floori(head/5.)*5+i*5
		var x=800+(d-head)*7.5
		if absf(x-800)>232 or absf(x-800)<45: continue
		var big=d%10==0
		box(x,42,2,14 if big else 8,col)
		if big: micro(x,79,{0:"N",90:"E",180:"S",270:"W"}.get(posmod(d,360),"%03d"%posmod(d,360)),WHITE,16,1)
	box(758,36,84,46,SHADE)
	edge(758,36,84,46,GOLD,1.5)
	micro(800,68,"%03d°"%posmod(roundi(head),360),GOLD,23,1)
	draw_colored_polygon([Vector2(792,84),Vector2(808,84),Vector2(800,93)],GOLD)

func horizon():
	var look=f.pos-f.basis.z*1200
	var center=game.camera.unproject_position(look)
	var col=Color(.7,1.,.93,.85)
	# Projected world horizon in the camera's own frame.
	var tangent=Vector3(cos(f.heading),0,sin(f.heading))
	var screen_up=game.camera.global_basis.x.dot(tangent)
	var screen_down=-game.camera.global_basis.y.dot(tangent)
	var bank=atan2(screen_down,screen_up)
	var scale_px=450./tan(deg_to_rad(game.camera.fov*.5))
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
			if sign_x==1: micro(right.x+10,right.y+5,str(i),col,14,0,true)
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

func instruments():
	box(37,32,444,104,SHADE)
	box(37,32,4,104,GOLD)
	micro(59,61,m.info().kind,GOLD,16)
	micro(458,61,m.annotate(),WHITE,14,2)
	para(59,95,m.objective,400,18)
	box(1310,32,252,87,SHADE)
	micro(1330,61,"SCORE",DIM,16)
	micro(1541,62,"%06d"%c.score,WHITE,21,2)
	micro(1330,98,"HULL   %03d"%ceili(f.hp),CYAN if f.hp>33 else RED,16)
	bar(1444,88,95,8,f.hp/100.,CYAN if f.hp>33 else RED)
	for i in 2:
		var x=[262,1184][i]
		var num=f.speed*1.94384 if i==0 else f.pos.y
		box(x,390,154,104,SHADE)
		box(x+151*(1-i),390,3,104,CYAN)
		micro(x+77,416,"SPEED  KT" if i==0 else "ALT  M",CYAN,15,1)
		title(x+77,478,str(roundi(num)),57,WHITE,1)
		var dx=x+169 if i==0 else x-15
		for j in range(-8,9):
			var y=442+j*16+fmod(num,10)*1.6
			var l=17 if (floori(num/10)-j)%5==0 else 8
			line(Vector2(dx,y),Vector2(dx+l*(1-i*2),y),WHITE,2)
		var sub="PWR  %d%%"%roundi(f.throttle*100) if i==0 else "AGL  %d"%roundi(f.pos.y-game.world.height_at(f.pos.x,f.pos.z))
		micro(x+77,523,sub,WHITE,17,1,true)
		bar(x,537,154,5,f.throttle if i==0 else f.fuel,GOLD if i==0 else CYAN)
	micro(340,573,"%+.1f G"%f.g,WHITE,16,1,true)
	micro(1261,573,"FUEL  %d%%"%roundi(f.fuel*100),WHITE,16,1,true)
	box(1292,778,270,88,SHADE)
	for i in 3:
		var v=[c.ammo,c.missiles,c.flares][i]
		var x=1338+88*i
		micro(x,807,["GUN","MSL","FLR"][i],GOLD if int(game.input.use_missile)==i else DIM,16,1)
		title(x,850,str(v),39,WHITE if v else RED,1)
	if c.locked or game.squad.target:
		var col=CYAN if c.locked else GOLD
		box(685,728,230,47,SHADE)
		micro(800,757,"LOCKED   /   F" if c.locked else "ACQUIRING   %d%%"%int(100*c.lock_progress),col,17,1)
		bar(685,773,230,4,c.lock_progress,col)
	if game.camera_mode!=1:
		micro(800,857,"R   TARGET      F   MISSILE      C   FLARE      V   VIEW      F1   HELP",WHITE,15,1,true)
	if f.gear or f.boost or f.grounded: micro(800,810,"ON RUNWAY" if f.grounded else ("GEAR DOWN" if f.gear else "BOOST"),GOLD,18,1,true)

func objective_cue() -> void:
	# Minimal and Off retain the current objective so the pilot can fly without
	# carrying the full instrument stack.
	box(42,32,444,92,SHADE)
	box(42,32,4,92,GOLD)
	micro(59,59,m.info().kind,GOLD,15)
	para(59,91,m.objective,400,17)

func project(pos,col,team:=-1):
	var cam=game.camera
	var local=cam.to_local(pos)
	if local.z<-.1:
		var p=cam.unproject_position(pos)
		if Rect2(65,97,1470,703).has_point(p): return p
	var v=Vector2(local.x,-local.y)
	if v.length_squared()<.01: v=Vector2.DOWN
	if local.z>0: v.y+=.33*local.z
	var d=v.normalized()
	var tip=viewport_center+d*minf(744./maxf(.001,absf(d.x)),366./maxf(.001,absf(d.y)))
	var b=tip-d*20
	var a=d.orthogonal()*9
	draw_colored_polygon([tip,b-a,b+d*6,b+a],col)
	if team>=0: team_marker(tip,team,col,5.0)
	return null

func contacts():
	occupied.assign([Rect2(220,305,226,278),Rect2(1153,305,226,278),Rect2(1280,762,286,125),Rect2(35,31,452,110),Rect2(1300,24,279,152),Rect2(38,598,256,277)])
	for u in game.squad.units:
		if u.hp<=0: continue
		var clr=team_color(u.team)
		var p=project(u.pos,clr,u.team)
		if p==null: continue
		var dist=f.pos.distance_to(u.pos)
		var selected=is_same(game.squad.target,u)
		if selected:
			var t=CYAN if c.locked else GOLD
			edge(p.x-29,p.y-29,58,58,t,2.4)
			draw_arc(p,37,-PI/2,TAU*c.lock_progress-PI/2,42,t,2.5,true)
			var lead=c.lead_point()
			if not game.camera.is_position_behind(lead):
				var q=game.camera.unproject_position(lead)
				line(p,q,Color(t,.62),1.5)
				draw_arc(q,8,0,TAU,24,t,2,true)
		team_marker(p,u.team,clr,14.0 if selected else 10.0)
		var at=p+Vector2(21,-66 if selected else -58)
		at.x=clampf(at.x,32,1372)
		var r=Rect2(at,Vector2(190,58))
		var original=r.position
		for k in 24:
			var busy=false
			for other in occupied:
				if other.intersects(r): busy=true; break
			if not busy: break
			var shift=(1+int(k/2))*51
			r.position.y=clampf(original.y+shift*(1 if k%2 else -1),100,737)
			if k==9: r.position.x=clampf(p.x-206,32,1372)
		occupied.append(r)
		var a=r.position
		line(p+Vector2(6,-6),a+Vector2(2,41),Color(clr,.78),1.3)
		draw_rect(r,Color(.015,.041,.07,.79))
		micro(a.x+8,a.y+19,team_label(u.team),clr,14)
		micro(a.x+181,a.y+19,("%.1f KM"%(dist*.001)) if dist>=1000 else ("%d M"%dist),WHITE,14,2)
		micro(a.x+8,a.y+39,u.name+"  /  "+u.kind.to_upper(),DIM,13)
		bar(a.x+8,a.y+47,173,5,u.hp/u.max_hp,clr)
	if m.id==4:
		for i in mini(3,m.markers.size()):
			var pt=m.markers[i]
			if game.camera.is_position_behind(pt):
				if i==0: project(pt,GOLD)
				continue
			var projected=game.camera.unproject_position(pt)
			var radius=game.camera.unproject_position(pt+game.camera.basis.x*game.tuning.mission.course_radius).distance_to(projected)
			if radius>1500: continue
			var clr=GOLD if i==0 else Color(1.,.9,.65,.45)
			draw_arc(projected,radius,0,TAU,80,clr,5 if i==0 else 2,true)
			if i==0: micro(projected.x,projected.y-radius-12,"GATE %02d   %d M"%[m.stage+1,f.pos.distance_to(pt)],GOLD,17,1,true)
	elif m.markers and not game.slice:
		var p=project(m.markers[0],GOLD)
		if p!=null:
			diamond(p,21,GOLD)
			if m.id in [1,6]: micro(p.x,p.y+48,"RELAY" if m.id==1 else "RUNWAY",GOLD,16,1,true)

func radar(center,r):
	draw_circle(center,r+9,Color(.012,.042,.067,.79))
	for j in [1.,.65,.33]: draw_arc(center,r*j,0,TAU,80,Color(.4,.78,.78,.58),1.3,true)
	for i in 36:
		var v=Vector2.UP.rotated(i*TAU/36.-f.heading)
		line(center+v*r,center+v*(r-6),WHITE,1.)
		if i%9==0: micro(center.x+v.x*(r-16),center.y+v.y*(r-16)+5,["N","E","S","W"][int(i/9)],GOLD,14,1)
	for d in [-1,1]: line(center,center+Vector2.UP.rotated(.76*d)*r,LINE,1.5)
	plane(center,12,0,WHITE)
	for u in game.squad.units:
		var v=Vector2(u.pos.x-f.pos.x,u.pos.z-f.pos.z).rotated(-f.heading)
		var p=center+(v*r/zoom).limit_length(r-5)
		team_marker(p,u.team,team_color(u.team),5.0)
		if is_same(u,game.squad.target): diamond(p,10,GOLD)
	if m.markers:
		var v=Vector2(m.markers[0].x-f.pos.x,m.markers[0].z-f.pos.z).rotated(-f.heading)
		diamond(center+(v*r/zoom).limit_length(r-4),8,GOLD)
	micro(center.x,880,"RADAR   /   3.8 KM",WHITE,15,1,true)

func tracking():
	var r=game.input
	var active=r.status=="tracking"
	var text="KEYBOARD" if r.status in ["offline","disabled"] else r.status.to_upper().replace("_"," ")
	if active: text=r.packet.gesture.to_upper()+"   %d%%"%roundi(r.packet.confidence*100)
	if r.status=="calibrating": text="CALIBRATING  %02d%%"%int(r.packet.cal*100)
	box(1310,127,252,42,SHADE)
	draw_circle(Vector2(1329,148),4.5,CYAN if active else GOLD)
	micro(1346,154,text,WHITE,16)
	if has_video():
		var rect=preview_rect()
		draw_texture_rect(r.preview,rect,false)
		draw_rect(rect,CYAN if active else GOLD,false,2.)
		box(rect.position.x,rect.position.y,50,21,SHADE)
		micro(rect.position.x+7,rect.position.y+16,"LIVE",CYAN,14)

func warnings():
	var alerts=[]
	if c.incoming: alerts.append("MISSILE INCOMING    /    %s    /    C"%missile_direction())
	if c.hurt>.14: alerts.append("AIRFRAME HIT    /    HULL %d%%"%roundi(f.hp))
	if not f.grounded:
		var a=f.pos+f.vel*1.75
		if a.y<game.world.height_at(a.x,a.z)+55 and not f.gear: alerts.append("PULL UP")
		if f.stall: alerts.append("STALL")
	if f.fuel<.15: alerts.append("LOW FUEL")
	if game.controls.get("assist",false): alerts.append("HAND LOST    /    LEVEL HOLD")
	elif game.input.status=="lost": alerts.append("HAND LOST    /    MANUAL")
	if game.input.status!="offline" and not game.input.packet.get("light",true): alerts.append("LOW LIGHT")
	for i in mini(3,alerts.size()):
		box(608,116+i*42,384,38,Color(.38,.04,.026,.86))
		micro(800,142+i*42,alerts[i],WHITE,18,1)
	if game.notice_time>0:
		var w=maxf(260,BODY.get_string_size(game.notice,HORIZONTAL_ALIGNMENT_LEFT,-1,20).x+48)
		box(800.-w*.5,228,w,41,SHADE)
		label(800,255,game.notice,20,GOLD,BODY,1)

func missile_direction() -> String:
	var local=game.camera.to_local(c.incoming_pos)
	var parts=[]
	parts.append("REAR" if local.z>0.1 else "AHEAD")
	var depth=maxf(absf(local.z),1.0)
	if absf(local.x)/depth>.14: parts.append("RIGHT" if local.x>0.0 else "LEFT")
	if absf(local.y)/depth>.12: parts.append("HIGH" if local.y>0.0 else "LOW")
	return " ".join(parts)

func missile_cue() -> void:
	if not c.incoming: return
	var point=project(c.incoming_pos,RED)
	if point==null: return
	draw_arc(point,17.0,0.0,TAU,32,RED,2.8,true)
	draw_arc(point,24.0,0.0,TAU,32,Color(RED,.58),1.2,true)
	micro(point.x,point.y+35.0,"MISSILE",RED,14,1,true)

func critical_status() -> void:
	var target=game.squad.target
	if target.is_empty() and not c.locked: return
	var state="WEAPON LOCK" if c.locked else "TARGET SELECTED"
	var target_name=str(target.get("name","CONTACT")) if not target.is_empty() else "CONTACT"
	box(624,265,352,48,Color(.015,.045,.072,.9))
	edge(624,265,352,48,CYAN if c.locked else GOLD,1.5)
	micro(800,295,state+"    /    "+target_name,CYAN if c.locked else GOLD,17,1,true)
	if c.locked: bar(642,303,316,3,1.0,CYAN)

func damage_status() -> void:
	if c.hurt<=.14 and f.hp>35.0: return
	var critical=f.hp<=35.0
	var text="HULL CRITICAL" if critical else "AIRFRAME DAMAGED"
	box(624,325,352,42,Color(.18,.025,.02,.92))
	edge(624,325,352,42,RED,1.5)
	micro(800,352,text+"    /    %d%%"%roundi(f.hp),WHITE,16,1,true)

func radio_subtitle() -> void:
	if not bool(game.settings.get("subtitles",true)) or game.sound.subtitle_line.is_empty(): return
	box(400,700,800,86,Color(.012,.035,.06,.88))
	edge(400,700,800,86,Color(.47,.8,.79,.62),1.0)
	micro(424,724,"RADIO  /  FLIGHT CONTROL",GOLD,13)
	para(424,752,game.sound.subtitle_line,752,19,WHITE)

func map_coords(pos): return Vector2(800,450)+Vector2(pos.x,pos.z).limit_length(9300)*365./9216.
func map_screen():
	box(0,0,1600,900,Color(.012,.043,.076,.91))
	title(76,134,"SECTOR MAP",62)
	micro(79,180,"NORTHSTAR    /    18.4 KM",GOLD,16)
	var r=Rect2(435,85,730,730)
	draw_texture_rect(chart,r,false)
	draw_rect(r,LINE,false,2)
	for i in 10:
		var d=i*73
		box(435+d,85,1,730,LINE)
		box(435,85+d,730,1,LINE)
	for v in [[Vector3.ZERO,"RUNWAY"],[Vector3(2200,0,-3500),"RELAY"],[Vector3(1150,0,-900),"HARBOR"]]:
		var at=map_coords(v[0]); micro(at.x+10,at.y+6,v[1],DIM,13,0,true)
	for point in m.markers: diamond(map_coords(point),10,GOLD)
	for u in game.squad.units:
		var at=map_coords(u.pos)
		team_marker(at,u.team,team_color(u.team),6.0)
	plane(map_coords(f.pos),16,f.heading,WHITE)
	var legend_colors=[team_color(0),team_color(1),GOLD,WHITE]
	for i in 4: micro(80,301+i*40,["HOSTILE","FRIENDLY","UNKNOWN / GOAL","YOUR AIRCRAFT"][i],legend_colors[i],16)
	micro(80,797,"M   CLOSE MAP",WHITE,17)
	if absf(f.pos.x)>9216 or absf(f.pos.z)>9216: micro(800,855,"BEYOND CHARTED AREA",GOLD,18,1)

func board():
	box(331,139,938,637,Color(.013,.045,.078,.97))
	title(390,235,m.full_name().to_upper(),65)
	micro(390,281,m.annotate(),GOLD,20)
	para(390,325,m.objective,829,21)
	var rows=[["HULL",f.hp],["ENGINE",100.*f.engine],["WINGS",100.*f.wing],["BOOST",100.*f.reserve]]
	for i in rows.size():
		var y=434+i*56
		micro(390,y,rows[i][0],DIM,17)
		bar(501,y-13,181,9,rows[i][1]/100.,CYAN)
		micro(746,y,"%d%%"%rows[i][1],WHITE,16,2)
	micro(852,435,"SCORE       %06d"%c.score,WHITE,20)
	micro(852,492,"DOWNED      %06d"%c.kills,WHITE,20)
	micro(852,548,"TIME     %02d:%02d"%[int(m.time/60),int(m.time)%60],WHITE,20)
	micro(390,709,"TAB   CLOSE      /      M   MAP",DIM,17)

func telemetry():
	var r=game.input
	var p=r.packet
	var latency="--" if r.status in ["offline","disabled","port busy"] else "%.1f ms"%r.latency
	box(38,158,436,203,SHADE)
	var rows=["FPS  %d    /    3D  %d%%"%[Engine.get_frames_per_second(),game.settings.scale*100],"CAPTURE TO PHYSICS   "+latency,"TRACKER   "+r.status.to_upper(),"ROLL %+0.2f   PITCH %+0.2f   YAW %+0.2f"%[p.get("roll",0),p.get("pitch",0),p.get("yaw",0)],"THROTTLE %+.2f  /  SEQ %d"%[p.get("throttle",0),p.get("seq",0)],"AOA %.1f DEG  /  ENGINE %d%%"%[rad_to_deg(f.aoa),f.engine*100]]
	for i in rows.size(): micro(54,187+i*29,rows[i],CYAN if i<2 else WHITE,16)

func adjust_tuning(direction):
	match tuning_cursor:
		0: f.cfg.roll_rate=clampf(f.cfg.roll_rate+direction*.1,.8,3.5)
		1: f.cfg.pitch_rate=clampf(f.cfg.pitch_rate+direction*.02,.2,.8)
		2: f.cfg.yaw_rate=clampf(f.cfg.yaw_rate+direction*.02,.2,.8)
		3: f.cfg.stall_speed=clampf(f.cfg.stall_speed+direction,48,80)
		4: f.cfg.g_limits[f.level]=clampf(f.cfg.g_limits[f.level]+direction*.25,4,12)

func tuning_panel():
	var labels=["ROLL RATE","PITCH RATE","YAW RATE","STALL SPEED","%s G LIMIT"%[ ["ARCADE","NORMAL","REALISTIC"][f.level] ]]
	var values=["%.2f rad/s"%f.cfg.roll_rate,"%.2f rad/s"%f.cfg.pitch_rate,"%.2f rad/s"%f.cfg.yaw_rate,"%.0f m/s"%f.cfg.stall_speed,"%.2f g"%f.cfg.g_limits[f.level]]
	box(1117,149,445,290,Color(.012,.033,.052,.94))
	edge(1117,149,445,290,GOLD,1.5)
	micro(1140,179,"DEBUG TUNING  /  F4 CLOSE",GOLD,16)
	for i in labels.size():
		var y=220+i*39
		var selected=i==tuning_cursor
		if selected: box(1130,y-23,417,32,Color(.12,.22,.27,.9))
		micro(1144,y,labels[i],WHITE if selected else DIM,15)
		micro(1520,y,values[i],CYAN if selected else WHITE,15,2)
	micro(1140,421,"UP / DOWN SELECT     LEFT / RIGHT ADJUST",DIM,12)
