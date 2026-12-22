extends "res://ui/ink.gd"
# Retained hit regions share the exact drawing coordinates of the menu.
var page="home"
var history=[]
var choice=0
var cursor=0
var items=[]
var elapsed=0.
var sliding=""
var slide_rect=Rect2()
var section=0
var focus_was_mouse=false
var hover=Vector2(-1,-1)
var binding_target=""
var s
var startup_splash_pending=true
var launch_pending=false
var splash_elapsed=0.0
var control_screens=preload("res://ui/control_screens.gd").new()
const OPTIONS={"quality":["Low","Medium","High","Ultra"],"upscaler":["Bilinear","FSR 1","FSR 2"],"antialiasing":["Off","FXAA","SMAA"],"time":["Dawn","Noon","Sunset","Night","Cycle"],"weather":["Clear","Overcast","Rain","Fog","Storm"],"difficulty":["Arcade","Normal","Realistic"],"fps":[30,45,60,75,90,120,144]}
const SLIDERS={"roll":[.25,2.],"pitch":[.25,2.],"yaw":[.25,2.],"scale":[.5,1.],"dead_zone":[0.,.4],"response_curve":[.5,2.],"camera_fov":[55.,78.],"shake_strength":[0.,1.],"master":[0.,1.],"music":[0.,1.],"sfx":[0.,1.],"ui_scale":[.8,1.3]}
const CONTROL_FIELDS=[["Mouse aim","mouse_aim"],["Invert pitch","pitch_invert"],["Controller dead zone","dead_zone"],["Response curve","response_curve"],["Camera FOV","camera_fov"],["Shake strength","shake_strength"],["VSync","vsync"]]
const KEY_AXIS_SLOTS=["pitch_negative","pitch_positive","roll_negative","roll_positive","yaw_negative","yaw_positive","throttle_negative","throttle_positive"]
const KEY_AXIS_LABELS=["Pitch down","Pitch up","Roll left","Roll right","Yaw left","Yaw right","Throttle down","Throttle up"]
const AXIS_SLOTS=["pitch","roll","yaw","throttle"]
const AXIS_LABELS=["Pitch axis","Roll axis","Yaw axis","Throttle axis"]
const ACTION_SLOTS=["gun","missile","lock","flare","boost","gear","prev","next"]
const ACTION_LABELS={"gun":"Fire guns","missile":"Launch missile","lock":"Lock target","flare":"Release flares","boost":"Boost","gear":"Landing gear","prev":"Previous weapon","next":"Next weapon"}
const SYSTEM_SLOTS=["pause","camera","map","board","calibrate","preview","fullscreen","bomb","help","wing_attack","wing_cover"]
const SYSTEM_LABELS={"pause":"Pause flight","camera":"Change view","map":"Toggle map","board":"Mission board","calibrate":"Calibrate hand input","preview":"Camera preview","fullscreen":"Fullscreen","bomb":"Drop bomb","help":"Controls help","wing_attack":"Wingman attack","wing_cover":"Wingman cover"}
const FIELDS=[[["Quality","quality"],["3D upscaler","upscaler"],["Anti-aliasing","antialiasing"],["Render scale","scale"],["Frame cap","fps"],["Time of day","time"],["Weather","weather"],["Sun shadows","shadows"],["Ambient occlusion","ssao"],["Bloom","bloom"],["Motion blur","blur"],["Tone mapping","tonemap"],["Lens flare","lens"],["Film grain","grain"],["Camera shake","shake"]],[["Flight model","difficulty"],["Gesture input","gestures"],["Camera preview","preview"],["Roll sensitivity","roll"],["Pitch sensitivity","pitch"],["Yaw sensitivity","yaw"]],[["Master","master"],["Music","music"],["Flight + radio","sfx"]]]

func setup(g):
	super.setup(g)
	s=g.settings
	control_screens.setup(self)
	add_child(control_screens)

func _process(delta):
	if page=="splash":
		splash_elapsed+=delta
		if splash_elapsed>=1.15:
			show_page("home")

