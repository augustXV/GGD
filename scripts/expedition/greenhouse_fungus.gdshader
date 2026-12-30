shader_type spatial;
render_mode cull_disabled, diffuse_burley;

void fragment() {
	// UV.y runs from the foot up the gills, over the lip and into the crown.
	float angle = UV.x * TAU;
	float gill = sin(34.0*angle+0.9*sin(9.0*angle+UV.y*5.0)+UV.y*3.0);
	float veins = sin(73.0*angle+0.7*sin(17.0*angle)+4.0*UV.y);
	float lip = 1.0-smoothstep(0.0,0.09,abs(UV.y-0.60));
	float crown = smoothstep(0.52,0.65,UV.y);
	float folds = 0.7+0.25*gill+0.05*veins;
	float rings = sin(UV.y*80.0+2.5*sin(6.0*angle)+veins*0.6);
	vec3 flesh = mix(vec3(0.29,0.13,0.095),vec3(0.94,0.64,0.52),smoothstep(0.0,0.48,UV.y)) * folds;
	vec3 cap = mix(vec3(0.41,0.186,0.42),vec3(0.094,0.032,0.12),smoothstep(0.66,1.0,UV.y));
	cap *= 0.92+0.09*rings+0.12*gill+0.04*veins;
	vec3 tint = mix(flesh,cap,crown) * COLOR.rgb;
	ALBEDO = mix(tint,vec3(0.94,0.61,0.82),lip*0.68);
	ROUGHNESS = 0.42-0.12*lip;
	EMISSION = tint*vec3(0.22,0.17,0.25) + vec3(0.16,0.055,0.13)*lip;
}
