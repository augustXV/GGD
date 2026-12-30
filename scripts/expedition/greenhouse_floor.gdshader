shader_type spatial;
render_mode diffuse_burley;

uniform bool atmosphere_pilot = false;
uniform int atmosphere_wet_version = 2;
uniform sampler2D floor_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 hall;

void vertex() {
	hall = VERTEX.xz;
}

float noise_at(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031,0.1030,0.0973));
	v += dot(v,v.yzx + 33.33);
	return fract((v.x+v.y)*v.z);
}

float bank(vec2 p, vec2 half_size) {
	return length(max(abs(p)-half_size,vec2(0.0)));
}

void fragment() {
	vec2 uv = hall / 1.9;
	vec3 tile = texture(floor_texture, uv).rgb;
	vec3 n = texture(floor_normal, uv).rgb;
	float rough = texture(floor_roughness, uv).r;
	vec2 p = abs(hall);
	// A worn service lane rounds the corners of each growing bank.
	vec2 q = p - vec2(3.9,3.8);
	float lane = length(min(q,vec2(0.0))) - max(0.0,min(q.x,q.y));
	float wear = texture(floor_roughness, hall / 13.0 + n.xy * 0.045).r;
	float chip = noise_at(floor(hall * 13.0));
	float paint = (1.0-smoothstep(0.055,0.09,abs(lane-1.6))) * smoothstep(0.06,0.48,chip+0.38-rough*0.56);
	float grate = 1.0-smoothstep(0.12,0.15,abs(lane-0.93));
	float slat = abs(fract((p.x+p.y)*7.0)-0.5);
	float rails = smoothstep(0.09,0.11,abs(lane-0.93));
	float slots = mix(0.22,0.83,smoothstep(0.29,0.4,slat)+rails);
	float distance_to_beds = bank(vec2(p.x-6.0,min(abs(hall.y+8.0),abs(hall.y-13.0))),vec2(3.0,1.35));
	distance_to_beds = min(distance_to_beds,bank(hall-vec2(6.5,5.75),vec2(2.0,1.28)));
	distance_to_beds = min(distance_to_beds,bank(hall*sign(hall.x)-vec2(13.2,6.45),vec2(1.05,3.55)));
	float desk = bank(hall-vec2(-6.45,7.1),vec2(2.5,0.63));
	float cocoon = length(hall+vec2(4.65,4.2));
	float contact = min(min(desk,distance_to_beds),max(0.0,cocoon-0.42));
	float damp = smoothstep(0.36,0.66,wear+0.15*sin(hall.y*1.8+3.0*wear)+0.15*cos(hall.x*2.7+wear*9.0)-0.04*contact);
	vec3 colour = tile * vec3(0.24,0.36,0.48) * mix(0.76,1.08,noise_at(floor(hall*4.0)));
	colour = mix(colour,vec3(0.61,0.32,0.085),paint*0.84);
	colour = mix(colour,vec3(0.16,0.115,0.095)*slots,grate);
	colour *= mix(1.0,0.56,damp) * mix(0.28,1.0,smoothstep(0.0,0.93,contact));
	ALBEDO = colour;
	ROUGHNESS = mix(0.47+0.31*rough,0.14+0.08*rough,damp);
	METALLIC = grate * 0.5;
	NORMAL_MAP = n;
	NORMAL_MAP_DEPTH = mix(0.45,0.16,damp);
	// Soft reflected colour from the living colonies, independent of the electrical circuit.
	float violet = exp(-0.61*distance_to_beds) * (0.22+0.78*damp);
	float amber = exp(-0.98*length(hall-vec2(-7.69,6.5)));
	EMISSION = colour * (vec3(0.13,0.13,0.16) + vec3(1.08,0.21,0.91)*violet + vec3(2.6,0.94,0.17)*amber);
	EMISSION += vec3(0.042,0.02,0.033)*exp(-0.46*cocoon)*damp;
	if (atmosphere_pilot && atmosphere_wet_version == 1) {
		// Dampness follows irrigated banks and drainage; dry traffic lanes stay matte.
		float wet_source = max(exp(-0.85*distance_to_beds),exp(-3.2*abs(lane-0.93)));
		float wet = smoothstep(0.37,0.78,damp*0.55+wet_source*0.48);
		wet *= 1.0-grate;
		ALBEDO = colour * mix(1.08,0.81,wet);
		ROUGHNESS = mix(0.64+0.20*rough,0.20+0.08*rough,wet);
		NORMAL_MAP_DEPTH = mix(0.45,0.15,wet);
		// Small, broken reflections rather than a broad violet wash.
		EMISSION = ALBEDO*(vec3(0.13,0.13,0.16)+vec3(0.92,0.19,0.78)*violet*(0.30+0.90*wet)+vec3(2.4,0.88,0.16)*amber*(0.60+0.65*wet));
		EMISSION += vec3(0.042,0.02,0.033)*exp(-0.46*cocoon)*wet;
	} else if (atmosphere_pilot) {
		// No floor-wide cloud/sine stains: preserve the actual tile, paint and local contact shade.
		vec3 dry = tile*vec3(0.24,0.36,0.48)*0.84;
		dry = mix(dry,vec3(0.61,0.32,0.085),paint*0.84);
		dry = mix(dry,vec3(0.16,0.115,0.095)*slots,grate);
		dry *= mix(0.28,1.0,smoothstep(0.0,0.93,contact));
		// At the bed/pump edge or around the actual central 2.4m grate.
		float drain_edge = bank(hall,vec2(1.2));
		float pump = bank(hall*sign(hall.x)-vec2(12.0,6.45),vec2(0.6,0.7));
		float water_at = min(min(distance_to_beds,pump),drain_edge);
		float wet = (1.0-smoothstep(0.05,0.60,water_at))*(1.0-grate);
		wet *= mix(0.72,1.0,rough);
		if (atmosphere_wet_version == 0) { wet = 0.0; }
		ALBEDO = dry*mix(1.0,0.89,wet);
		ROUGHNESS = mix(0.64+0.16*rough,0.40+0.10*rough,wet);
		SPECULAR = mix(0.25,0.33,wet);
		NORMAL_MAP_DEPTH = mix(0.45,0.35,wet);
		// Same coloured sources and camera fill as B; moisture is not a new coloured light.
		float local_violet = exp(-0.61*distance_to_beds) * (0.22+0.35*wet);
		EMISSION = ALBEDO*(vec3(0.13,0.13,0.16)+vec3(0.92,0.19,0.78)*local_violet*(0.30+0.35*wet)+vec3(2.4,0.88,0.16)*amber*0.60);
	}
}