func show_page(p,remember=false):
	if p=="home" and startup_splash_pending and not game.testing:
		p="splash"
		startup_splash_pending=false
		splash_elapsed=0.0
	if p!="loading": launch_pending=false
	if remember: history.append([page,cursor])
	else: history.clear()
	page=p
	binding_target=""
	cursor=0
	if p=="bindings_gamepad": cursor=1
	elif p=="bindings_system": cursor=2
	elapsed=0.
	sliding=""
	items.clear()
	focus_was_mouse=false
	queue_redraw()
	control_screens.sync()

func back():
	if page=="loading": launch_pending=false
	if history:
		var last=history.pop_back()
		page=last[0]
		cursor=last[1]
		items.clear()
		elapsed=0.
		control_screens.sync()
	elif game.state=="pause": game.resume_game()
	elif game.state=="result": game.home()
	elif page=="home": show_page("quit",true)

func toggle_help():
	if page=="help":
		back()
		if page=="pause": game.resume_game()
	else: show_page("help",true)

func change(k,direction=1):
	if k in SLIDERS: s[k]=clampf(s[k]+direction*.05,SLIDERS[k][0],SLIDERS[k][1])
	elif k in OPTIONS:
		var values=OPTIONS[k]
		var n=values.find(int(s[k])) if k=="fps" else int(s[k])
		n=posmod(n+direction,values.size())
		if k=="quality": game.graphics.preset(n)
		else: s[k]=values[n] if k=="fps" else n
	else: s[k]=not s[k]
	game.graphics.apply()
	if k=="vsync": game.apply_sync_settings()
	game.save_settings()

func activate(key,direction=1):
	game.sound.play_event("click")
	if key.begins_with("bind/"):
		binding_target=key.substr(5)
		queue_redraw()
		return
	var value=key.get_slice("/",1)
	match key.get_slice("/",0):
		"brief":
			var requested=int(value)
			if requested < 6 and not game.testing and not game.pilot.campaign.is_unlocked(requested):
				game.notify("Complete the previous mission first")
				return
			choice=requested; show_page("briefing",true)
		"fly": launch_sortie()
		"next": choice=game.mission.id+1; show_page("briefing",true)
		"again": game.start(game.mission.id)
		"retry": game.retry_sortie()
		"resume": game.resume_game()
		"home": game.home()
		"end": game.finish(true,"Sortie ended by pilot")
		"exit": game.shutdown()
		"back": back()
		"buy":
			if game.pilot.buy(value):
				game.fit_player()
				game.notify(value.capitalize()+" equipped")
			else: game.notify("Upgrade at maximum" if game.pilot.level_of(value)==4 else "Insufficient credits")
		"set": change(value,direction)
		"section": section=int(value); cursor=section; items.clear()
		"calibrate": game.calibrate()
		"bindings": show_page("bindings",true)
		"bindings_keyboard": show_page("bindings_keyboard",true)
		"bindings_gamepad": show_page("bindings_gamepad",true)
		"bindings_system": show_page("bindings_system",true)
		"reset_keyboard": reset_bindings("key")
		"reset_gamepad": reset_bindings("pad")
		"reset_system": reset_bindings("system")
		_: show_page(key,true)
	control_screens.rebuild()

func launch_sortie():
	if launch_pending: return
	launch_pending=true
	show_page("loading",true)
	await get_tree().create_timer(0.35).timeout
	if launch_pending and page=="loading":
		launch_pending=false
		game.start(choice)

func reset_bindings(device):
	var defaults=game.input.DEFAULT_BINDINGS
	var groups=["keyboard_axes","keyboard_actions"] if device=="key" else (["pad_axes","pad_actions"] if device=="pad" else ["system_keys","system_pad"])
	for group in groups: s.bindings[group]=defaults[group].duplicate(true)
	game.save_settings()
	var device_name="Keyboard" if device=="key" else ("Gamepad" if device=="pad" else "System")
	game.notify("%s bindings restored"%device_name)
	queue_redraw()

