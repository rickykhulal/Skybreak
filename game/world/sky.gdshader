shader_type sky;
// Longitude is zero down the runway. Both panoramas face the same bearing.
uniform sampler2D panorama : filter_linear, repeat_enable;
uniform sampler2D daylight : filter_linear, repeat_enable;
uniform float blend;
uniform bool has_photo = true;
uniform float offset;
uniform float exposure;
uniform vec3 sun_dir;
uniform vec3 tint;
uniform vec3 haze;
uniform float cloud;
uniform float night;
uniform float storm;

float star(vec3 ray) {
	vec3 cell = ray*430.0;
	vec3 i = floor(cell);
	float value = fract(sin(dot(i,vec3(28.41,73.61,37.7))) * 23854.07);
	float spot = max(0.0, 1.0-length(fract(cell)-0.5)*4.1);
	return spot*step(.969,value)*smoothstep(.03,.3,ray.y);
}
void sky() {
	vec3 dir = EYEDIR;
	float y = max(.007, dir.y);
	vec2 uv = vec2(atan(dir.x,-dir.z)/TAU + offset, acos(min(y,1.0))/PI);
	vec3 image = has_photo ? mix(texture(panorama,uv).rgb,texture(daylight,uv).rgb,blend) : mix(haze*1.5,vec3(.11,.30,.68),smoothstep(0.0,.67,y));
	vec3 c = min(image * exposure,vec3(4.0));
	c *= mix(tint, vec3(.5,.73,.96),smoothstep(.03,.68,y));
	float d = max(dot(dir,sun_dir),0.0);
	vec3 warm = mix(vec3(1.0,.49,.21),vec3(.76,.86,1.0),night);
	c += warm*(pow(d,21.0)*.11 + pow(d,179.0)*.39)*(1.0-night);
	c = mix(c,vec3(.008,.016,.055)+.023*min(image,vec3(3.0))*vec3(.56,.71,1.12),night);
	if (night > .0) { c += star(dir)*2.0; }
	c += (smoothstep(.999908,.99995,d)*7.0+pow(d,1111.0)*1.15)*mix(vec3(1.0,.88,.61),vec3(.44,.73,1.0),night);
	vec3 gray = mix(vec3(.055,.09,.14),vec3(.21,.255,.30),min(dot(image,vec3(.24,.50,.26)),1.0));
	c = mix(c, gray*(1.0-.73*storm)*(1.0-.8*night),cloud);
	c = mix(haze,c,smoothstep(-.095,.03,dir.y));
	COLOR = min(c,vec3(12.0));
}
