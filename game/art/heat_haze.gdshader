shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
instance uniform float effect_strength = 0.0;
varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	float along = clamp(local_position.z / 1.38, 0.0, 1.0);
	float radius = mix(0.48, 0.73, smoothstep(0.0, 0.26, along));
	radius = mix(radius, 0.61, smoothstep(0.26, 0.68, along));
	radius = mix(radius, 0.035, smoothstep(0.68, 1.0, along));
	float radial = length(local_position.xy);
	float radial_mask = 1.0 - smoothstep(radius * 0.62, radius, radial);
	float axial_mask = smoothstep(0.0, 0.10, along) * (1.0 - smoothstep(0.80, 1.0, along));
	float strength = clamp(effect_strength, 0.0, 1.0);
	float mask = radial_mask * axial_mask * strength;
	vec2 ripple = vec2(
		sin(SCREEN_UV.y * 127.0 + TIME * 2.1),
		cos(SCREEN_UV.x * 103.0 - TIME * 1.7)
	) * 0.0040 * mask;
	ALBEDO = texture(screen_texture, SCREEN_UV + ripple).rgb;
	ALPHA = 0.54 * mask;
}
