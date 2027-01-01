shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D facade : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 panes[18];
uniform float levels[18];
uniform int silhouette = -1;
uniform float silhouette_alpha = 0.0;

void fragment() {
	vec3 c = texture(facade, UV).rgb;
	for (int i = 0; i < 18; i++) {
		vec4 r = panes[i];
		if (abs(UV.x - r.x) > r.z || abs(UV.y - r.y) > r.w) { continue; }
		vec2 p = (UV - r.xy) / (2.0 * r.zw) + 0.5;
		float edge = smoothstep(0.0, 0.06, p.x) * (1.0 - smoothstep(0.94, 1.0, p.x))
			* smoothstep(0.0, 0.06, p.y) * (1.0 - smoothstep(0.94, 1.0, p.y));
		float luma = dot(c, vec3(0.22, 0.68, 0.10));
		// Preserve window frames and the curtain detail in the original texture.
		vec3 warm = vec3(0.58, 0.27, 0.09) * (0.10 + luma * 1.5);
		c = mix(c, warm, edge * levels[i] * 0.68 * (1.0 - smoothstep(0.13, 0.32, luma)));
		if (i == silhouette) {
			vec2 h = (p - vec2(0.54, 0.35)) / vec2(0.095, 0.105);
			vec2 b = (p - vec2(0.54, 0.70)) / vec2(0.17, 0.26);
			float figure = 1.0 - smoothstep(0.75, 1.12, min(length(h), length(b)));
			c *= 1.0 - figure * silhouette_alpha * edge * 0.65;
		}
	}
	ALBEDO = c;
}
