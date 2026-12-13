// Whisker Grid "designer vinyl toy" shading (see design/ART_BIBLE.md §4).
// - albedo from painted vertex colours (or a texture for eyes)
// - wrap diffuse = soft terminator; warm tint where light turns to shadow = fake subsurface
// - satin specular, optional sharp clearcoat glint (eyes, nose)
// - cool fresnel rim so characters separate from the background
// Works on the Mobile and Compatibility renderers (custom light(), no SSS pass needed).
shader_type spatial;

uniform bool use_texture = false;
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap;
uniform float roughness : hint_range(0.0, 1.0) = 0.86;
uniform float spec_strength : hint_range(0.0, 2.0) = 0.04;
uniform float clearcoat : hint_range(0.0, 4.0) = 0.0;
uniform float wrap : hint_range(0.0, 1.0) = 0.52;
uniform vec4 terminator_tint : source_color = vec4(1.0, 0.78, 0.68, 1.0);
uniform float terminator_amount : hint_range(0.0, 1.0) = 0.18;
uniform vec4 rim_color : source_color = vec4(1.0, 0.96, 0.92, 1.0);
uniform float rim_strength : hint_range(0.0, 2.0) = 0.14;
uniform float rim_power : hint_range(0.5, 8.0) = 3.6;
uniform vec4 tint : source_color = vec4(1.0);      // for silhouettes / flashes

void fragment() {
	vec3 base = use_texture ? texture(albedo_tex, UV).rgb : COLOR.rgb;
	base *= tint.rgb;
	ALBEDO = base;
	ROUGHNESS = roughness;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	// soft plush/velvet peach-fuzz sheen on high-roughness fur
	vec3 sheen_tint = mix(rim_color.rgb, max(base * 1.45, vec3(0.28)), clamp(roughness, 0.0, 1.0) * 0.55);
	EMISSION = sheen_tint * fres * rim_strength * (0.65 + 0.35 * base) * tint.rgb;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float diffuse = clamp((ndl + wrap) / (1.0 + wrap), 0.0, 1.0);
	// warm band right where the light rolls off, like light scattering inside soft vinyl
	float band = clamp(1.0 - abs(ndl + wrap * 0.35) * 2.2, 0.0, 1.0);
	vec3 warm = mix(vec3(1.0), terminator_tint.rgb, band * terminator_amount);
	DIFFUSE_LIGHT += diffuse * warm * ATTENUATION * LIGHT_COLOR / PI;

	vec3 h = normalize(VIEW + LIGHT);
	float ndh = max(dot(NORMAL, h), 0.0);
	float shininess = mix(6.0, 120.0, 1.0 - roughness);
	float facing = clamp(ndl * 3.0, 0.0, 1.0);
	float spec = pow(ndh, shininess) * spec_strength * (shininess + 8.0) / 32.0;
	spec += pow(ndh, 900.0) * clearcoat;
	SPECULAR_LIGHT += spec * facing * ATTENUATION * LIGHT_COLOR;
}
