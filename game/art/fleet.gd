extends RefCounted
## Skybreak's original fleet. A list of immutable meshes per livery is shared by all
## instances. Only the transforms of hinged pieces and plume lengths are animated.

const SKIN = preload("res://art/skin.gdshader")
const JET = preload("res://art/jet.gdshader")
const HEAT_HAZE = preload("res://art/heat_haze.gdshader")
const TYPES = ["Kestrel", "Wasp", "Vector", "Talon", "Atlas", "Manta", "Courier", "Spire", "Leviathan"]
const METAL = Color(0.58,0.61,0.65,0.5)
const STEEL = Color(0.27,0.30,0.34,0.5)
const VOID = Color(0.060,0.074,0.092,0.6)
const GLASS = Color(0.068,0.155,0.227,0.2)
const IVORY = Color(0.925,0.923,0.879,0.1)
const SEAM = Color(0.213,0.259,0.309,0.1)
const HOT = Color(1.0,0.40,0.09,0.3)
const WARM = Color(1.0,0.41,0.12,0.4)
const RED = Color(1.0,0.08,0.04,0.3)
const GREEN = Color(0.1,1.0,0.78,0.3)
const LED = Color(0.50,0.86,1.0,0.3)
const X = Vector3.RIGHT
const Y = Vector3.UP
const Z = Vector3.BACK
var cache = {}
var paint: Color
var trim: Color
var accent: Color
var skin: ShaderMaterial
var jet: ShaderMaterial
var heat_haze: ShaderMaterial
var heat_haze_mesh: ArrayMesh
var recipe: Dictionary
var batch: Batch
var simple = false

# Wind triangles clockwise, keeping smooth normals where neighboring skin panels meet.
class Batch:
	var vertex = PackedVector3Array()
	var normal = PackedVector3Array()
	var color = PackedColorArray()
	var origin: Vector3

	func _init(p = Vector3.ZERO):
		origin = p

	func tri(a: Vector3,b: Vector3,c: Vector3,col: Color,na: Vector3,nb: Vector3,nc: Vector3):
		var flip = (b-a).cross(c-a).dot(na+nb+nc)>0.0
		vertex.append(a-origin)
		vertex.append((c if flip else b)-origin)
		vertex.append((b if flip else c)-origin)
		normal.append(na)
		normal.append(nc if flip else nb)
		normal.append(nb if flip else nc)
		color.append(col)
		color.append(col)
		color.append(col)

	func face(a: Vector3,b: Vector3,c: Vector3,d: Vector3,col: Color,n: Vector3):
		var norm = (b-a).cross(d-a).normalized()
		if norm.length_squared()<0.1:
			norm = (c-b).cross(a-b).normalized()
		if norm.dot(n)<0.0:
			norm = -norm
		tri(a,b,c,col,norm,norm,norm)
		tri(a,c,d,col,norm,norm,norm)

	func mesh(material):
		var arrays = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertex
		arrays[Mesh.ARRAY_NORMAL] = normal
		arrays[Mesh.ARRAY_COLOR] = color
		var result = ArrayMesh.new()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		result.surface_set_material(0,material)
		return result

func _init():
	skin = ShaderMaterial.new()
	skin.shader = SKIN
	jet = ShaderMaterial.new()
	jet.shader = JET
	heat_haze = ShaderMaterial.new()
	heat_haze.shader = HEAT_HAZE
	heat_haze_mesh = _make_heat_haze_mesh()
	# Tileable brushed alloy normal map with inset panel grooves and paired fasteners.
	var tex = Image.create(256,256,false,Image.FORMAT_RGBA8)
	var rng = RandomNumberGenerator.new()
	rng.seed = 83251
	for v in 256:
		for u in 256:
			var dx = mini(u,256-u)
			var dy = mini(v,256-v)
			var seam = mini(dx,dy)
			var stud = (dx==4 and v%16<2) or (dy==4 and u%16<2)
			var groove = 0.33 if seam==0 else (0.58 if stud else rng.randf_range(0.947,1.0))
			var nx = (0.8 if u==1 else 0.2) if dx==1 else rng.randf_range(0.472,0.528)
			var ny = (0.8 if v==1 else 0.2) if dy==1 else rng.randf_range(0.472,0.528)
			tex.set_pixel(u,v,Color(nx,ny,1.0,groove))
	tex.generate_mipmaps()
	skin.set_shader_parameter("alloy",ImageTexture.create_from_image(tex))

func make(kind: String, team: int) -> Node3D:
	if not kind in TYPES:
		kind = "Scout"
	var key = kind+str(team)
	if not cache.has(key):
		_build(kind,team)
		cache[key] = recipe
	var data = cache[key]
	var model = Node3D.new()
	model.name = kind
	for field in ["exhausts","wingtips","cockpit"]:
		model.set_meta(field,data[field])
	var moving = []
	for part in data.parts:
		var node = MeshInstance3D.new()
		node.mesh = part.mesh
		node.name = part.name
		node.position = part.pos
		model.add_child(node)
		if part.name=="Distant":
			node.visibility_range_begin = data.range
			node.visibility_range_end = 9700.0
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			node.visibility_range_end = data.range
			if part.name!="Body":
				moving.append([part.name,node])
			if part.name.begins_with("Plume") or part.name.begins_with("HeatHaze"):
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.set_meta("moving",moving)
	model.set_meta("cycle",0.0)
	animate(model,0.0,{},0.0,0.0)
	return model