func binding_label(target):
	var parts=target.split("/")
	if parts.size()!=2: return "BIND"
	var device=parts[0]
	var slot=parts[1]
	if device=="syskey":
		var code=int(s.bindings.system_keys[slot])
		return OS.get_keycode_string(code) if code>0 else "Unbound"
	if device=="syspad":
		var button_id=int(s.bindings.system_pad[slot])
		return pad_button_name(button_id) if button_id>=0 else "Unbound"
	if device=="key":
		if slot in ACTION_SLOTS: return OS.get_keycode_string(int(s.bindings.keyboard_actions[slot]))
		var axis=slot.get_slice("_",0)
		var index=1 if slot.ends_with("positive") else 0
		return OS.get_keycode_string(int(s.bindings.keyboard_axes[axis][index]))
	if slot in ACTION_SLOTS: return pad_button_name(int(s.bindings.pad_actions[slot]))
	var axis_binding=s.bindings.pad_axes[slot]
	if typeof(axis_binding)==TYPE_DICTIONARY: return "LT / RT"
	return pad_axis_name(int(axis_binding[0]))+(" +" if float(axis_binding[1])>0 else " -")

func pad_button_name(index):
	var names={0:"A",1:"B",2:"X",3:"Y",4:"Back",5:"Guide",6:"Start",7:"L stick",8:"R stick",9:"LB",10:"RB",11:"D-pad Up",12:"D-pad Down",13:"D-pad Left",14:"D-pad Right",15:"Misc",16:"Paddle 1",17:"Paddle 2",18:"Paddle 3",19:"Paddle 4",20:"Touchpad"}
	return names.get(index,"Button %d"%index)

func pad_axis_name(index):
	var names={0:"Left X",1:"Left Y",2:"Right X",3:"Right Y",4:"LT",5:"RT",6:"Axis 6",7:"Axis 7",8:"Axis 8",9:"Axis 9"}
	return names.get(index,"Axis %d"%index)

func capture_binding(event):
	# Consume capture input before rebuilding or forwarding it to focused Controls.
	# Otherwise Enter/A can activate the newly focused control after a capture.
	get_viewport().set_input_as_handled()
	if event is InputEventJoypadButton and event.pressed and event.button_index==JOY_BUTTON_BACK:
		# The dedicated Back button cancels capture while face buttons remain bindable.
		binding_target=""
		queue_redraw()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		binding_target=""
		queue_redraw()
		return
	var parts=binding_target.split("/")
	if parts.size()!=2: binding_target=""; return
	var device=parts[0]
	var slot=parts[1]
	if device in ["key","syskey"] and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_ESCAPE: binding_target=""; queue_redraw(); return
		var code=int(event.physical_keycode if event.physical_keycode else event.keycode)
		if code<=0: return
		if device=="syskey": s.bindings.system_keys[slot]=code
		elif slot in ACTION_SLOTS: s.bindings.keyboard_actions[slot]=code
		else:
			var axis=slot.get_slice("_",0)
			var index=1 if slot.ends_with("positive") else 0
			s.bindings.keyboard_axes[axis][index]=code
		binding_target=""
		game.save_settings()
		queue_redraw()
	elif device in ["pad","syspad"] and event is InputEventJoypadButton and event.pressed and (slot in ACTION_SLOTS or device=="syspad"):
		if device=="syspad": s.bindings.system_pad[slot]=event.button_index
		else: s.bindings.pad_actions[slot]=event.button_index
		binding_target=""
		game.save_settings()
		queue_redraw()
	elif device=="pad" and event is InputEventJoypadMotion and absf(event.axis_value)>=0.65 and slot in AXIS_SLOTS:
		s.bindings.pad_axes[slot]=[event.axis,signf(event.axis_value)]
		binding_target=""
		game.save_settings()
		queue_redraw()

