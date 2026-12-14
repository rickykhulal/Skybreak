shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
uniform sampler2D detail : filter_linear_mipmap,repeat_enable;
uniform vec3 cloud_light;
uniform vec3 shadow;
uniform vec3 sun_dir;
uniform float density;
uniform float layer;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}
void fragment() {
	vec3 ray = wp - CAMERA_POSITION_WORLD;
	vec2 uv = wp.xz * (0.000075+layer*.000031)+TIME*vec2(.00053,.00021)+layer*.31;
	vec3 a = texture(detail,uv).rgb;
	vec3 b = texture(detail,uv*3.97-TIME*vec2(.00032,.00042)).rgb;
	float f = a.r*.48 + a.g*.23 + b.r*.16 + b.b*.07 + a.b*.06;
	float rim = max(dot(normalize(ray),sun_dir),0.0);
	float fog = 1.0-smoothstep(3000.,14000.,length(ray));
	float coverage = smoothstep(.605-.39*density,.75-.22*density,f);
	float light = clamp(.25+.90*(a.g-b.r)+rim*.3 + float(ray.y<0.)*.5,.0,1.0);
	ALBEDO = mix(shadow,cloud_light,light)+pow(rim,20.)*(1.-coverage)*vec3(.77,.41,.22)*(1.-density);
	ALPHA = coverage*fog*smoothstep(8.,110.,abs(ray.y))*.92;
}