func animate(model: Node3D, dt: float, controls: Dictionary, gear: float, power: float):
	var t = fmod(model.get_meta("cycle",0.0) + dt, TAU)
	model.set_meta("cycle",t)
	var powerup = bool(controls.get("boost",false))
	for item in model.get_meta("moving",[]):
		var node = item[1]
		match item[0]:
			"Left": node.rotation.x = float(controls.get("roll",0.0))*0.36
			"Right": node.rotation.x = -float(controls.get("roll",0.0))*0.36
			"Elevator": node.rotation.x = -float(controls.get("pitch",0.0))*0.38
			"Rudder": node.rotation.y = float(controls.get("yaw",0.0))*0.33
			"Gear":
				node.visible = gear>0.01
				node.rotation.x = (1.0-gear)*1.68
			"Rotor": node.rotation.y = t*29.0
			"Beacon": node.rotation.y = t*2.0
			"Prop": node.rotation.z = t*37.0
			"TailRotor": node.rotation.x = t*47.0
			"Nozzle":
				var size = 0.91+0.09*power+(0.045 if powerup else 0.0)
				node.scale = Vector3(size,size,1.0)
			"Plume":
				node.visible = power>0.16 or powerup
				node.scale.z = (6.7 if powerup else 0.13+pow(power,3.0)*3.0)*(1.0+0.055*sin(71.0*t))
			_:
				if item[0].begins_with("HeatHaze"):
					var strength = clampf((power-0.30)/0.70,0.0,0.72)
					if powerup:
						strength = 1.0
					node.visible = strength>0.0
					node.set_instance_shader_parameter("effect_strength",strength)
					var width = 0.88+0.12*strength
					node.scale = Vector3(width,width,1.12*(0.72+0.28*strength))

func _save(name: String):
	var material = heat_haze if name.begins_with("HeatHaze") else (jet if name=="Plume" else skin)
	recipe.parts.append({"name":name, "pos":batch.origin, "mesh":batch.mesh(material)})

func _make_heat_haze_mesh() -> ArrayMesh:
	# A normalized, low-segment envelope keeps the shader local to the exhaust.
	var rings = [Vector2(0.0,0.48),Vector2(0.26,0.73),Vector2(0.68,0.61),Vector2(1.18,0.28),Vector2(1.38,0.035)]
	var segments = 10
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	for ring_index in rings.size()-1:
		var a = rings[ring_index]
		var b = rings[ring_index+1]
		for segment in segments:
			var angle_a = TAU*segment/segments
			var angle_b = TAU*(segment+1)/segments
			var p0 = Vector3(cos(angle_a)*a.y,sin(angle_a)*a.y,a.x)
			var p1 = Vector3(cos(angle_b)*a.y,sin(angle_b)*a.y,a.x)
			var p2 = Vector3(cos(angle_b)*b.y,sin(angle_b)*b.y,b.x)
			var p3 = Vector3(cos(angle_a)*b.y,sin(angle_a)*b.y,b.x)
			for point in [p0,p1,p2,p0,p2,p3]:
				vertices.append(point)
				normals.append(Vector3(point.x,point.y,0.12).normalized())
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,heat_haze)
	return mesh

func _build(kind,team):
	paint = Color("eae8da") if team==1 else Color("8d9cab")
	trim = Color("28394c") if team==1 else Color("353b48")
	accent = Color("ff8318") if team==1 else Color("f0452b")
	if team==2:
		accent = Color("ffd224")
	if kind=="Wasp":
		paint = Color("b2aa89") if team==0 else Color("8fb6c9")
	elif kind=="Vector":
		paint = Color("616981") if team==0 else Color("748fa4")
	elif kind=="Talon":
		paint = Color("ccd0cc")
	elif kind=="Leviathan":
		paint = Color("636f7c")
	paint.a = 0.1
	trim.a = 0.1
	accent.a = 0.1
	recipe = {"parts":[],"range":245.0,"exhausts":PackedVector3Array(),"wingtips":PackedVector3Array(),"cockpit":Vector3(0,1.16,-3.45)}
	for distant in [false,true]:
		simple = distant
		batch = Batch.new()
		match kind:
			"Manta": _helicopter()
			"Spire": _spire()
			"Courier","Atlas","Leviathan": _heavy(kind)
			"Scout": _fallback()
			_: _fighter(kind)
		_save("Distant" if simple else "Body")

