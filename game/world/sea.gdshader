shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D heights : filter_linear,repeat_disable;
uniform sampler2D detail : filter_linear_mipmap,repeat_enable;
uniform sampler2D panorama : filter_linear_mipmap,repeat_enable;
uniform sampler2D daylight : filter_linear_mipmap,repeat_enable;
uniform float blend;
uniform vec3 sun_dir;
uniform vec3 sky_tint;
uniform vec3 sea_light;
uniform float roughness;
uniform float offset;
uniform float exposure;
uniform float cloud;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}
void fragment() {
	float t = TIME;
	vec3 ray = normalize(wp-CAMERA_POSITION_WORLD);
	vec2 data = texture(heights,(wp.xz/24.0+384.5)/769.0).rg;
	float depth = max(.01,128.0-dot(data,vec2(4080.0,15.9375)));
	vec2 uv = wp.xz*vec2(.0025,.0047);
	vec3 a = texture(detail,uv+vec2(.0024,-.006)*t).rgb;
	vec3 b = texture(detail,uv*4.1+vec2(.011,.012)*t).rgb;
	vec3 c = texture(detail,uv*13.4-vec2(.047,.016)*t).rgb;
	float swell = sin(t*2.5+wp.x*.18+wp.z*.64+a.x*14.0);
	vec2 n = a.rg+b.gb*.57+c.br*.39-.98;
	n.y += swell*.048;
	n *= .24*roughness;
	vec3 normal = normalize(vec3(n.x,1.0,n.y));
	vec3 r = reflect(ray,normal);
	vec2 st = vec2(atan(r.x,-r.z)/TAU + offset, acos(clamp(r.y,.01,1.0))/PI);
	vec3 sky = min(mix(textureLod(panorama,st,1.0).rgb,textureLod(daylight,st,1.0).rgb,blend)*exposure,vec3(2.2))*sky_tint;
	float sun = max(.0,dot(r,sun_dir));
	float fresnel = .049+.64*pow(1.-clamp(dot(-ray,normal),0.,1.),4.4);
	vec3 water = mix(vec3(.015,.29,.291),vec3(.004,.073,.105),smoothstep(0.,68.,depth+a.r*9.0));
	water *= sea_light*(.79+.48*a.x);
	vec3 reflect_color = mix(sky,sea_light*.42,cloud);
	vec3 specular = (pow(sun,1690.0)*5.0+pow(sun,90.0)*.12)*(1.0-cloud)*sky_tint;
	float foam_noise = b.b+.13*swell+n.x*.12;
	float foam = (1.0-smoothstep(.8,5.,depth))*smoothstep(.23,.58,foam_noise);
	float wash = (1.0-smoothstep(4.,17.,depth))*smoothstep(.28,.62,a.b+.12*swell)*.24;
	vec3 shore_tint = mix(sea_light*.72,vec3(.68,.79,.78),clamp(max(sea_light.r,max(sea_light.g,sea_light.b))*.52,0.,1.));
	vec3 rgb = mix(water,reflect_color,fresnel)+specular;
	ALBEDO = mix(rgb,shore_tint,clamp(foam*.86+wash,0.,1.));
}
