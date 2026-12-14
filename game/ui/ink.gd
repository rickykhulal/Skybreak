extends Control
var DISPLAY=typeface("Display")
var BODY=typeface("Body")
var MONO=typeface("Mono")
func typeface(face):
	var path="res://fonts/"+face+".ttf"
	if ResourceLoader.exists(path):
		var loaded=load(path)
		if loaded: return loaded
	return ThemeDB.fallback_font
const WHITE=Color("f9fbfe")
const GOLD=Color("ffb338")
const DIM=Color("b2c4d4")
const CYAN=Color("79eede")
const DARK=Color("0b1825")
const BLUE=Color("60bfff")
const RED=Color("ff6659")
const LINE=Color(.79,.87,1,.25)
const SHADE=Color(.022,.057,.094,.84)
var game
func setup(g): game=g
func refresh(): queue_redraw()
func box(x,y,w,h,c): draw_rect(Rect2(x,y,w,h),c)
func edge(x,y,w,h,c=LINE,n=1.): draw_rect(Rect2(x,y,w,h),c,false,n)
func line(a,b,c=LINE,n=1.): draw_line(a,b,c,n,true)
func label(x,y,s,n=18,c=WHITE,font=null,align=0,shadow=false):
	if font==null: font=BODY
	var p=Vector2(round(x),round(y))
	if align: p.x-=round(font.get_string_size(str(s),HORIZONTAL_ALIGNMENT_LEFT,-1,n).x*align*.5)
	if shadow: draw_string_outline(font,p,str(s),HORIZONTAL_ALIGNMENT_LEFT,-1,n,4,Color(.0,.025,.055,.67))
	draw_string(font,p,str(s),HORIZONTAL_ALIGNMENT_LEFT,-1,n,c)
func micro(x,y,s,c=DIM,n=15,align=0,shadow=false): label(x,y,s,n,c,MONO,align,shadow)
func title(x,y,s,n=60,c=WHITE,align=0): label(x,y,s,n,c,DISPLAY,align)
func para(x,y,s,w,n=22,c=WHITE):
	var a=""
	for word in s.split(" "):
		if BODY.get_string_size(a+word,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x>w:
			label(x,y,a,n,c)
			a=""
			y+=n+7
		a+=word+" "
	label(x,y,a,n,c)
	return y+n+7
func bar(x,y,w,h,v,c):
	box(x,y,w,h,Color(.68,.8,.88,.2))
	box(x,y,w*clampf(v,0,1),h,c)
func crest(p,s,col):
	for k in [-1,1]:
		var a=Vector2(s*k,s)
		draw_colored_polygon([p+Vector2(0,-.66)*a,p+Vector2(.21,-.06)*a,p+Vector2(1,-.4)*a,p+Vector2(.86,-.08)*a,p+Vector2(.14,.24)*a,p+Vector2(0,.71)*a],col)
		draw_colored_polygon([p+Vector2(.76,.12)*a,p+Vector2(.27,.34)*a,p+Vector2(.21,.55)*a,p+Vector2(.65,.36)*a],col)
func diamond(p,r,c):
	var x=Vector2(r,0)
	var y=Vector2(0,r)
	draw_polyline([p-y,p+x,p+y,p-x,p-y],c,2,true)
func plane(p,s,a,c):
	var points=PackedVector2Array()
	for v in [Vector2(0,-1),Vector2(.16,-.15),Vector2(.96,.48),Vector2(.15,.32),Vector2(.29,.87),Vector2(0,.72),Vector2(-.29,.87),Vector2(-.15,.32),Vector2(-.96,.48),Vector2(-.16,-.15)]: points.append(p+v.rotated(a)*s)
	draw_colored_polygon(points,c)