# Longitudinal sections use [z, half width, half height, y centre, optional colour].
# Curvature is estimated across adjacent sections for a smooth uninterrupted skin.
func _loft(sections, base: Color, offset=Vector3.ZERO, count=20, exponent=1.0):
	if simple:
		count = 7
	var rings = []
	var normals = []
	for j in sections.size():
		var s = sections[j]
		var row = PackedVector3Array()
		var ns = PackedVector3Array()
		var before = sections[maxi(j-1,0)]
		var after = sections[mini(j+1,sections.size()-1)]
		for i in count:
			var a = i*TAU/count
			var cx = signf(cos(a))*pow(absf(cos(a)),exponent)
			var cy = signf(sin(a))*pow(absf(sin(a)),exponent)
			var pt = Vector3(cx*s[1],cy*s[2]+s[3],s[0]) + offset
			var tangent = Vector3(cx*(after[1]-before[1]), cy*(after[2]-before[2])+after[3]-before[3], after[0]-before[0])
			var n = Vector3(signf(cx)*pow(absf(cx),2.0/exponent-1.0)/s[1], signf(cy)*pow(absf(cy),2.0/exponent-1.0)/s[2],0.0)
			n.z = -tangent.dot(n)/maxf(0.0001,tangent.z)
			row.append(pt)
			ns.append(n.normalized())
		rings.append(row)
		normals.append(ns)
		for i in count:
			var k = (i+1)%count
			if j==0 or j==sections.size()-1:
				var d = -Z if j==0 else Z
				batch.tri(offset+Vector3(0,s[3],s[0]),row[i],row[k],s[4] if s.size()>4 else base,d,d,d)
			if j==0:
				continue
			var col = before[4] if before.size()>4 else base
			var last = rings[j-1]
			var ln = normals[j-1]
			batch.tri(last[i],row[i],row[k],col,ln[i],ns[i],ns[k])
			batch.tri(row[k],last[k],last[i],col,ns[k],ln[k],ln[i])

# Add thin, circumferential access-panel breaks while retaining the lofted
# fuselage contour. The simplified LOD keeps its original lower section count.
func _panel_seams(sections: Array, stations: Array, half_width: float) -> Array:
	if simple:
		return sections
	var result: Array = []
	for i in sections.size():
		var section = sections[i]
		if not stations.has(float(section[0])) or i == 0 or i == sections.size()-1:
			result.append(section)
			continue
		var previous = sections[i-1]
		var following = sections[i+1]
		var before_t = (float(section[0])-half_width-float(previous[0])) / maxf(0.0001,float(section[0])-float(previous[0]))
		var after_t = (float(section[0])+half_width-float(section[0])) / maxf(0.0001,float(following[0])-float(section[0]))
		var before = [float(section[0])-half_width,
			lerpf(float(previous[1]),float(section[1]),before_t),
			lerpf(float(previous[2]),float(section[2]),before_t),
			lerpf(float(previous[3]),float(section[3]),before_t),SEAM]
		var after = [float(section[0])+half_width,
			lerpf(float(section[1]),float(following[1]),after_t),
			lerpf(float(section[2]),float(following[2]),after_t),
			lerpf(float(section[3]),float(following[3]),after_t)]
		if section.size()>4:
			after.append(section[4])
		result.append(before)
		result.append(after)
	return result

# A tapered barrel of arbitrary orientation, used for the wheel hubs and moving parts.
func _tube(a: Vector3,b: Vector3,r: float,r2: float,col: Color,n=10):
	var d = a.direction_to(b)
	var u = d.cross(Y if absf(d.y)<0.98 else X).normalized()
	var v = d.cross(u)
	for i in n:
		var f = TAU*i/n
		var g = TAU*(i+1)/n
		var p = u*cos(f)+v*sin(f)
		var q = u*cos(g)+v*sin(g)
		batch.face(a+p*r,a+q*r,b+q*r2,b+p*r2,col,p+q)
		batch.tri(a,a+p*r,a+q*r,col,-d,-d,-d)
		batch.tri(b,b+p*r2,b+q*r2,col,d,d,d)

func _block(c: Vector3,size: Vector3,col: Color):
	var a = X*size.x*0.5
	var b = Y*size.y*0.5
	var d = Z*size.z*0.5
	for k in [-1.0,1.0]:
		batch.face(c+k*a-b-d,c+k*a+b-d,c+k*a+b+d,c+k*a-b+d,col,k*X)
		batch.face(c+k*b-a-d,c+k*b+a-d,c+k*b+a+d,c+k*b-a+d,col,k*Y)
		batch.face(c+k*d-a-b,c+k*d+a-b,c+k*d+a+b,c+k*d-a+b,col,k*Z)


# Planform corners, skin normal and taper of a structural panel. A ruled surface
# lets the painted stripes share edges exactly with the metal beneath them.
func _panel(a: Vector3,b: Vector3,c: Vector3,d: Vector3,n: Vector3,h: float,col: Color,bands=[]):
	var lo = -n*h
	var hi = n*h
	var tip = 0.39
	var stops = [[0.0,col]]
	if not simple:
		stops.append_array(bands)
	stops.append([1.0,col])
	for k in range(1,stops.size()):
		var p = stops[k-1][0]
		var q = stops[k][0]
		var shade = stops[k-1][1]
		for side in [-1.0,1.0]:
			var top = hi*side
			batch.face((a+top).lerp(b+top*tip,p),(a+top).lerp(b+top*tip,q),(d+top).lerp(c+top*tip,q),(d+top).lerp(c+top*tip,p),shade,n*side)
		batch.face((a+lo).lerp(b+lo*tip,p),(a+lo).lerp(b+lo*tip,q),(a+hi).lerp(b+hi*tip,q),(a+hi).lerp(b+hi*tip,p),shade,-Z)
		batch.face((d+lo).lerp(c+lo*tip,p),(d+lo).lerp(c+lo*tip,q),(d+hi).lerp(c+hi*tip,q),(d+hi).lerp(c+hi*tip,p),shade,Z)
	batch.face(b+lo*tip,c+lo*tip,c+hi*tip,b+hi*tip,col,b-a)
	batch.face(a+lo,d+lo,d+hi,a+hi,col,a-b)

