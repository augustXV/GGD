// The world-projected UV basis is known for axis-aligned wall and floor faces.
vec3 pbr_normal(vec3 n, vec3 tangent, vec3 bitangent, vec2 sample_xy, float strength) {
	vec2 xy = (sample_xy * 2.0 - 1.0) * strength;
	float z = sqrt(max(1.0 - dot(xy,xy), 0.0));
	return normalize(n * z + tangent * xy.x + bitangent * xy.y);
}