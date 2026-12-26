shader_type spatial;
// 半透明特效（烟雾等，M3 blend=1/4/5）：自发光贴图 + 普通 alpha 混合。
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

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
