shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Each mesh is batched into one draw. Vertex alpha picks the surface finish.
uniform sampler2D alloy : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform float damage_amount = 0.0;
varying vec3 local_point;
varying vec3 local_normal;

float plate_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453123);
}

float plate_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = plate_hash(cell);
	float b = plate_hash(cell + vec2(1.0,0.0));
	float c = plate_hash(cell + vec2(0.0,1.0));
	float d = plate_hash(cell + vec2(1.0,1.0));
	return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}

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
		// Broad, quiet plate variation breaks up large paint areas without
		// adding texture files or competing with the aircraft's livery.
		float plate = plate_noise(planar * vec2(0.32,0.16));
		float fine_plate = plate_noise(planar * vec2(1.7,0.82));
		ALBEDO *= mix(0.48,1.055,detail.a);
		ALBEDO *= 0.965 + plate * 0.07;
		ROUGHNESS = clamp(0.35 + (plate - 0.5) * 0.12 + (fine_plate - 0.5) * 0.055 + 0.15 * (1.0-detail.a),0.26,0.64);
		vec3 t = dFdx(VERTEX);
		vec3 b = dFdy(VERTEX);
		vec2 du = dFdx(uv);
		vec2 dv = dFdy(uv);
		vec3 tangent = cross(b,NORMAL)*du.x + cross(NORMAL,t)*dv.x;
		vec3 bitan = cross(b,NORMAL)*du.y + cross(NORMAL,t)*dv.y;
		float sc = inversesqrt(max(1e-15,max(dot(tangent,tangent),dot(bitan,bitan))));
		NORMAL = normalize(NORMAL + ((detail.r - 0.5)*tangent + (detail.g - 0.5)*bitan) * sc * 0.42);
	}
	// Sparse soot and chipped paint grow as hull health falls.
	// The effect stays on painted surfaces so metal fittings and exhausts keep their finish.
	float damage = clamp(damage_amount, 0.0, 1.0);
	if (damage > 0.0 && finish == 1.0) {
		vec3 n = abs(local_normal);
		vec2 plane = (n.y >= max(n.z, n.x)) ? local_point.xz : ((n.x >= n.z) ? local_point.yz : local_point.xy);
		float patch = plate_noise(plane * vec2(0.72, 0.44) + vec2(17.3, 8.7));
		float edge = 0.86 - damage * 0.33;
		float scorch = smoothstep(edge - 0.065, edge + 0.065, patch) * smoothstep(0.10, 0.48, damage);
		float chips = smoothstep(0.70, 0.84, plate_noise(plane * 11.0 + vec2(4.1, 13.7))) * scorch;
		ALBEDO = mix(ALBEDO, mix(vec3(0.038, 0.032, 0.028), vec3(0.28, 0.30, 0.32), chips), scorch * 0.76);
		ROUGHNESS = mix(ROUGHNESS, 0.82 - chips * 0.27, scorch);
		METALLIC = mix(METALLIC, 0.16 + chips * 0.67, scorch);
	}
}
