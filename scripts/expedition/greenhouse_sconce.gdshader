shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform bool powered = true;
instance uniform bool violet = false;

void fragment() {
	vec2 p = (UV-0.5)*vec2(3.2,1.54);
	vec2 edge = max(abs(p)- (violet ? vec2(0.82,0.049) : vec2(0.105,0.14)),vec2(0.0));
	float d = length(edge);
	float glass = 1.0-smoothstep(0.0,0.022,d);
	float wire = violet ? abs(p.x) : abs(p.y);
	float cage = smoothstep(0.06,0.16,abs(fract(wire*(violet ? 2.45 : 8.0))-0.5));
	vec3 light = violet ? vec3(0.76,0.28,1.0) : vec3(1.0,0.45,0.09);
	float glow = exp(-5.3*d)*(1.0-smoothstep(0.56,0.77,abs(p.y)));
	ALBEDO = light*glow*0.52 + mix(light,vec3(1.0),0.50)*glass*cage*2.7;
	ALPHA = powered ? 1.0 : 0.0;
}
