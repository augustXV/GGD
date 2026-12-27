extends SceneTree
# Original layered non-musical game audio. Offline bake: Godot --headless --path . --script res://tools/bake_audio.gd
const CATALOG := preload("res://scripts/audio/audio_catalog.gd")
const RATE := 32000
var rng := RandomNumberGenerator.new()

func _initialize() -> void:
	call_deferred("_bake")

func _env(t: float, at: float, attack: float, decay: float) -> float:
	var x := t - at
	if x < 0.0:
		return 0.0
	return minf(1.0,x / maxf(attack,0.0001)) * exp(-x * decay)

func _mode(t: float, at: float, hz: float, damp: float) -> float:
	var x := t - at
	return 0.0 if x < 0.0 else sin(TAU * hz * x) * exp(-damp*x) * minf(1.0,x*900.0)

func _sweep(t: float, start: float, from_hz: float, change: float, damp: float) -> float:
	var x := t-start
	return 0.0 if x < 0.0 else sin(TAU*(from_hz*x+change*x*x*0.5))*_env(t,start,0.008,damp)

func _metal(t: float, at: float, p: float, loss: float = 1.0) -> float:
	return 0.40*_mode(t,at,163.0*p,14.0*loss)+0.29*_mode(t,at,383.0*p,8.0*loss)+0.19*_mode(t,at,721.0*p,13.0*loss)+0.12*_mode(t,at,1283.0*p,19.0*loss)

