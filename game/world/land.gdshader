shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform sampler2D heights : filter_nearest,repeat_disable;
uniform sampler2D detail : filter_linear_mipmap,repeat_enable;
varying vec3 wp;
varying float wet;
varying float slope;

float sample_h(ivec2 ij) {
	vec2 data = texelFetch(heights, clamp(ij,ivec2(0),ivec2(768)),0).rg;
	return dot(data,vec2(4080.0,15.9375))-128.0;
}
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	ivec2 ij = ivec2(round(wp.xz / 24.0 + 384.0));
	wp.y = sample_h(ij);
	VERTEX.y = wp.y;
	wet = texelFetch(heights,ij,0).b;
	float dx = sample_h(ij+ivec2(1,0))-sample_h(ij-ivec2(1,0));
	float dz = sample_h(ij+ivec2(0,1))-sample_h(ij-ivec2(0,1));
	NORMAL = normalize(vec3(-dx,48,-dz));
	slope = NORMAL.y;
}
void fragment() {
	vec3 n = texture(detail,wp.xz*.0012).rgb;
	vec3 chip = texture(detail,(wp.xz+wp.y*vec2(.47,.68))*.009).rgb;
	vec3 stone = texture(detail,wp.xz*.045).rgb;
	float slope_noise = (n.y-.5)*.18+(chip.z-.5)*.12+(stone.z-.5)*.03;
	float rock = 1.0-smoothstep(.70,.91,slope+slope_noise);
	float moisture = smoothstep(.15,.82,wet+n.x*.55-.28);
	vec3 grass = mix(vec3(.235,.218,.091),vec3(.031,.090,.054),moisture);
	grass *= (vec3(.60)+vec3(.86,.77,.56)*n.x) * (.6+n.y*.69);
	vec3 mineral = mix(vec3(.077,.067,.062),vec3(.276,.251,.229),n.z);
	vec3 base = mix(grass,mineral,rock);
	float snowline = wp.y + (n.x-.5)*235.0 + (slope_noise-.03)*430.0;
	base = mix(base,vec3(.81,.86,.92),smoothstep(705.0,861.0,snowline)*smoothstep(.55,.82,slope+slope_noise));
	float sand = 1.0-smoothstep(2.3,11.5,wp.y+(n.z-.5)*9.0);
	base = mix(base,vec3(.56,.426,.231),sand);
	float shadow = smoothstep(.34,.54,texture(detail,wp.xz*.000107+TIME*vec2(.00038,.00012)).g);
	base *= (.82+.27*shadow)*(.56+.55*chip.x+.34*chip.y)*(.76+stone.z*.46);
	ALBEDO = base * mix(.60,1.0,smoothstep(.3,2.3,wp.y));
	ROUGHNESS = .93;
}
