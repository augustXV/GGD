shader_type spatial;
varying vec2 floor_pos;

void vertex() {
	floor_pos = VERTEX.xz;
}

float grain(vec2 p) {
	return fract(sin(dot(p,vec2(39.346,11.135)))*14378.54);
}

void fragment() {
	vec2 p = mat2(vec2(0.7071,0.7071),vec2(-0.7071,0.7071)) * floor_pos * 6.0;
	vec2 tile = floor(p);
	float offset = mod(tile.x+tile.y,8.0);
	bool horizontal = offset < 4.0;
	vec2 uv = horizontal ? vec2(offset + fract(p.x),fract(p.y)) : vec2(offset - 4.0 + fract(p.y),fract(p.x));
	vec2 origin = horizontal ? tile-vec2(offset,0.) : tile-vec2(0.,offset-4.);
	float plank = grain(origin);
	float seam = min(min(uv.x,4.0-uv.x),min(uv.y,1.0-uv.y));
	float edge = smoothstep(0.0,0.025 + min(0.22,length(fwidth(p))*0.4),seam);
	float lines = sin(uv.y*32.0 + sin(uv.x*2.8+plank*4.0)*0.8);
	float stain = smoothstep(0.25,0.92,sin(p.x*0.056)*cos(p.y*0.077));
	vec3 oak = mix(vec3(0.103,0.05,0.025),vec3(0.265,0.15,0.072),plank);
	ALBEDO = oak * (0.58 + edge*0.42) * (1.0 + lines*0.046 - stain*0.38);
	ROUGHNESS = 0.66 + 0.26*stain;
}
