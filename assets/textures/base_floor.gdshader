shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D floor_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_span = 2.4;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453); }
float broad_wear(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1.0,0.0)), f.x),
		mix(hash(cell + vec2(0.0,1.0)), hash(cell + vec2(1.0)), f.x), f.y);
}
void fragment() {
	vec2 p = wp.xz;
	ALBEDO = texture(floor_texture, p / tile_span).rgb * mix(0.78, 1.06, broad_wear(p * 0.19));
	ROUGHNESS = 0.87;
}