func adjust_slide(x):
	var ratio=clampf((x-slide_rect.position.x)/slide_rect.size.x,0,1)
	s[sliding]=snappedf(lerpf(SLIDERS[sliding][0],SLIDERS[sliding][1],ratio),.01)
	if sliding=="scale": game.get_viewport().scaling_3d_scale=s.scale

func handle(e):
	if not page: return
	if page=="splash":
		if (e is InputEventKey or e is InputEventJoypadButton) and e.pressed:
			show_page("home")
			get_viewport().set_input_as_handled()
		elif e is InputEventMouseButton and e.pressed:
			show_page("home")
			get_viewport().set_input_as_handled()
		return
	if binding_target:
		var previous_target=binding_target
		capture_binding(e)
		if previous_target and not binding_target:
			control_screens.rebuild()
		return
	if e is InputEventMouse:
		hover=e.position
		if e is InputEventMouseMotion and sliding:
			adjust_slide(e.position.x)
			return
		if e is InputEventMouseButton and not e.pressed:
			if sliding: sliding=""; game.save_settings()
			return
		for i in items.size():
			var item=items[i]
			if not item[0].has_point(hover): continue
			focus_was_mouse=true
			cursor=i
			if e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
				if item[2].has_area() and item[2].grow(10).has_point(hover):
					sliding=item[1].get_slice("/",1)
					slide_rect=item[2]
					adjust_slide(e.position.x)
				else: activate(item[1],-1 if e.button_index==MOUSE_BUTTON_RIGHT else 1)
			return
		return
	var k=0
	if e is InputEventKey and e.pressed and not e.echo: k=e.keycode
	elif e is InputEventJoypadButton and e.pressed: k={JOY_BUTTON_A:KEY_ENTER,JOY_BUTTON_B:KEY_ESCAPE,JOY_BUTTON_DPAD_UP:KEY_UP,JOY_BUTTON_DPAD_DOWN:KEY_DOWN,JOY_BUTTON_DPAD_LEFT:KEY_LEFT,JOY_BUTTON_DPAD_RIGHT:KEY_RIGHT,JOY_BUTTON_START:KEY_ENTER}.get(e.button_index,0)
	if k==KEY_ESCAPE: back(); return
	if not items or not k: return
	focus_was_mouse=false
	if k in [KEY_DOWN,KEY_TAB,KEY_UP]: cursor=posmod(cursor+(-1 if k==KEY_UP else 1),items.size())
	elif k in [KEY_RIGHT,KEY_LEFT] and items[cursor][1].begins_with("set/"): activate(items[cursor][1],1 if k==KEY_RIGHT else -1)
	elif k in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]: activate(items[cursor][1])

func region(r,key,slide=Rect2()):
	items.append([r,key,slide])
	return items.size()-1==cursor

func button(x,y,w,h,txt,key,primary=false,tag=""):
	var hot=region(Rect2(x,y,w,h),key)
	var fill=GOLD if hot else (Color(.1,.19,.26,.85) if primary else Color(.03,.075,.12,.74))
	var fg=DARK if hot else WHITE
	var inset=12.
	draw_colored_polygon([Vector2(x,y),Vector2(x+w,y),Vector2(x+w,y+h-inset),Vector2(x+w-inset,y+h),Vector2(x,y+h)],fill)
	if not hot:
		line(Vector2(x,y+h),Vector2(x+w-inset,y+h),LINE)
		if primary: box(x,y,4,h,GOLD)
	var pad=24 if not hot else 31
	label(x+pad,y+h*.5+8,txt,23,fg)
	if tag: micro(x+w-22,y+h*.5+5,tag,DARK if hot else DIM,15,2)
	else:
		var p=Vector2(x+w-31,y+h*.5)
		draw_polyline([p+Vector2(-4,-7),p+Vector2(3,0),p+Vector2(-4,7)],fg,2.5,true)