func _render(id: String, seconds: float, peak: float, looped: bool, variant: int) -> AudioStreamWAV:
	rng.seed = abs(int(id.hash())) + variant * 7919 + 3267
	var p := rng.randf_range(0.86,1.15)
	var shift := rng.randf_range(0.012,0.035)
	var n := roundi(seconds * RATE)
	var overlap := roundi(0.22 * RATE) if looped else 0
	var raw := PackedFloat32Array()
	raw.resize(n + overlap)
	var lp_fast := 0.0
	var lp_mid := 0.0
	var lp_slow := 0.0
	var lp_sub := 0.0
	for i in raw.size():
		var t := float(i)/RATE
		var white := rng.randf_range(-1.0,1.0)
		lp_fast += (white-lp_fast)*0.42
		lp_mid += (white-lp_mid)*0.12
		lp_slow += (white-lp_slow)*0.026
		lp_sub += (white-lp_sub)*0.0026
		var hiss := white-lp_fast
		var grit := (lp_fast-lp_slow)*1.9
		var body := (lp_mid-lp_sub)*3.0
		var air := lp_slow*4.5
		var rumble := lp_sub*10.0
		var y := 0.0
		match id:
			"ambient":
				y = 0.18*sin(TAU*50*t)+0.044*sin(TAU*100*t+0.3)+0.025*sin(TAU*150*t)*(0.6+0.4*sin(TAU*0.5*t))+air*0.23+rumble*0.15
			"raid_ambient":
				y = (0.55+0.45*sin(TAU*t/seconds))*air*0.45+rumble*0.39+0.10*sin(TAU*49*t)+0.035*sin(TAU*101*t+0.5)*sin(TAU*t*0.24)
			"samosbor_ambient":
				y = (0.65+0.35*sin(TAU*t*0.21))*rumble*0.68+air*0.36+0.14*sin(TAU*(38*t+0.6*sin(t)))+0.08*grit*(0.4+0.6*sin(TAU*0.30*t))
			"siren":
				var phase := TAU*(510.0*t-125.0*seconds/TAU*cos(TAU*t/seconds))
				y = (0.75+0.25*sin(TAU*t/seconds))*(0.66*sin(phase)+0.18*sin(phase*2.0)+0.08*sin(phase*3.0))+0.08*grit
			"pump":
				y = (0.76+0.24*sin(TAU*4.0*t))*(0.24*sin(TAU*50*t)+0.16*sin(TAU*100*t)+0.08*sin(TAU*200*t))+0.23*air+0.15*rumble
			"step", "step_wood", "step_metal", "step_gravel":
				y = 0.72*body*_env(t,0.001,0.005,35)+0.25*grit*_env(t,shift,0.005,32)+0.31*_mode(t,0.0,86*p,35)+0.14*grit*_env(t,0.095+shift,0.008,31)
				if id=="step_wood": y += 0.35*_sweep(t,0.015,116*p,-210,23)+0.21*_mode(t,0.05,260*p,25)
				if id=="step_metal": y += 0.38*_metal(t,0.004,p,2.6)+0.22*_metal(t,0.085,p,3.0)
				if id=="step_gravel": y += 0.34*grit*_env(t,0.035,0.008,27)+0.28*hiss*_env(t,0.12,0.008,34)
			"shot":
				y = 0.70*grit*_env(t,0.0,0.001,75)+0.64*body*_env(t,0.002,0.002,24)+0.38*_mode(t,0.0,67*p,15)+0.22*air*_env(t,0.010,0.003,9)+0.21*grit*_env(t,0.125,0.003,35)
			"melee","enemy_hit","hurt":
				y = 0.38*air*_env(t,0.0,0.011,23)+0.67*body*_env(t,shift,0.004,31)+0.30*_mode(t,shift,81*p,24)+0.16*grit*_env(t,0.07,0.005,23)
				if id=="hurt": y += 0.25*_sweep(t,0.02,133*p,-150,9)
				if id=="enemy_hit": y += 0.22*rumble*_env(t,0.01,0.008,14)
			"door_hit","metal_prop","drop":
				y = 0.79*_metal(t,0.002,p)+0.56*body*_env(t,0.0,0.002,32)+0.18*grit*_env(t,shift,0.003,19)+0.14*_mode(t,0.0,64*p,11)
				if id=="drop": y += 0.23*_metal(t,0.15,p*1.1,1.9)+0.28*body*_env(t,0.14,0.003,35)
			"door_open","door_close","hinge_creak":
				var closing := id=="door_close"
				y = 0.34*_metal(t,0.0,p,2.7)+0.15*grit*_env(t,0.045,0.05,4.6)+0.24*_sweep(t,0.075,214*p,250,5)+0.17*_sweep(t,0.12,536*p,-260,5.6)+0.16*rumble*_env(t,0.04,0.05,4.8)
				if closing: y += 0.76*_metal(t,0.43,p,1.4)+0.42*body*_env(t,0.43,0.002,21)
				else: y += 0.22*_metal(t,0.56,p,2.2)
			"lift_call","flashlight","ui_select","ui_cancel","ui_confirm":
				y = 0.45*grit*_env(t,0.002,0.001,80)+0.35*_mode(t,0.003,310*p,37)+0.18*_mode(t,0.006,930*p,44)
				if id=="lift_call": y += 0.25*sin(TAU*95*t)*_env(t,0.036,0.01,15)+0.22*_metal(t,0.14,p,3)
				if id=="ui_confirm": y += 0.28*_mode(t,0.075,490*p,32)
				if id=="ui_cancel": y += 0.20*_sweep(t,0.03,260*p,-700,25)
			"lift_travel":
				var fade := minf(1.0,t*3.0)*minf(1.0,(seconds-t)*3.2)
				y = 0.20*_metal(t,0.0,p,1.9)+fade*(0.39*rumble+0.14*grit+0.18*sin(TAU*(42*t+2.6*sin(t))))+0.34*_metal(t,seconds-0.32,p,1.8)
			"lift_arrival":
				y = 0.36*rumble*_env(t,0.0,0.016,9)+0.72*_metal(t,0.08,p,1.1)+0.28*_metal(t,0.47,p*1.2,2.1)+0.14*_mode(t,0.43,640*p,8)
			"loot","pickup","clue","stabilize":
				y = 0.24*body*_env(t,0.0,0.004,22)+0.49*grit*_env(t,0.02,0.014,13)+0.24*grit*_env(t,0.13+shift,0.01,16)
				if id=="loot": y += 0.24*_metal(t,0.19,p*1.7,3.4)
				if id=="pickup": y += 0.22*_metal(t,0.065,p,2.6)
				if id=="clue": y += 0.17*hiss*_env(t,0.08,0.009,22)
				if id=="stabilize": y += 0.13*_metal(t,0.24,p*1.5,3.1)
			"rubble":
				y = 0.60*body*_env(t,0.0,0.004,15)+0.43*grit*_env(t,0.045,0.008,8)+0.28*body*_env(t,0.21,0.010,13)+0.23*grit*_env(t,0.39,0.005,17)+0.15*_mode(t,0.03,76*p,10)
			"repair","machine":
				y = 0.40*_metal(t,0.0,p,2)+0.34*_metal(t,0.18,p*1.12,2.9)+0.31*_metal(t,0.38,p*0.94,2)+0.14*grit*_env(t,0.08,0.03,7)
				if id=="machine": y += 0.28*sin(TAU*96*t)*_env(t,0.13,0.08,4)+0.20*rumble*_env(t,0.18,0.04,5)
			"enemy_death","enemy_attack","enemy_presence","transform","downed":
				var g := 0.55*air+0.46*body+0.17*rumble
				var flutter := 0.56+0.44*sin(TAU*(22.0*p*t+4.0*t*t))
				y = g*flutter*_env(t,0.0,0.025,4.0/seconds)+0.24*_sweep(t,0.0,103*p,-39.0/seconds,4.0/seconds)+0.15*grit*_env(t,0.08,0.05,6.0/seconds)
				if id=="transform": y += 0.27*_sweep(t,0.17,290*p,120,2.0)+0.24*body*_env(t,0.48,0.025,4.0)
				if id=="enemy_attack": y += 0.43*body*_env(t,0.09,0.003,29)
				if id=="downed": y += 0.23*_mode(t,0.0,62*p,9.0)
			"lamp_presence","lamp_charge","lamp_shock":
				# Old fluorescent ballast hum, intermittent electrical arcing and rattling glass.
				var hum := (0.24*sin(TAU*50.0*t)+0.13*sin(TAU*100.0*t)+0.08*sin(TAU*150.0*t))*(0.67+0.33*sin(TAU*12.0*p*t))
				var flicker := pow(maxf(0.0,sin(TAU*(17.0*p*t+0.8*t*t))),7.0)
				y = hum*_env(t,0.0,0.07,2.2/seconds)+0.18*grit*flicker*_env(t,0.0,0.03,3.0/seconds)
				y += 0.10*_mode(t,0.12,1688*p,10.0)+0.09*_mode(t,0.37,2470*p,14.0)
				if id=="lamp_charge": y += 0.46*_sweep(t,0.04,280*p,950,3.2)+0.24*grit*flicker
				if id=="lamp_shock": y += 0.60*hiss*_env(t,0.0,0.004,14.0)+0.46*body*_env(t,0.018,0.003,24.0)+0.27*_sweep(t,0.04,630*p,-790,8.0)
			"slime_crawl","slime_touch","slime_dissolve":
				# Viscous wet drag, asymmetric bubble releases and sizzling.
				var pulse := 0.35+0.65*pow(maxf(0.0,sin(TAU*(3.5*p*t+1.2*t*t))),2.0)
				y = (0.48*air+0.33*body)*pulse*_env(t,0.0,0.06,3.0/seconds)+0.21*_sweep(t,0.08,137*p,-115,7.0)+0.20*_sweep(t,0.31,290*p,-560,10.0)
				if id=="slime_touch": y += 0.58*body*_env(t,0.015,0.003,29.0)+0.21*grit*_env(t,0.07,0.009,13.0)
				if id=="slime_dissolve": y += (0.44*hiss+0.29*grit)*(0.5+0.5*pulse)*_env(t,0.0,0.02,2.8)
			"fused_scrape","fused_grab":
				# Dry aggregate scraping in concrete; the grab breaks through abruptly.
				var rhythm := 0.3+0.7*pow(absf(sin(TAU*5.8*p*t)),3.0)
				y = 0.48*grit*rhythm*_env(t,0.0,0.035,4.5/seconds)+0.35*body*_env(t,0.05,0.03,6.0)+0.16*_mode(t,0.12,102*p,9.0)
				if id=="fused_grab": y += 0.70*body*_env(t,0.008,0.003,26.0)+0.28*_metal(t,0.04,p,3.5)
			"spore_breathe","spore_burst":
				var swell := sin(PI*clampf(t/seconds,0.0,1.0))
				y = (0.53*air+0.26*rumble+0.15*grit)*swell*(0.6+0.4*sin(TAU*3.8*p*t))
				if id=="spore_burst": y += 0.70*body*_env(t,0.0,0.012,7.5)+0.45*hiss*_env(t,0.04,0.03,3.0)+0.22*_sweep(t,0.0,90*p,-70,3.5)
			"pipe_knock","drip":
				if id=="pipe_knock": y = 0.53*_metal(t,0.0,p,1.6)+0.25*_metal(t,0.23,p*0.92,2.2)+0.27*air*_env(t,0.0,0.002,14.0)
				else: y = 0.63*_sweep(t,0.0,660*p,-2900,24)+0.19*_mode(t,0.025,340*p,14)+0.13*grit*_env(t,0.0,0.002,29)
			"samosbor_start":
				y = 0.67*rumble*_env(t,0.0,0.18,1.5)+0.44*air*_env(t,0.02,0.12,2.6)+0.24*_sweep(t,0.0,73*p,-24,2.0)+0.15*_metal(t,0.64,p,2.0)
			"day_start":
				y = 0.34*_metal(t,0.0,p,1.7)+0.22*sin(TAU*51*t)*_env(t,0.14,0.015,7.0)+0.20*_metal(t,0.33,p*1.08,2.6)
		raw[i]=tanh(y*0.95)
	var samples := PackedFloat32Array()
	samples.resize(n)
	if looped:
		# A proper overlap crossfade: the final sample joins the next source sample.
		for i in n:
			if i < n-overlap:
				samples[i]=raw[i+overlap]
			else:
				var j := i-(n-overlap)
				var f := float(j)/maxf(1,overlap-1)
				samples[i]=lerpf(raw[n+j],raw[j],f)
	else:
		var tap1 := int(RATE*0.039)
		var tap2 := int(RATE*0.083)
		var tail := id not in ["ui_select","ui_confirm","ui_cancel","flashlight","lift_call"]
		for i in n:
			var value := raw[i]
			if tail:
				if i>=tap1: value+=raw[i-tap1]*0.14
				if i>=tap2: value+=raw[i-tap2]*0.075
			samples[i]=value*minf(1.0,float(i)/80.0)*minf(1.0,float(n-1-i)/(RATE*0.045))
	var highest := 0.00001
	for v in samples: highest=maxf(highest,absf(v))
	var data := PackedByteArray()
	data.resize(n*2)
	for i in n: data.encode_s16(i*2,roundi(clampf(samples[i]/highest*peak,-0.98,0.98)*32767.0))
	var wav := AudioStreamWAV.new()
	wav.format=AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate=RATE
	wav.data=data
	wav.stereo=false
	return wav

func _bake() -> void:
	var count := 0
	var only := OS.get_cmdline_user_args()
	for id: String in CATALOG.CUES:
		if not only.is_empty() and not id in only:
			continue
		if id in CATALOG.RECORDED:
			continue
		var spec: Array=CATALOG.CUES[id]
		for variant in int(spec[1]):
			var wav := _render(id,float(spec[0]),float(spec[2]),bool(spec[4]),variant)
			var path := ProjectSettings.globalize_path(CATALOG.asset_path(id,variant))
			var err := wav.save_to_wav(path)
			if err!=OK:
				push_error("BAKE FAILED "+path)
				quit(1)
				return
			count+=1
		print("BAKED ",id," x",spec[1])
	print("BAKE COMPLETE: ",count," original sound effects")
	quit(0)