func _stripe(a,b,c,d,shade,normal):
	if not simple:
		batch.face(a,b,c,d,shade,normal)

# Twin swept chevrons on tail and wings. Coordinates are local to each panel.
func _crest(o,x,y,n,col):
	for side in [-1.0,1.0]:
		var leg = x*side
		batch.face(o+y*0.55,o+leg*0.77-y*0.17,o+leg*0.74-y*0.46,o+y*0.22,col,n)
		batch.face(o+y*0.03,o+leg*0.50-y*0.46,o+leg*0.36-y*0.55,o-y*0.19,col,n)

func _wing(s,root,span,leading,tip,edge,back,level,thick,dihedral,colors=true):
	var a = Vector3(root*s,level,leading)
	var b = Vector3(span*s,level+dihedral,tip)
	var c = Vector3(span*s,level+dihedral,edge)
	var d = Vector3(root*s,level,back)
	var band = [[0.055,paint],[0.71,trim],[0.77,accent],[0.88,IVORY],[0.91,trim]] if colors else [[0.836,trim],[0.9,accent]]
	var cut = a.lerp(d,0.80)
	var cut2 = b.lerp(c,0.80)
	_panel(a,b,cut2,cut,Y,thick,trim if colors else paint,band)
	var save = batch
	if not simple:
		var av = a+Y*(thick+0.006)
		var bv = b+Y*(thick*0.39+0.006)
		var cv = c+Y*(thick*0.39+0.006)
		var dv = d+Y*(thick+0.006)
		_stripe(av,bv,bv.lerp(cv,0.065),av.lerp(dv,0.056),trim,Y)
		_stripe(av.lerp(dv,0.06),bv.lerp(cv,0.065),bv.lerp(cv,0.09),av.lerp(dv,0.075),accent,Y)
		for seg in [0.17,0.27,0.70]:
			var l = av.lerp(bv,seg)
			var r = dv.lerp(cv,seg)
			_stripe(l.lerp(r,0.1),l.lerp(r,0.78),l.lerp(r,0.78)+X*0.014,l.lerp(r,0.1)+X*0.014,SEAM,Y)
		# Two shallow access plates add readable scale cues on the near wing
		# without changing its silhouette or distant mesh.
		for station in [0.23,0.52]:
			var front0=av.lerp(bv,station)
			var front1=av.lerp(bv,station+0.075)
			var back0=dv.lerp(cv,station)
			var back1=dv.lerp(cv,station+0.075)
			var hatch_a=front0.lerp(back0,0.18)+Y*0.002
			var hatch_b=front1.lerp(back1,0.18)+Y*0.002
			var hatch_c=front1.lerp(back1,0.43)+Y*0.002
			var hatch_d=front0.lerp(back0,0.43)+Y*0.002
			batch.face(hatch_a,hatch_b,hatch_c,hatch_d,trim,Y)
			var inset_a=front0.lerp(back0,0.20)+Y*0.004
			var inset_b=front1.lerp(back1,0.20)+Y*0.004
			var inset_c=front1.lerp(back1,0.41)+Y*0.004
			var inset_d=front0.lerp(back0,0.41)+Y*0.004
			batch.face(inset_a,inset_b,inset_c,inset_d,paint.lerp(trim,0.28),Y)
		if colors:
			var center = av.lerp(bv,0.51).lerp(dv.lerp(cv,0.51),0.39)
			_crest(center,(bv-av)*0.135-Z*(tip-leading)*0.135,-Z*(edge-tip+back-leading)*0.087,Y,trim)
		_tube(b+Z*0.02,b+Z*0.19,thick*0.50,thick*0.50,GREEN if s>0 else RED,7)
		_tube(c-Z*0.16,c+Z*0.07,thick*0.43,thick*0.38,LED,7)
		batch = Batch.new((cut+cut2)*0.5)
	_panel(cut+Z*0.027,cut2+Z*0.027,c,d,Y,thick*0.86,paint,[[0.15,trim],[0.17,paint],[0.70,trim],[0.91,accent]])
	if not simple:
		_save("Left" if s<0 else "Right")
		batch = save

func _fin(s,base: Vector3,height: float,length: float,sweep: float,cant: float):
	var a = base
	var b = a+Vector3(cant*s,height,sweep)
	var d = a+Z*length
	var c = b+Z*length*0.36
	var n = Vector3(s,-cant/height,0.0).normalized()
	var hinge = a.lerp(d,0.75)
	var end = b.lerp(c,0.75)
	var thick = height*0.036
	_panel(a,b,end,hinge,n,thick,paint,[[0.21,trim],[0.76,IVORY],[0.80,accent],[0.95,trim]])
	var save = batch
	if not simple:
		var h = a.lerp(b,0.49).lerp(d.lerp(c,0.49),0.415)
		for side in [-1.0,1.0]:
			var u = (b-a-Z*sweep-n*side*thick*0.61)*0.34
			_crest(h+n*side*(thick*0.701+0.011),Z*length*0.186,u,n*side,IVORY)
		_tube(b,c,thick*0.42,thick*0.40,trim)
		_tube(c-Z*0.1,c+Z*0.025,thick*0.41,thick*0.38,LED)
		batch = Batch.new((hinge+end)*0.5)
	_panel(hinge+Z*0.026,end+Z*0.026,c,d,n,thick*0.76,trim,[[0.18,paint],[0.75,trim],[0.81,accent]])
	if not simple:
		_save("Rudder")
		batch = save