func _draw():
	items.clear()
	if not page: return
	if control_screens.owns_page(page): return
	elapsed+=get_process_delta_time()
	var compact=page in ["home","campaign","briefing","hangar"]
	if compact:
		# A single interpolated scrim lets the aircraft and live sky show through.
		var a=Color(.012,.038,.071,.96)
		var b=Color(.023,.059,.097,.0)
		draw_polygon([Vector2(0,0),Vector2(910,0),Vector2(1050,900),Vector2(0,900)],[a,b,b,a])
		if page!="home": box(0,0,683,900,Color(.02,.05,.083,.74))
	else: box(0,0,1600,900,Color(.017,.042,.074,.916))
	draw_polygon([Vector2(0,612),Vector2(1600,612),Vector2(1600,900),Vector2(0,900)],[Color(0,0,0,0),Color(0,0,0,0),SHADE,SHADE])
	crest(Vector2(110,65),28,GOLD)
	micro(157,71,"N O R T H S T A R    /    A I R   W I N G",WHITE,15)
	var p=game.pilot
	box(1185,39,333,53,Color(.023,.06,.095,.78))
	micro(1206,72,p.rank_name().to_upper()+"  ·  %d XP"%p.data.xp,WHITE,16)
	micro(1498,72,"%d CR"%p.data.credits,GOLD,16,2)
	bar(1185,90,333,3,(p.data.xp%500)/500.,GOLD)
	var dy=13.*exp(-elapsed*14.)
	draw_set_transform(Vector2(0,dy))
	match page:
		"home":
			title(72,257,"SKYBREAK",132)
			box(86,286,51,3,GOLD)
			micro(157,293,"COMBAT FLIGHT SIMULATOR",GOLD,18)
			var rows=[["Campaign","campaign","01"],["Dogfight Arena","brief/7","02"],["Free Flight","brief/6","03"],["Flight School","brief/8","04"],["Hangar","hangar","05"],["Settings","settings","06"]]
			for i in rows.size():
				var row=rows[i]
				button(85,353+i*66,384,58,row[0],row[1],i==0,row[2])
			var r=region(Rect2(85,757,140,44),"quit")
			micro(87,785,"EXIT GAME",GOLD if r else DIM,16)
			micro(1506,733,"ACTIVE AIRCRAFT",WHITE,15,2,true)
			title(1506,783,p.data.selected.to_upper(),51,WHITE,2)
			box(1522,720,4,62,GOLD)
		"campaign":
			title(80,191,"CAMPAIGN",76)
			micro(86,231,"ARCHIPELAGO   /   MISSION SELECT",GOLD,17)
			for i in 6:
				var data=game.mission.DATA[i]
				var locked = not game.pilot.campaign.is_unlocked(i)
				button(85,274+i*77,520,68,"0%d     %s"%[i+1,data.name],"brief/"+str(i),i in p.data.cleared,"LOCKED" if locked else ("CLEARED" if i in p.data.cleared else data.kind))
			button(85,756,174,47,"Back","back")
		"briefing":
			var data=game.mission.DATA[choice]
			micro(86,181,"FLIGHT BRIEFING    /    "+data.kind,GOLD,16)
			title(80,266,data.name.to_upper(),73)
			var y=para(86,326,data.brief,514,24)
			micro(86,y+43,"OBJECTIVE",CYAN,16)
			y=para(86,y+82,data.objective,515,22)
			var story_link=game.pilot.campaign.story_link_for(choice)
			if not story_link.is_empty():
				micro(86,y+34,"STORY LINK  /  "+story_link,DIM,14)
			micro(86,y+58,p.data.selected.to_upper()+"   /   "+OPTIONS.difficulty[s.difficulty].to_upper(),DIM,17)
			if choice==7: records(86,600)
			button(85,701,330,66,"Launch flight","fly",true)
			button(431,701,170,66,"Back","back")
		"hangar": hangar()
		"pause","quit","result": modal()
		"help": guide()
		"settings": settings_view()
		"bindings": bindings_hub()
		"bindings_keyboard": bindings_view("key")
		"bindings_gamepad": bindings_view("pad")
		"bindings_system": bindings_system_view()
	draw_set_transform(Vector2.ZERO)
	line(Vector2(85,823),Vector2(1516,823),LINE)
	var status=game.input.status
	var tracked=status=="tracking"
	draw_circle(Vector2(93,856),5,CYAN if tracked else GOLD)
	micro(113,862,"KEYBOARD  +  "+("HANDS ONLINE" if tracked else "TRACKER "+status.to_upper()),WHITE,15)
	micro(1516,862,"F1   CONTROLS      /      F11   FULLSCREEN      /      ENTER   SELECT",WHITE,15,2)
	if game.notice_time>0:
		box(510,761,590,49,SHADE)
		label(805,793,game.notice,20,GOLD,BODY,1)
	if elapsed<.16: box(0,0,1600,900,Color(.01,.03,.05,.36*(1.-elapsed/.16)))

