shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D floor_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
#include "res://assets/textures/period_pbr.gdshaderinc"
uniform sampler2D floor_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_pbr = false;
uniform vec4 floor_tint : source_color = vec4(1.0);
uniform float normal_strength = 0.3;
uniform float desaturate = 0.0;
uniform sampler2D period_pattern : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab_edge_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float pattern_mix = 0.0;
uniform float pattern_span = 2.4;
varying vec3 world_normal;
uniform float rough_floor = 0.7;
uniform float tile_span = 2.4;
varying vec3 wp;
varying vec3 floor_x;
varying vec3 floor_z;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	floor_x = (VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz;
	floor_z = (VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
float broad_wear(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0,0.0)), f.x),
		mix(hash(cell + vec2(0.0,1.0)), hash(cell + vec2(1.0)), f.x), f.y);
}
void fragment() {
	vec3 axis = abs(world_normal);
	bool side = axis.y < 0.65;
	// Vertical slab edges must never sample a constant XZ line.
	vec2 p = side ? vec2(axis.x > axis.z ? wp.z : wp.x, -wp.y) : wp.xz;
	vec2 uv = p / tile_span;
	float footprint = max(length(dFdx(uv)), length(dFdy(uv)));
	float bias = -0.5 * (1.0 - smoothstep(0.008, 0.025, footprint));
	float wear = broad_wear(wp.xz * 0.19);
	vec3 colour = texture(floor_texture, uv, bias).rgb;
	colour = mix(colour, vec3(dot(colour, vec3(0.299, 0.587, 0.114))), desaturate);
	if (pattern_mix > 0.0 && !side) {
		vec3 pattern = texture(period_pattern, p / pattern_span, bias).rgb;
		colour = mix(colour, pattern * (0.78 + 0.55 * dot(colour, vec3(0.299, 0.587, 0.114))), pattern_mix);
	}
	if (side) {
		colour = texture(slab_edge_texture, p / 2.4, bias).rgb;
	}
	ALBEDO = colour * floor_tint.rgb * mix(0.73, 1.03, wear);
	ROUGHNESS = 0.87;
	if (has_pbr) {
		ROUGHNESS = mix(max(rough_floor, texture(floor_roughness, uv).r), 0.94, (1.0 - wear) * 0.24);
		float detail = 1.0 - smoothstep(0.018, 0.045, max(length(dFdx(uv)), length(dFdy(uv))));
		if (detail > 0.01 && abs(dot(NORMAL, cross(floor_z, floor_x))) > 0.8) {
			NORMAL = pbr_normal(normalize(NORMAL), floor_x, floor_z, texture(floor_normal, uv).rg, normal_strength * detail);
		}
	}
}
