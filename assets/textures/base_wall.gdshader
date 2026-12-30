shader_type spatial;
render_mode depth_prepass_alpha, diffuse_burley;

uniform sampler2D wall_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
#include "res://assets/textures/period_pbr.gdshaderinc"
uniform sampler2D detail_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_roughness : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_pbr = false;
uniform bool organic_wear = false;
uniform float wallpaper_print = 0.0;
uniform float detail_span = 2.0;
uniform float photo_mix = 0.0;
uniform float normal_strength = 0.3;
uniform float rough_floor = 0.75;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool glass_blocks = false;
uniform bool greenhouse_band = false;
// Opt-in local finish, never changes alpha, emission, or shadow proxies.
#ifdef RESIDENTIAL_PILOT
instance uniform vec4 residential_palette = vec4(1.0, 1.0, 1.0, 0.0);
#endif
#ifdef RESIDENTIAL_PILOT_V2
instance uniform vec4 residential_finish = vec4(0.0);
#endif
uniform float wall_height = 2.5;
uniform float wall_bottom = 0.0;
uniform vec4 room_clip = vec4(0.0);
uniform vec3 fade_center = vec3(100000.0);
uniform float fade_inner = 3.8;
uniform float fade_radius = 6.0;
uniform float min_opacity = 0.0;
uniform vec3 fade_camera = vec3(0.57735, 0.57735, 0.57735);
varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 world_pos;
varying vec2 wall_distance;
varying vec3 tangent_x;
varying vec3 tangent_z;
varying vec3 vertical_axis;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wall_distance = vec2(dot(world_pos, normalize(MODEL_MATRIX[0].xyz)), -dot(world_pos, normalize(MODEL_MATRIX[2].xyz)));
	tangent_x = normalize(MODELVIEW_MATRIX[0].xyz);
	tangent_z = -normalize(MODELVIEW_MATRIX[2].xyz);
	vertical_axis = (VIEW_MATRIX * vec4(0.0, -1.0, 0.0, 0.0)).xyz;
}