func hangar():
	var p=game.pilot
	title(80,185,"HANGAR",72)
	micro(86,221,"AIRCRAFT    /    BUY OR EQUIP",GOLD,16)
	for i in 4:
		var kind=p.HANGAR[i]
		var price="%d CR"%p.COSTS[i] if kind not in p.data.owned else ("ACTIVE" if kind==p.data.selected else "OWNED")
		button(85,242+i*57,522,50,kind+"   /   "+["Balanced","Agile","Fast","Armored"][i],"buy/"+kind,false,price)
	micro(86,507,"FLEET UPGRADES    /    FOUR LEVELS",GOLD,16)
	var keys=["speed","armor","missiles","flares"]
	for i in 4:
		var k=keys[i]
		var lvl=p.level_of(k)
		button(85,526+i*54,522,46,k.capitalize()+"     "+str(lvl)+" / 4","buy/"+k,false,"MAX" if lvl>=4 else "%d CR"%p.price(k))
	button(85,756,174,47,"Back","back")

func records(x,y):
	micro(x,y,"ARENA    /    PERSONAL BESTS",CYAN,15)
	var a=game.pilot.data.scores
	for i in 5: micro(x+i*102,y+36,"%05d"%a[i] if i<a.size() else "-----",WHITE,18)

func modal():
	var m=game.mission
	match page:
		"quit":
			title(800,367,"EXIT SKYBREAK?",83,WHITE,1)
			button(547,457,245,62,"Stay","back",true)
			button(807,457,245,62,"Exit game","exit")
		"pause":
			micro(800,183,m.full_name().to_upper(),GOLD,18,1)
			title(800,271,"FLIGHT PAUSED",81,WHITE,1)
			var rows=[["Resume","resume"],["Restart","again"],["Settings","settings"],["Controls","help"],["End flight","end"] if m.id in [6,7] else ["Main menu","home"]]
			for i in rows.size(): button(586,327+i*73,428,62,rows[i][0],rows[i][1])
		"result":
			micro(800,193,"DEBRIEF   /   "+m.full_name().to_upper(),GOLD,18,1)
			title(800,302,("FLIGHT COMPLETE" if m.id in [6,7] else "MISSION COMPLETE") if m.won else "AIRCRAFT LOST" if game.flight.hp<=0 or game.flight.crashed else "MISSION FAILED",87,WHITE,1)
			label(800,361,m.result,24,DIM,BODY,1)
			var data=[["SCORE",m.score],["DESTROYED",game.combat.kills],["XP EARNED",game.pilot.payout[0]],["CREDITS",game.pilot.payout[1]]]
			for i in 4:
				var x=460+i*224
				micro(x,450,data[i][0],CYAN,16,1)
				title(x,517,str(data[i][1]),58,WHITE,1)
			if m.id==7: records(570,578)
			var next=m.won and m.id<5
			if next: button(392,662,262,63,"Next mission","next",true)
			button(671 if next else 520,662,262,63,"Fly again","again")
			button(950 if next else 799,662,262,63,"Main menu","home")