func _elevator(s,root,tip,base,reach,level,rise):
	var a = Vector3(s*root,level,base)
	var b = Vector3(s*tip,level+rise,base+reach*0.64)
	var c = Vector3(s*tip,level+rise,base+reach*0.97)
	var d = Vector3(s*(root+reach*0.18),level,base+reach)
	var save = batch
	if not simple:
		batch = Batch.new((a+b+c+d)*0.25)
	_panel(a,b,c,d,Y,reach*0.022,paint,[[0.63,trim],[0.7,accent],[0.78,trim]])
	if not simple:
		_save("Elevator")
		batch = save

func _landing(stride,front,rear,level,h):
	if simple:
		return
	var save = batch
	for side in [-1.0,0.0,1.0]:
		var p = Vector3(side*stride,level,front if side==0 else rear)
		batch = Batch.new(p)
		var foot = p-Y*h+Z*h*0.14
		_tube(p,foot,h*0.061,h*0.043,METAL)
		_tube(p+Z*h*0.5,p.lerp(foot,0.59),h*0.042,h*0.038,STEEL)
		var r = h*(0.23 if side==0 else 0.237)
		_tube(foot-X*r*0.35,foot+X*r*0.35,r,r,VOID,18)
		_tube(foot-X*r*0.38,foot+X*r*0.38,r*0.63,r*0.63,METAL,14)
		_tube(foot-X*r*0.43,foot+X*r*0.43,r*0.30,r*0.30,STEEL)
		_block(p-Y*h*0.21+X*side*h*0.1,Vector3(0.055,h*0.66,h*0.44),paint)
		_save("Gear")
	batch = save

func _outlet(p: Vector3,r: float):
	if simple:
		_tube(p-Z*r*0.85,p,r*1.10,r*0.94,STEEL,7)
		return
	var save = batch
	batch = Batch.new(p)
	for i in 18:
		var a = TAU*i/18.0
		var b = TAU*(i+1.0)/18.0
		var u = Vector3(cos(a),sin(a),0.0)*r
		var v = Vector3(cos(b),sin(b),0.0)*r
		var color = METAL if i%2==0 else STEEL
		batch.face(p+u*1.16-Z*r*0.91,p+v*1.16-Z*r*0.91,p+v,p+u,color,u+v)
		batch.face(p+u,p+v,p+v*0.9,p+u*0.9,METAL,Z)
		batch.face(p+u*0.9,p+v*0.9,p+v*0.83-Z*r*0.51,p+u*0.83-Z*r*0.51,VOID,-u-v)
	_tube(p-Z*r*0.6,p-Z*r*0.35,r*0.88,r*0.88,WARM,24)
	_tube(p-Z*r*0.31,p-Z*r*0.25,r*0.73,r*0.73,HOT,24)
	_tube(p-Z*r*0.20,p-Z*r*0.15,r*0.51,r*0.51,LED,24)
	_save("Nozzle")
	batch = Batch.new(p)
	_loft([[-0.18,r*0.8,r*0.8,0.0],[0.22,r*0.66,r*0.66,0.0],[0.68,r*0.49,r*0.49,0.0],[1.0,0.006,0.006,0.0]],HOT,p,14)
	_save("Plume")
	batch = save
	recipe.parts.append({"name":"HeatHaze"+str(recipe.exhausts.size()),"pos":p,"mesh":heat_haze_mesh})
	recipe.exhausts.append(p)

func _cockpit(length=1.0):
	var frame = [
		[-5.82,0.046,0.06,0.28],[-5.4,0.30,0.19,0.425],[-4.92,0.434,0.327,0.552],
		[-4.52,0.51,0.435,0.649],[-4.41,0.519,0.45,0.671,trim],[-4.32,0.532,0.47,0.684],
		[-3.81,0.57,0.515,0.729],[-3.33,0.573,0.522,0.742],[-2.85,0.547,0.495,0.721],
		[-2.35,0.443,0.425,0.697],[-2.19,0.403,0.397,0.68,trim],[-1.96,0.34,0.336,0.656,paint],[-1.29,0.156,0.224,0.595,paint]]
	for k in frame:
		k[0] *= length
	_loft(frame,GLASS,Vector3.ZERO,28)
	if simple:
		return
	for s in [-1.0,1.0]:
		for i in range(2,frame.size()-1):
			var p = frame[i]
			var q = frame[i+1]
			var u = Vector3(p[1]*s,p[3],p[0])
			var v = Vector3(q[1]*s,q[3],q[0])
			_tube(u,v,0.045,0.045,trim,6)
			_tube(u-Y*0.043,v-Y*0.043,0.033,0.033,accent,6)


