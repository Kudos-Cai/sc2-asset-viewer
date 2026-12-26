shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// SC2 team colour: the diffuse texture's alpha channel is the mask.
// rgb = mix(team_colour, texture.rgb, texture.a)
uniform sampler2D albedo_tex : source_color, hint_default_white;
uniform sampler2D normal_tex : hint_normal;
uniform sampler2D emissive_tex : source_color, hint_default_black;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform vec4 team_color : source_color = vec4(0.0, 0.26, 1.0, 1.0);
uniform bool use_team_color = true;
uniform bool has_normal = false;
uniform bool has_emissive = false;
uniform float normal_strength = 1.0;
uniform float emissive_strength = 1.0;
uniform float roughness_value = 0.8;
uniform float metallic_value = 0.0;
uniform float team_strength = 1.0;
// 贴图 UV 滚动偏移（坦克履带等：M3 图层 uvOffset 动画有轨道时由主程序驱动）
uniform vec2 uv_scroll = vec2(0.0);

// 运行时加载的 PNG（ImageTexture）在 Compatibility 渲染器里不会因为
// source_color 提示自动做 sRGB→线性解码，贴图会整体偏亮发白（虫族尤其明显）。
vec3 srgb_to_linear(vec3 c) {
	vec3 lo = c / 12.92;
	vec3 hi = pow((c + vec3(0.055)) / 1.055, vec3(2.4));
	return mix(lo, hi, step(vec3(0.04045), c));
}

void fragment() {
	vec2 uv = UV + uv_scroll;
	vec4 texel = texture(albedo_tex, uv);
	vec3 base = srgb_to_linear(texel.rgb) * albedo_color.rgb;
	if (use_team_color) {
		vec3 tinted = mix(team_color.rgb, base, texel.a);
		base = mix(base, tinted, clamp(team_strength, 0.0, 1.0));
	}
	ALBEDO = base;
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, uv).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	}
	if (has_emissive) {
		EMISSION = srgb_to_linear(texture(emissive_tex, uv).rgb) * emissive_strength;
	}
}