func settings_view():
	title(83,185,"SETTINGS",76)
	for i in 3:
		button(518+i*247,127,232,61,["Graphics","Controls","Audio"][i],"section/"+str(i),i==section,"ON" if i==section else "")
	micro(86,254,"SELECT TO CYCLE    /    DRAG TO ADJUST    /    LEFT OR RIGHT ARROW TO FINE-TUNE",DIM,15)
	var fields=FIELDS[section] if section!=1 else FIELDS[1]+CONTROL_FIELDS
	for i in fields.size():
		var field=fields[i]
		var x=85+int(i/8)*735
		var y=280+(i%8)*56
		var k=field[1]
		var slide=Rect2(x+304,y+20,251,12) if k in SLIDERS else Rect2()
		var hot=region(Rect2(x,y,695,55),"set/"+k,slide)
		box(x,y,695,55,Color(.17,.27,.35,.76) if hot else SHADE)
		if hot: box(x,y,4,55,GOLD)
		label(x+20,y+35,field[0],22,WHITE)
		var txt=""
		if k in SLIDERS:
			var v=inverse_lerp(SLIDERS[k][0],SLIDERS[k][1],s[k])
			bar(slide.position.x,y+25,251,4,v,GOLD)
			draw_circle(Vector2(slide.position.x+251*v,y+27),8,WHITE)
			if k in ["dead_zone","shake_strength"]: txt="%d%%"%roundi(s[k]*100)
			elif k=="camera_fov": txt="%d°"%roundi(s[k])
			else: txt="%.2f"%s[k]
		elif k in OPTIONS: txt=str(int(s[k])) if k=="fps" else OPTIONS[k][int(s[k])]
		else: txt="On" if s[k] else "Off"
		micro(x+668,y+35,txt.to_upper(),GOLD if hot else CYAN,19,2)
	if section==1:
		micro(860,658,"TRACKER  /  "+game.input.status.to_upper(),GOLD,16)
		button(820,674,355,59,"Configure bindings","bindings",true)
		button(1190,674,325,59,"Recalibrate","calibrate",false,"J")
	button(85,746,218,56,"Back","back")

func bindings_hub():
	title(83,185,"INPUT BINDINGS",76)
	micro(86,254,"CHOOSE A DEVICE TO CONFIGURE",DIM,16)
	button(85,316,560,76,"Keyboard controls","bindings_keyboard",true)
	button(85,412,560,76,"Gamepad controls","bindings_gamepad")
	para(85,544,"Select a binding, then press a key or move the desired controller control. Escape cancels capture.",650,24)
	button(85,746,218,56,"Back","back")

func bindings_view(device):
	title(83,185,"%s BINDINGS"%["KEYBOARD" if device=="key" else "GAMEPAD"],76)
	button(85,220,210,50,"Keyboard","bindings_keyboard",device=="key")
	button(307,220,210,50,"Gamepad","bindings_gamepad",device=="pad")
	button(529,220,245,50,"System shortcuts","bindings_system")
	micro(86,291,"FLIGHT AXES",GOLD,16)
	micro(840,291,"COMBAT ACTIONS",GOLD,16)
	if device=="key":
		for i in KEY_AXIS_SLOTS.size():
			var slot=KEY_AXIS_SLOTS[i]
			button(85,309+i*51,675,43,KEY_AXIS_LABELS[i],"bind/key/"+slot,false,binding_label("key/"+slot))
	else:
		for i in AXIS_SLOTS.size():
			var slot=AXIS_SLOTS[i]
			button(85,309+i*94,675,60,AXIS_LABELS[i],"bind/pad/"+slot,false,binding_label("pad/"+slot))
	for i in ACTION_SLOTS.size():
		var slot=ACTION_SLOTS[i]
		button(840,309+i*51,675,43,ACTION_LABELS[slot],"bind/%s/%s"%[device,slot],false,binding_label(device+"/"+slot))
	if binding_target:
		var mode="Press a key" if binding_target.begins_with("key/") else "Press a button or move an axis"
		box(524,731,550,45,Color(.03,.12,.18,.95))
		label(799,761,mode+"  /  Esc cancels",20,GOLD,BODY,1)
	else:
		button(840,746,295,56,"Restore defaults","reset_%s"%["keyboard" if device=="key" else "gamepad"])
		button(85,746,218,56,"Back","back")