func _fighter(kind):
	var compact = kind=="Wasp"
	var delta = kind=="Vector"
	var fork = kind=="Talon"
	var length = 0.86 if compact else (1.1 if fork else 1.0)
	recipe.cockpit = Vector3(0,1.16,-3.45*length)
	var width = 0.91 if compact else 1.0
	var body = [
		[-8.0,0.018,0.019,-0.26,trim],[-7.62,0.133,0.111,-0.202,trim],[-7.12,0.259,0.237,-0.15,trim],
		[-6.30,0.42,0.376,-0.083,accent],[-6.15,0.441,0.396,-0.063],[-5.41,0.509,0.49,-0.029],
		[-4.46,0.625,0.584,0.029],[-3.56,0.672,0.638,0.068],[-2.51,0.741,0.686,0.071],
		[-1.91,0.894,0.704,0.071],[-0.85,1.08,0.712,0.067],[0.76,1.196,0.675,0.054],
		[2.2,1.24,0.595,0.03],[3.91,1.184,0.53,0.016],[5.21,0.97,0.452,-0.016],
		[5.87,0.78,0.337,-0.026,trim],[6.25,0.511,0.23,-0.073,trim],[6.95,0.152,0.16,-0.1,STEEL]]
	# Narrow dark breaks around service access zones add a readable panel scale
	# to the otherwise broad fuselage while preserving its smooth lofted contour.
	body = _panel_seams(body,[-4.46,-0.85,3.91],0.028)
	for p in body:
		p[0] *= length
		p[1] *= width
	_loft(body,paint,Vector3.ZERO,30,0.84)
	_cockpit(length)
	_loft([[-1.98*length,0.22,0.19,0.746],[-1.62*length,0.352,0.248,0.692],[-0.44,0.368,0.22,0.628],[2.1,0.298,0.206,0.544],[4.77,0.18,0.15,0.359],[5.38,0.031,0.041,0.38]],trim,Vector3.ZERO,16)
	if not simple:
		_tube(Vector3(0,0.87,-0.8),Vector3(0,0.596,3.74),0.05,0.023,accent,8)
		for j in 3:
			_block(Vector3(0,0.833-j*0.019,-0.20+j*0.36),Vector3(0.4,0.025,0.103),accent)
	var span = 5.05 if compact else (6.6 if delta else (6.27 if fork else 5.9))
	var end = 3.04 if compact else (5.15 if delta else (2.02 if fork else 3.35))
	for s in [-1.0,1.0]:
		var pod = Vector3(s*(0.633 if compact else 0.94),-0.129,0.0)
		var front = -2.25*length
		var rear = 6.68*length
		var size = (0.56 if compact else 0.691)
		_loft([[front,0.465,0.465,0.009,trim],[front+0.17,0.504,0.499,0.02,accent],[front+0.25,0.514,0.51,0.032],[-0.59,size*0.98,0.591,0.059],[0.97,size*1.1,0.667,0.045],[3.27,size*1.04,0.685,0.022],[4.78*length,size*0.992,0.652,0.028],[5.35*length,size*0.98,0.64,0.014,trim],[5.58*length,size*0.983,0.643,0.015,STEEL],[rear-0.39,size*0.969,size*0.969,0.0,STEEL]],paint,pod,22,0.81)
		if not simple:
			_loft([[front-0.024,0.39,0.39,0.017],[front+0.01,0.397,0.397,0.019]],VOID,pod,18,0.76)
			for j in 7:
				var k = 1.78+0.121*j
				_tube(pod+Vector3(-0.19,0.696,k),pod+Vector3(0.19,0.696,k),0.036,0.036,trim,5)
			for j in 3:
				var k = 4.74+0.174*j
				_tube(pod+Vector3(-0.21,0.67,k),pod+Vector3(0.21,0.67,k),0.045,0.045,accent,5)
		_outlet(pod+Z*rear,size*0.848)
		# Broad shoulder fairing flows into swept main wing and rear spine.
		_panel(Vector3(s*0.43,0.111,-4.92*length),Vector3(s*1.91,0.24,-0.34),Vector3(s*1.91,0.155,3.75),Vector3(s*0.54,0.126,5.81*length),Y,0.121,paint,[[0.72,trim],[0.815,accent],[0.886,paint]])
		if delta:
			_wing(s,0.996,span,-2.08,3.79,end,5.28,0.137,0.18,-0.08)
			_elevator(s,0.88,2.49,-2.18,1.91,0.26,0.125)
		elif compact:
			_wing(s,0.84,span,-1.24,1.39,end,3.60,0.167,0.113,0.093)
			_elevator(s,0.69,3.28,3.44,2.82,0.094,-0.223)
		elif fork:
			_wing(s,0.87,span,0.597,-0.09,end,4.51,0.159,0.153,-0.08)
			_elevator(s,1.09,4.39,4.45,3.36,0.13,0.21)
		else:
			_wing(s,1.0,span,-1.716,1.93,end,4.14,0.165,0.145,-0.162)
			_elevator(s,1.03,3.85,4.072,3.4,0.14,-0.208)
		if not simple:
			recipe.wingtips.append(Vector3(s*span,0.0,end))
			# Narrow livery stripe under the glass follows the fuselage cross sections.
			for k in range(4,10):
				var p = body[k]
				var q = body[k+1]
				var u = Vector3((p[1]+0.008)*s,p[3],p[0])
				var v = Vector3((q[1]+0.008)*s,q[3],q[0])
				_stripe(u+Y*0.129,v+Y*0.14,v-Y*0.09,u-Y*0.09,trim,s*X)
				_stripe(u-Y*0.09,v-Y*0.09,v-Y*0.145,u-Y*0.145,accent,s*X)
			for j in 5:
				var r = Vector3(s*0.652*width,0.21,(-3.84+j*0.091)*length)
				_block(r,Vector3(0.049,0.15,0.036),trim)
		if not compact:
			_fin(s,Vector3(s*1.1,0.249,2.76*length),1.93 if delta else 2.44,3.77*length,2.08*length,1.41 if delta else 0.885)
	if compact:
		_fin(1.0,Vector3(0,0.40,2.38),2.54,3.70,1.99,0.0)
	_landing(1.07,-3.32,1.72,-0.44,1.022)


