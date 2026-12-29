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
#ifdef RESIDENTIAL_PILOT
instance uniform vec4 residential_palette = vec4(1.0, 1.0, 1.0, 0.0);
#endif
#ifdef RESIDENTIAL_PILOT_V2
instance uniform vec4 residential_region = vec4(0.0);
varying vec2 residential_local;
#endif
varying vec3 wp;
varying vec3 floor_x;
varying vec3 floor_z;
void vertex() {
#ifdef RESIDENTIAL_PILOT_V2
	residential_local = VERTEX.xz;
#endif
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
#ifdef RESIDENTIAL_PILOT
		if (!side && residential_palette.w > 0.0) {
            // Existing broad wear separates polished footfall and dull patches.
            ALBEDO *= residential_palette.rgb * mix(1.0, mix(0.78, 1.14, wear), residential_palette.w);
            ROUGHNESS = mix(ROUGHNESS, 0.92, (1.0 - wear) * residential_palette.w * 0.45);
#ifdef RESIDENTIAL_PILOT_V2
			// Only actual flat floor tiles receive a local wear field. The short
			// axis defines circulation, while room thresholds/polished paths fade
			// into their untouched perimeter. No new texture samples.
			if (residential_region.z > 0.0) {
				vec2 half_size = residential_region.xy;
				vec2 edge = half_size - abs(residential_local);
				float margin = min(edge.x, edge.y);
				float border = 1.0 - smoothstep(0.07, 0.35 + wear * 0.35, margin);
				float across = half_size.x > half_size.y ? residential_local.y : residential_local.x;
				float lane = 1.0 - smoothstep(0.30, 1.35, abs(across));
				float threshold = (1.0 - smoothstep(0.15, 1.35, residential_local.y + half_size.y)) *
					(1.0 - smoothstep(0.35, 1.35, abs(residential_local.x)));
				float traffic = residential_region.z < 1.5 ? lane : (residential_region.z < 2.5 ? max(lane * 0.6, threshold) : lane * 0.45);
				float age = residential_region.w;
				ALBEDO *= 1.0 + traffic * (0.10 + age * 0.10) - border * (0.08 + age * 0.14);
				ROUGHNESS = mix(ROUGHNESS, max(rough_floor,0.66), traffic * age * 0.28);
			}
#endif
        }
#endif
		float detail = 1.0 - smoothstep(0.018, 0.045, max(length(dFdx(uv)), length(dFdy(uv))));
		if (detail > 0.01 && abs(dot(NORMAL, cross(floor_z, floor_x))) > 0.8) {
			NORMAL = pbr_normal(normalize(NORMAL), floor_x, floor_z, texture(floor_normal, uv).rg, normal_strength * detail);
		}
	}
}