func bindings_system_view():
	title(83,185,"SYSTEM SHORTCUTS",76)
	button(85,220,210,50,"Keyboard","bindings_keyboard")
	button(307,220,210,50,"Gamepad","bindings_gamepad")
	button(529,220,245,50,"System shortcuts","bindings_system",true)
	micro(105,289,"ACTION",GOLD,16)
	micro(458,289,"KEYBOARD",GOLD,16)
	micro(990,289,"GAMEPAD",GOLD,16)
	for i in SYSTEM_SLOTS.size():
		var slot=SYSTEM_SLOTS[i]
		var y=296+i*39
		box(85,y,340,40,Color(.04,.09,.13,.86))
		label(102,y+27,SYSTEM_LABELS[slot],19,WHITE)
		button(445,y,510,40,binding_label("syskey/"+slot),"bind/syskey/"+slot,false,"KEY")
		button(975,y,540,40,binding_label("syspad/"+slot),"bind/syspad/"+slot,false,"PAD")
	if binding_target:
		var mode="Press a key" if binding_target.begins_with("syskey/") else "Press a gamepad button"
		box(524,746,550,45,Color(.03,.12,.18,.95))
		label(799,776,mode+"  /  Esc cancels",20,GOLD,BODY,1)
	else:
		button(840,746,295,56,"Restore defaults","reset_system")
		button(85,746,218,56,"Back","back")

func guide():
	title(80,183,"FLIGHT CONTROLS",72)
	micro(86,234,"PRIMARY HAND",GOLD,18)
	micro(582,234,"KEYBOARD",GOLD,18)
	micro(974,234,"ACTION",GOLD,18)
	var rows=[["Tilt wrist left / right",binding_label("key/roll_negative")+" / "+binding_label("key/roll_positive"),"Bank left / right"],["Move down / up",binding_label("key/pitch_negative")+" / "+binding_label("key/pitch_positive"),"Nose down / up"],["Move left / right",binding_label("key/yaw_negative")+" / "+binding_label("key/yaw_positive"),"Rudder left / right"],["Open palm / fist",binding_label("key/throttle_positive")+" / "+binding_label("key/throttle_negative"),"Power up / brake"],["Pinch / peace sign",binding_label("key/gun")+" / "+binding_label("key/missile"),"Fire guns / launch when locked"],["Thumbs up / push forward",binding_label("key/gear")+" / "+binding_label("key/boost"),"Landing gear / boost"],["Second hand fist / palm",binding_label("key/lock")+" / "+binding_label("key/flare"),"Select target / flares"],["Second hand swipe",binding_label("key/prev")+" / "+binding_label("key/next"),"Change pinch weapon"],["Camera controls",binding_label("syskey/calibrate")+" / "+binding_label("syskey/preview"),"Recalibrate / show preview"],["Flight views",binding_label("syskey/camera")+" / "+binding_label("syskey/map")+" / "+binding_label("syskey/board"),"Change camera / map / mission"],["Wingman orders",binding_label("syskey/wing_attack")+" / "+binding_label("syskey/wing_cover"),"Attack nearby hostiles / cover your aircraft"],["System","Esc or "+binding_label("syskey/pause"),"Pause / telemetry (F3)"],["Bombing run",binding_label("syskey/bomb"),"Drop over gold objective"]]
	for i in rows.size():
		var y=278+i*38
		if i%2==0: box(82,y-26,1436,37,Color(.48,.7,.9,.072))
		for j in 3: label([96,582,974][j],y,rows[i][j],21,CYAN if j==1 else WHITE)
	button(85,751,226,52,"Back","back")
	micro(358,786,"Hold your hand steady for 3 seconds to calibrate. Level assist starts after 1.5 seconds of hand loss.",DIM,16)