func _propeller(p: Vector3,r: float):
	var save = batch
	batch = Batch.new(p)
	_tube(p-Z*r*0.23,p+Z*r*0.09,r*0.05,r*0.18,trim,14)
	for i in 5:
		var d = X.rotated(Z,i*TAU/5.0)
		var q = d.cross(Z)
		_panel(p,p+d*r+q*r*0.074,p+d*r+q*r*0.149,p+q*r*0.125,Z,r*0.019,trim,[[0.86,accent]])
	_save("Prop")
	batch = save

func _heavy(kind):
	var boss = kind=="Leviathan"
	var cargo = kind=="Courier"
	var m = 2.6 if boss else (0.81 if cargo else 1.0)
	var w = 1.14 if cargo else (1.21 if boss else 0.79)
	var span = (19.3 if boss else (15.0 if cargo else 17.5))*m
	recipe.range = 425.0*m
	var forms = [[-13.8,0.095,0.108,0.0,trim],[-13.42,0.88,0.68,-0.04,trim],[-12.53,1.42,1.03,-0.071],[-11.13,1.78,1.59,0.12],[-9.6,1.85,1.83,0.16],[-6.4,1.94,1.91,0.13],[-5.8,1.94,1.91,0.13,accent],[-5.25,1.94,1.91,0.13],[3.62,1.9,1.86,0.15],[6.67,1.79,1.52,0.31,trim],[7.55,1.64,1.41,0.46],[10.42,0.912,0.912,0.85],[13.72,0.21,0.31,1.07,trim]]
	for p in forms:
		p[0] *= m
		p[1] *= m*w
		p[2] *= m
		p[3] *= m
	_loft(forms,paint,Vector3.ZERO,20,0.74)
	var glass = [[-12.48,0.69,0.25,0.77],[-11.65,1.36,0.54,1.02],[-10.64,1.53,0.66,1.25,trim],[-10.07,1.54,0.66,1.23],[-8.27,1.46,0.47,1.28]]
	for p in glass:
		p[0] *= m
		p[1] *= m*w
		p[2] *= m
		p[3] *= m
	_loft(glass,GLASS,Vector3.ZERO,18,0.69)
	for s in [-1.0,1.0]:
		var top = 1.17 if cargo else 0.15
		var end = 3.93 if cargo else (7.28 if boss else 9.68)
		_wing(s,m,span,(-3.61 if cargo else -6.97)*m,(end-2.57)*m,end*m,4.19*m,top*m,0.42*m,0.37*m)
		if not simple:
			recipe.wingtips.append(Vector3(span*s,top*m,end*m))
			for j in 13:
				var p = Vector3(s*1.86*w,0.53,-7.76+0.88*j)*m
				_block(p,Vector3(0.33,0.42,0.42)*m,trim)
				_block(p+X*s*0.043*m,Vector3(0.33,0.26,0.26)*m,LED if boss else GLASS)
		if boss:
			var p = Vector3(5.35*s,0.38,0.54)*m
			_loft([[-6.31*m,0.31*m,0.35*m,0.0,trim],[-3.22*m,1.27*m,0.93*m,0.0],[4.2*m,1.39*m,1.14*m,0.0,accent],[4.8*m,1.35*m,1.12*m,0.0],[8.66*m,1.12*m,0.99*m,0.0],[11.76*m,0.65*m,0.7*m,0.3*m]],paint,p,14,0.52)
			_fin(s,Vector3(s*5.35,0.94,6.32)*m,4.62*m,5.32*m,3.11*m,1.34*m)
			_elevator(s,1.2*m,8.44*m,7.51*m,5.52*m,1.0*m,0.42*m)
			_panel(Vector3(s*1.61,0.44,-9.8)*m,Vector3(s*7.31,0.38,-3.45)*m,Vector3(s*7.31,0.38,-2.32)*m,Vector3(s*1.61,0.44,-5.3)*m,Y,0.18*m,trim,[[0.74,accent]])
		else:
			_elevator(s,0.17*m,6.27*m,7.38*m,5.49*m,(5.09 if cargo else 1.37)*m,0.24*m)
		for j in (3 if boss else 2):
			var x = (8.0+3.05*j if boss else 4.33+3.81*j)*m
			var z = (-1.82+1.34*j if cargo else (-0.23+1.56*j if boss else -0.56+3.19*j))*m
			var p = Vector3(x*s,(top-0.74)*m,z)
			_loft([[-2.54*m,0.69*m,0.69*m,0.0,trim],[-2.31*m,0.78*m,0.78*m,0.0,accent],[-1.98*m,0.8*m,0.8*m,0.0],[1.35*m,0.77*m,0.77*m,0.0,trim],[2.32*m,0.61*m,0.61*m,0.0,STEEL]],paint,p,16)
			if cargo and not simple:
				_propeller(p-2.68*m*Z,1.79*m)
			elif not cargo:
				_outlet(p+2.79*m*Z,0.58*m)
	if not boss:
		_fin(1.0,Vector3(0,0.97,6.25)*m,4.44*m,6.29*m,3.16*m,0.0)
	_landing(1.45*m,-8.81*m,3.05*m,-1.14*m,2.15*m)