void fragment() {
	vec3 axis = abs(local_normal);
	vec2 uv = vec2(local_pos.x * 0.28, 0.5 - local_pos.y / wall_height);
	if (axis.x > 0.5) {
		uv.x = -local_pos.z * 0.28;
	} else if (axis.y > 0.5) {
		uv = local_pos.xz * 0.28;
	}
	if (!glass_blocks && axis.y < 0.5) {
		uv.x = (axis.x > 0.5 ? wall_distance.y : wall_distance.x) * 0.28;
	}
	float authored_footprint = max(length(dFdx(uv)), length(dFdy(uv)));
	float authored_bias = -0.5 * (1.0 - smoothstep(0.008, 0.025, authored_footprint));
	ALBEDO = texture(wall_texture, uv, authored_bias).rgb * tint.rgb;
	ROUGHNESS = 0.86;
	if (has_pbr && !glass_blocks) {
		vec2 detail_uv = vec2(axis.x > 0.5 ? wall_distance.y : wall_distance.x, -world_pos.y) / detail_span;
		if (axis.y > 0.5) {
			detail_uv = world_pos.xz / detail_span;
		}
		float detail_footprint = max(length(dFdx(detail_uv)), length(dFdy(detail_uv)));
		float detail_bias = -0.5 * (1.0 - smoothstep(0.008, 0.025, detail_footprint));
		vec3 photo = texture(detail_texture, detail_uv, detail_bias).rgb;
		float grain = dot(photo, vec3(0.299, 0.587, 0.114));
		ALBEDO = mix(ALBEDO * mix(0.71, 1.38, grain), photo * tint.rgb, photo_mix);
		ROUGHNESS = max(rough_floor, texture(detail_roughness, detail_uv).r);
		if (wallpaper_print > 0.0 && axis.y < 0.5) {
			// A restrained Soviet diamond print remains readable even on faded paper.
			vec2 grid = detail_uv * detail_span / wallpaper_print;
			vec2 q = abs(fract(grid + vec2(0.5 * mod(floor(grid.y), 2.0), 0.0)) - 0.5);
			float aa = max(length(dFdx(grid)), length(dFdy(grid)));
			float diamond = 1.0 - smoothstep(0.012, 0.035 + aa, abs(q.x + q.y - 0.33));
			float centre = 1.0 - smoothstep(0.032, 0.064 + aa, length(q));
			float ink = (diamond + centre * 0.75) * (1.0 - smoothstep(0.08, 0.23, aa));
#ifdef RESIDENTIAL_PILOT_V2
			// The more worn sage wallpaper uses a quiet stripe instead of
			// repeating the same diamond print in every apartment.
			if (residential_finish.x == 1.0 && residential_finish.z > 0.5) {
				float line = 1.0 - smoothstep(0.035,0.105 + aa,abs(fract(grid.x*0.72)-0.5));
				ink = line * 0.72 * (1.0 - smoothstep(0.08,0.23,aa));
			}
#endif
			#ifdef RESIDENTIAL_PILOT
			ALBEDO *= 1.0 - 0.28 * clamp(ink, 0.0, 1.0) * smoothstep(0.12, 0.33, grain) * (1.0 - 0.38 * residential_palette.w);
#else
			ALBEDO *= 1.0 - 0.28 * clamp(ink, 0.0, 1.0) * smoothstep(0.12, 0.33, grain);
#endif
		}
#ifdef RESIDENTIAL_PILOT
		if (residential_palette.w > 0.0 && axis.y < 0.5) {
            // Patchy capillary damp at the foot of the wall, using the existing
            // photographed grain instead of another texture/noise sample.
            float lower = 1.0 - smoothstep(0.08, 0.48 + 0.48 * grain, local_pos.y + wall_height * 0.5);
            float stain = lower * smoothstep(0.24, 0.78, 1.0 - grain) * residential_palette.w;
            ALBEDO *= residential_palette.rgb * mix(vec3(1.0), vec3(0.58, 0.70, 0.61), stain);
            ROUGHNESS = mix(ROUGHNESS, 0.69, stain * 0.4);
#ifdef RESIDENTIAL_PILOT_V2
			// Baseboard/washed lower paint is a colour finish only. Avoid
			// lintels and glass; the actual fade and geometry remain identical.
			if (wall_bottom < 0.10 && residential_finish.x > 0.0 && residential_finish.x < 2.5) {
				float h = local_pos.y + wall_height * 0.5;
				float trim = 1.0 - smoothstep(0.115, 0.165, h);
				vec3 board = residential_finish.x < 1.5 ? vec3(0.20,0.135,0.085) : vec3(0.11,0.19,0.19);
				ALBEDO = mix(ALBEDO, board * mix(0.82,1.18,grain), trim * 0.84);
				float rub = smoothstep(0.15,0.25,h) * (1.0-smoothstep(0.35,0.80,h));
				ALBEDO *= 1.0 + rub * smoothstep(0.35,0.72,grain) * residential_finish.y * 0.13;
			}
#endif
        }
#endif
		if (organic_wear) {
			float damp = smoothstep(0.2, 0.75, 1.0 - grain) * (0.4 + 0.6 * sin(detail_uv.x * 2.3 + sin(detail_uv.y * 4.0)) * sin(detail_uv.x * 2.3 + sin(detail_uv.y * 4.0)));
			ALBEDO = mix(ALBEDO, ALBEDO * vec3(0.55, 0.84, 0.55), damp * 0.72);
			ROUGHNESS = mix(ROUGHNESS, 0.63, damp * 0.48);
		}
		float detail = 1.0 - smoothstep(0.018, 0.045, max(length(dFdx(detail_uv)), length(dFdy(detail_uv))));
		if (axis.y < 0.5 && detail > 0.01) {
			NORMAL = pbr_normal(normalize(NORMAL), axis.x > 0.5 ? tangent_z : tangent_x, vertical_axis, texture(detail_normal, detail_uv).rg, normal_strength * detail);
		}
	}
	// Cast glass blocks have a recessed centre, thick green edges and mortar.
	// One mesh, no screen texture/refraction pass; physics and shadow proxy stay intact.
	float glass_alpha = 1.0;
	if (greenhouse_band && !glass_blocks && axis.y < 0.5) {
		float h = local_pos.y + wall_height * 0.5 + wall_bottom;
		float grain = dot(ALBEDO, vec3(0.30,0.59,0.11));
		float pits = texture(wall_texture,uv*vec2(4.3,1.6)).r;
		float band = 1.0 - smoothstep(1.17,1.20,h + 0.09 * grain + 0.06*pits);
		vec3 plaster = vec3(0.35,0.26,0.215);
		vec3 paint = mix(plaster, vec3(0.062,0.143,0.15), band);
		float plinth = 0.39 + 0.61 * smoothstep(0.12,0.16,h);
		float wear = 0.29+1.6*grain+0.78*pits;
		ALBEDO = mix(ALBEDO, paint*wear, 0.88) * plinth;
		ROUGHNESS = mix(ROUGHNESS,0.57,band);
	}
	if (glass_blocks) {
		vec2 q = vec2(uv.x / 0.28, local_pos.y + wall_height * 0.5) / 0.24;
		if (axis.y > 0.5) {
			q = local_pos.xz / 0.24;
		}
		vec2 f = fract(q);
		vec2 d = min(f, 1.0 - f);
		float edge = min(d.x, d.y);
		float footprint = max(length(dFdx(q)), length(dFdy(q)));
		float mortar = 1.0 - smoothstep(0.033, 0.056 + footprint * 0.35, edge);
		float rim = 1.0 - smoothstep(0.095, 0.20 + footprint * 0.35, edge);
		float wave = sin((f.x * 4.0 + f.y * 0.54 + 0.18 * sin(f.y * 6.283)) * 6.283);
		float waves = (wave * 0.5 + 0.5) * (1.0 - rim) * (1.0 - smoothstep(0.08, 0.30, footprint));
		float bevel = smoothstep(0.05, 0.10, edge) - smoothstep(0.10, 0.17 + footprint * 0.3, edge);
		vec3 glass_color = mix(vec3(0.12, 0.28, 0.25), vec3(0.30, 0.49, 0.43), waves * 0.30 + bevel * 0.9);
		glass_color = mix(glass_color, vec3(0.08, 0.15, 0.13), rim * 0.35);
		ALBEDO = mix(glass_color, vec3(0.19, 0.20, 0.16), mortar);
		float fresnel = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 3.0);
		glass_alpha = mix(clamp(0.15 + rim * 0.35 + waves * 0.08 + fresnel * 0.16, 0.0, 0.82), 1.0, mortar);
		ROUGHNESS = mix(0.21 + waves * 0.13, 0.92, mortar);
		SPECULAR = mix(0.73, 0.23, mortar);
		EMISSION = vec3(0.045, 0.072, 0.067) * bevel * (1.0 - mortar);
		if (greenhouse_band) {
			float frame = 1.0-smoothstep(0.045,0.077,abs(fract(q.x/8.0+0.5)-0.5)*1.92);
			frame = max(frame,smoothstep(wall_height*0.5-0.16,wall_height*0.5-0.13,abs(local_pos.y)));
			ALBEDO = mix(ALBEDO,vec3(0.096,0.082,0.076),frame);
			glass_alpha = mix(glass_alpha,1.0,frame);
			EMISSION += vec3(0.022,0.054,0.042)*(1.0-frame)*(1.0-mortar);
		}
	}

	// The height of the wall projects an interval onto the floor behind it.
	// Full circular clearing, extended toward camera by the wall projection.
	vec2 direction = normalize(fade_camera.xz + vec2(0.00001));
	vec2 offset = world_pos.xz - fade_center.xz;
	float forward = dot(offset, direction);
	float full_height = wall_height + wall_bottom;
	float reach = full_height * length(fade_camera.xz) / max(fade_camera.y, 0.2);
	float projected_distance = length(offset - direction * clamp(forward, 0.0, reach));
	float floor_y = world_pos.y - local_pos.y - wall_height * 0.5 - wall_bottom;
	float same_floor = 1.0 - smoothstep(0.9, 1.5, abs(floor_y - fade_center.y));
	float reveal = (1.0 - smoothstep(fade_inner, fade_radius, projected_distance)) * same_floor;
	if (room_clip.z > room_clip.x) {
		// Only cut the camera-facing perimeter of the occupied space.
		vec2 lo = world_pos.xz - room_clip.xy;
		vec2 hi = room_clip.zw - world_pos.xz;
		vec2 edge = mix(lo, hi, step(vec2(0.0), direction));
		bool in_room = min(min(lo.x,lo.y), min(hi.x,hi.y)) >= -0.34;
		bool front = (abs(edge.x)<0.36 && abs(direction.x)>0.01)
			|| (abs(edge.y)<0.36 && abs(direction.y)>0.01);
		reveal = (in_room && front) ? 1.0 : 0.0;
	}
	float cut_height = mix(full_height + 0.18, 0.27, reveal);
	float above = smoothstep(cut_height - 0.09, cut_height + 0.14, local_pos.y + wall_height * 0.5 + wall_bottom);
	ALPHA = glass_alpha * (1.0 - (1.0 - min_opacity) * above * smoothstep(0.0, 0.30, reveal));
	if (ALPHA < 0.012) {
		discard;
	}
}
