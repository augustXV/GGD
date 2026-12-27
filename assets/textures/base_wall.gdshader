shader_type spatial;
render_mode depth_prepass_alpha, diffuse_burley;

uniform sampler2D wall_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool glass_blocks = false;
uniform float wall_height = 2.5;
uniform float wall_bottom = 0.0;
uniform vec3 fade_center = vec3(100000.0);
uniform float fade_inner = 3.8;
uniform float fade_radius = 6.0;
uniform float min_opacity = 0.0;
uniform vec3 fade_camera = vec3(0.57735, 0.57735, 0.57735);
varying vec3 local_pos;
varying vec3 local_normal;
varying vec3 world_pos;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 axis = abs(local_normal);
	vec2 uv = vec2(local_pos.x * 0.28, 0.5 - local_pos.y / wall_height);
	if (axis.x > 0.5) {
		uv.x = -local_pos.z * 0.28;
	} else if (axis.y > 0.5) {
		uv = local_pos.xz * 0.28;
	}
	ALBEDO = texture(wall_texture, uv).rgb * tint.rgb;
	ROUGHNESS = 0.86;
	// Cast glass blocks have a recessed centre, thick green edges and mortar.
	// One mesh, no screen texture/refraction pass; physics and shadow proxy stay intact.
	float glass_alpha = 1.0;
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
	float cut_height = mix(full_height + 0.18, 0.27, reveal);
	float above = smoothstep(cut_height - 0.09, cut_height + 0.14, local_pos.y + wall_height * 0.5 + wall_bottom);
	ALPHA = glass_alpha * (1.0 - (1.0 - min_opacity) * above * smoothstep(0.0, 0.30, reveal));
	if (ALPHA < 0.012) {
		discard;
	}
}