shader_type spatial;
// 发射/命中特效：自发光贴图 + 加色混合（M3 blend=2/3），不受光照、不写深度。
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D tex : source_color, hint_default_white;
uniform vec2 uv_scroll = vec2(0.0);
uniform float strength = 1.0;

vec3 srgb_to_linear(vec3 c) {
	vec3 lo = c / 12.92;
	vec3 hi = pow((c + vec3(0.055)) / 1.055, vec3(2.4));
	return mix(lo, hi, step(vec3(0.04045), c));
}

void fragment() {
	vec4 c = texture(tex, UV + uv_scroll);
	ALBEDO = srgb_to_linear(c.rgb) * strength;
	ALPHA = c.a;
}
