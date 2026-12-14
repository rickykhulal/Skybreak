shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Each mesh is batched into one draw. Vertex alpha picks the surface finish.
uniform sampler2D alloy : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 local_point;
varying vec3 local_normal;

void vertex() {
	local_point = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	float finish = round(COLOR.a * 10.0);
	vec3 paint = pow(COLOR.rgb, vec3(2.2));
	ALBEDO = paint;
	METALLIC = 0.34;
	ROUGHNESS = 0.39;
	if (finish == 2.0) {
		// Deep blue interference coating with a warm reflection at grazing angles.
		float rim = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 3.0);
		METALLIC = 0.53;
		ROUGHNESS = 0.106;
		CLEARCOAT = 0.96;
		CLEARCOAT_ROUGHNESS = 0.12;
		ALBEDO = mix(paint, vec3(0.24,0.16,0.075),rim);
		EMISSION = vec3(0.08,0.28,0.41) * (0.04+rim*0.24);
	} else if (finish == 3.0 || finish == 4.0) {
		METALLIC = 0.0;
		EMISSION = paint * (finish == 3.0 ? 4.8 : 1.45);
	} else if (finish == 5.0) {
		METALLIC = 0.83;
		ROUGHNESS = 0.29;
	} else if (finish == 6.0) {
		METALLIC = 0.02;
		ROUGHNESS = 0.77;
	} else {
		vec3 n = abs(local_normal);
		vec2 planar = (n.y >= max(n.z, n.x)) ? local_point.xz : ((n.x >= n.z) ? local_point.yz : local_point.xy);
		vec2 uv = planar * vec2(0.59,0.44);
		vec4 detail = texture(alloy,uv);
		ALBEDO *= mix(0.48,1.055,detail.a);
		ROUGHNESS += 0.15 * (1.0-detail.a);
		vec3 t = dFdx(VERTEX);
		vec3 b = dFdy(VERTEX);
		vec2 du = dFdx(uv);
		vec2 dv = dFdy(uv);
		vec3 tangent = cross(b,NORMAL)*du.x + cross(NORMAL,t)*dv.x;
		vec3 bitan = cross(b,NORMAL)*du.y + cross(NORMAL,t)*dv.y;
		float sc = inversesqrt(max(1e-15,max(dot(tangent,tangent),dot(bitan,bitan))));
		NORMAL = normalize(NORMAL + ((detail.r - 0.5)*tangent + (detail.g - 0.5)*bitan) * sc * 0.42);
	}
}
