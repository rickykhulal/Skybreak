shader_type spatial;
render_mode diffuse_lambert;
uniform float night;
varying vec3 wp;
varying float kind;
varying vec3 norm;
void vertex(){
	wp = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	kind = INSTANCE_CUSTOM.r;
	norm = (MODEL_MATRIX*vec4(NORMAL,0.)).xyz;
}
void fragment(){
	vec3 color = COLOR.rgb;
	float light = .0;
	float spec = .74;
	if (kind > .75) {
		light = 2.0+night*4.;
	} else if (kind>.25 && abs(norm.y)<.5) {
		vec2 coord = vec2(wp.x+wp.z,wp.y)*vec2(.29,.263);
		vec2 tile = fract(coord);
		float win = step(.11,tile.x)*step(.22,tile.y)*step(tile.y,.94);
		color = mix(color,vec3(.032,.073,.106),win*.89);
		spec = .74-win*.47;
		float bright = fract(sin(dot(floor(coord),vec2(8.342,42.052)))*23561.75);
		light = win*night*step(.73,bright)*7.2;
	} else if (abs(norm.y)>.5){
		float f = fract(sin(dot(floor(wp.xz*.4),vec2(.517,48.1)))*1321.21);
		color *= .89+f*.16;
	}
	EMISSION = color * light * (kind>.75?vec3(1.):vec3(1.0,.63,.39));
	ALBEDO = color;
	ROUGHNESS = spec;
}
