shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
varying vec3 lp;
void vertex() {
	lp = VERTEX;
}
void fragment() {
	float z = clamp(lp.z,0.0,1.0);
	float plume = (1.0-z)*(1.0-z);
	float pulse = sin(32.0*z-TIME*15.0) * 0.12;
	float facing = pow(abs(dot(NORMAL,VIEW)),0.62);
	vec3 col = mix(vec3(2.1,0.52,0.095),vec3(0.22,0.57,1.8), smoothstep(0.03,0.34,z));
	ALBEDO = col * (0.95 + pulse);
	ALPHA = plume * (0.11 + facing*0.59);
}