func _helicopter():
	_loft([[-5.12,0.047,0.063,-0.54,trim],[-4.79,0.64,0.56,-0.39],[-4.22,1.024,1.09,-0.15],[-2.48,1.25,1.29,-0.018],[-0.22,1.297,1.37,0.09],[1.37,1.26,1.28,0.15],[2.86,0.74,0.77,0.43,trim],[4.44,0.38,0.47,0.57],[7.63,0.221,0.27,0.88,accent],[8.4,0.17,0.22,0.97]],paint,Vector3.ZERO,16,0.83)
	_loft([[-4.96,0.26,0.21,-0.084],[-4.34,1.037,0.8,0.21],[-3.56,1.19,1.02,0.269],[-2.43,1.265,0.902,0.48,trim],[-1.97,1.23,0.83,0.46]],GLASS,Vector3.ZERO,16,0.67)
	for s in [-1.0,1.0]:
		_panel(Vector3(s,0,0),Vector3(3.49*s,-0.48,0.64),Vector3(3.49*s,-0.48,1.23),Vector3(s,0,1.58),Y,0.12,trim,[[0.67,accent]])
		_loft([[-1.57,0.39,0.36,0.0,trim],[-1.44,0.47,0.49,0.0],[0.77,0.521,0.459,0.0],[2.41,0.28,0.31,0.0,trim]],paint,Vector3(0.67*s,1.16,0),14)
		if not simple:
			for j in 3:
				_block(Vector3(s*1.23,0.49,-1.64+j*0.95),Vector3(0.175,0.74,0.80),GLASS)
			_tube(Vector3(s*0.53,-0.052,-4.93),Vector3(s*1.08,-0.063,-4.185),0.058,0.059,trim)
			_tube(Vector3(s*1.08,-0.063,-4.185),Vector3(s*1.272,0.032,-2.43),0.059,0.059,trim)
			_tube(Vector3(s*1.135,-0.071,-3.91),Vector3(s*0.76,1.16,-3.09),0.056,0.061,trim)
			_tube(Vector3(s*1.03,-1.1,-1.51),Vector3(s*1.31,-1.86,-1.51),0.073,0.067,STEEL)
			_tube(Vector3(s*1.03,-1.1,1.04),Vector3(s*1.31,-1.86,1.04),0.073,0.067,STEEL)
			_tube(Vector3(s*1.31,-1.86,-2.52),Vector3(s*1.31,-1.86,2.18),0.101,0.095,STEEL)
	_fin(1.0,Vector3(0,0.69,6.24),2.23,2.34,1.22,0.0)
	_tube(Y,Y*2.34,0.21,0.13,METAL)
	for tail in [true,false]:
		var save = batch
		var pivot = Vector3(0.33,1.67,7.83) if tail else Y*2.33
		var axis = X if tail else Y
		if not simple:
			batch = Batch.new(pivot)
		var r = 1.31 if tail else 7.65
		_tube(pivot-axis*0.23,pivot+axis*0.11,0.17,0.16,trim)
		for j in 4:
			var d = Z.rotated(axis,j*PI/2.0)
			var q = d.cross(axis)
			_panel(pivot,pivot+d*r,pivot+d*r+q*r*0.052,pivot+q*r*0.049,axis,0.033,trim,[[0.86,accent],[0.94,IVORY]])
		if not simple:
			_save("TailRotor" if tail else "Rotor")
			batch = save

func _spire():
	# Faceted shield tower, four-sided foundation and rotating beacon crown.
	_tube(Vector3.ZERO,Y*0.83,5.45,4.78,STEEL,8)
	_tube(Y*0.83,Y*3.29,3.81,2.68,paint,8)
	_tube(Y*3.29,Y*3.77,2.74,2.82,accent,8)
	_tube(Y*3.77,Y*4.43,2.82,2.43,trim,8)
	_tube(Y*4.43,Y*5.85,1.09,0.44,METAL,8)
	for i in 4:
		var u = X.rotated(Y,i*PI*0.5)
		_tube(u*4.54+Y*0.63,u*4.54+Y*2.53,0.61,0.45,trim,6)
		_tube(u*4.54+Y*2.53,u*4.54+Y*2.75,0.45,0.44,RED,6)
	var save = batch
	if not simple:
		batch = Batch.new(Y*5.82)
	_block(Y*6.34,Vector3(5.61,1.57,0.46),trim)
	_block(Y*6.34-Z*0.24,Vector3(5.17,1.14,0.047),accent)
	if not simple:
		for j in 11:
			_block(Y*6.34-Z*0.28+X*(j-5)*0.44,Vector3(0.12,1.01,0.08),HOT)
		_save("Beacon")
		batch = save

func _fallback():
	_loft([[-6.13,0.02,0.05,-0.14,trim],[-1.98,0.76,0.81,0],[2.37,0.87,0.72,0],[5.05,0.41,0.43,0]],paint,Vector3.ZERO,8)
	for s in [-1.0,1.0]:
		_panel(Vector3(0,0,-2.93),Vector3(4.9*s,0,2.42),Vector3(4.9*s,0,3.21),Vector3(0,0,3.79),Y,0.19,paint,[[0.73,accent]])
	_fin(1.0,Vector3(0,0.21,2.04),2.2,2.73,1.5,0.0)
