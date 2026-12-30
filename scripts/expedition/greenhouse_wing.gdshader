shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D floor_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D footprint : filter_linear, repeat_disable;
uniform bool waiting = false;
uniform bool powered = true;
uniform vec2 spore_center = vec2(99.0);
uniform vec2 shift_center = vec2(99.0);
instance uniform vec4 wing_rect = vec4(0.0,0.0,21.0,21.0);
varying vec2 room;
varying vec2 slab;

void vertex() {
	slab = VERTEX.xz;
	room = slab + wing_rect.xy;
}

float hash_at(vec2 p) {
	vec3 a = fract(p.xyx*vec3(0.1031,0.1030,0.0973));
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}

float cloud(vec2 p) {
	vec2 i = floor(p);
	vec2 t = smoothstep(vec2(0.0),vec2(1.0),fract(p));
	float a = mix(hash_at(i),hash_at(i+vec2(1,0)),t.x);
	float b = mix(hash_at(i+vec2(0,1)),hash_at(i+vec2(1,1)),t.x);
	return mix(a,b,t.y);
}

void fragment() {
	vec2 uv = room / 1.65;
	vec3 tile = texture(floor_texture,uv).rgb;
	vec3 n = texture(floor_normal,uv).rgb;
	float rough = texture(floor_roughness,uv).r;
	float stains = texture(floor_roughness,room/12.5+n.xy*0.08).r;
	vec3 mark = texture(footprint,room/42.0+0.5).rgb;
	// Follow the walls of each work area. The common floor has two crossing aisles.
	vec2 q = abs(slab) - wing_rect.zw + vec2(1.62);
	if (wing_rect.z > 20.0) {
		q = vec2(3.12) - abs(room);
	}
	if (waiting) {
		q = abs(abs(room)-vec2(12.0,11.0))-vec2(4.0,1.8);
	}
	float dist = length(max(q,vec2(0.0))) + min(0.0,max(q.x,q.y)) - 0.6;
	float wear = texture(floor_texture,room*0.49+n.xy*0.09).g;
	float lane = waiting ? min(abs(dist),abs(min(abs(room.x),abs(room.y))-2.8)) : abs(dist);
	float paint = (1.0-smoothstep(0.05,0.085,lane))*smoothstep(0.09,0.36,wear);
	float drain = abs(dist+0.43);
	float grate = 1.0-smoothstep(0.115,0.135,drain);
	float slat = abs(fract((abs(room.x)+abs(room.y))*6.5)-0.5);
	float rails = smoothstep(0.083,0.099,drain);
	float slots = 0.13+0.62*smoothstep(0.24,0.40,slat)+rails*0.64;
	float pool = 0.6*cloud(room*0.52)+0.4*cloud(room*1.77+n.xy*0.16);
	float damp = smoothstep(0.51,0.76,stains*0.23+wear*0.15+0.78*pool+mark.g*0.14);
	vec3 colour = tile*vec3(0.29,0.34,0.46);
	colour = mix(colour,vec3(0.66,0.375,0.105),paint*0.83);
	colour = mix(colour,vec3(0.175,0.115,0.084)*slots,grate);
	colour *= mix(1.0,0.64,damp)*(1.0-0.8*mark.b);
	ALBEDO = colour;
	ROUGHNESS = mix(0.49+0.18*rough,0.27+0.075*rough,damp);
	SPECULAR = 0.32;
	METALLIC = grate*0.41;
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = mix(0.48,0.18,damp);
	EMISSION = colour*(vec3(0.065,0.07,0.09)+vec3(1.36,0.26,1.48)*mark.r*(0.14+0.86*damp));
	if (powered) {
		EMISSION += colour*vec3(1.02,0.43,0.09)*mark.g*(0.25+0.75*damp);
	}
	// Either the original mould or the later outbreak can span several slabs.
	vec2 p = room - spore_center;
	vec2 other = room - shift_center;
	if (max(abs(other.x),abs(other.y)) < max(abs(p.x),abs(p.y))) {
		p = other;
	}
	float edge = 3.5 - max(abs(p.x),abs(p.y));
	if (edge >= 0.0) {
		float spread = 0.62*cloud(p*1.55)+0.26*cloud(p*3.1)+0.12*cloud(p*8.2);
		float rim = 1.0-smoothstep(0.035,0.12,edge);
		float thread = 1.0-smoothstep(0.0,0.036,abs(spread-0.51));
		float mat = smoothstep(0.39,0.77,spread+0.45*exp(-length(p)));
		ALBEDO = mix(colour,vec3(0.24,0.066,0.21),0.12+mat*0.52);
		ROUGHNESS = mix(ROUGHNESS,0.27,mat);
		EMISSION += vec3(0.13,0.029,0.115)*(0.08+0.29*mat+thread*0.68+rim*0.75);
	}
}
