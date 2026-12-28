extends Node
const CATALOG := preload("res://scripts/audio/audio_catalog.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool,label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok: failures+=1

func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds,true,false,true).timeout

func _run() -> void:
	var expected := 0
	var valid := 0
	var invalid: Array[String] = []
	var worst_peak := 0.0
	var worst_seam := 0.0
	for id: String in CATALOG.CUES:
		var spec: Array=CATALOG.CUES[id]
		expected+=int(spec[1])
		var variants: Array=AudioManager._streams.get(id,[])
		check(variants.size()==int(spec[1]),"Sound bank "+id+" variants="+str(variants.size()))
		for i in variants.size():
			var path := ProjectSettings.globalize_path(CATALOG.asset_path(id,i))
			var wav := AudioStreamWAV.load_from_file(path)
			var stream: AudioStreamWAV=variants[i]
			var ok := wav!=null and absf(stream.get_length()-float(spec[0]))<0.035 and stream.loop_mode==(AudioStreamWAV.LOOP_FORWARD if bool(spec[4]) else AudioStreamWAV.LOOP_DISABLED)
			if wav!=null and wav.format==AudioStreamWAV.FORMAT_16_BITS:
				var bytes := wav.data
				var peak := 0.0
				var sum_sq := 0.0
				for j in range(0,bytes.size(),2):
					var x := float(bytes.decode_s16(j))/32768.0
					peak=maxf(peak,absf(x));sum_sq+=x*x
				var rms := sqrt(sum_sq/maxf(1.0,float(bytes.size())/2.0))
				worst_peak=maxf(worst_peak,peak)
				ok=ok and peak<0.985 and rms>0.006
				if bool(spec[4]):
					var seam := absf(float(bytes.decode_s16(bytes.size()-2)-bytes.decode_s16(0))/32768.0)
					worst_seam=maxf(worst_seam,seam)
					ok=ok and seam<0.19
			else:
				ok=false
			if ok:valid+=1
			else:invalid.append(id+"_"+str(i))
	check(valid==expected,"All raw WAVs loaded and measured: %d/%d; peak %.3f; worst loop seam %.3f; bad %s" % [valid,expected,worst_peak,worst_seam,invalid])
	for bus in ["Master","SFX","World","Ambience","UI","Alert","WorldMuffled"]:
		check(AudioServer.get_bus_index(bus)>=0,"Mixer bus "+bus)
	check(AudioServer.get_bus_effect(0,0) is AudioEffectHardLimiter,"Master limiter")
	var first := AudioManager._variant("step")
	var second := AudioManager._variant("step")
	check(first!=second,"Footstep variants do not repeat")
	var mode := DisplayServer.get_name()!="headless"
	var main: Node=load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene=main
	await wait(0.35)
	var actor:=get_tree().get_first_node_in_group("player") as PlayerController
	check(actor!=null and AudioManager._listener.global_position.distance_to(actor.global_position)<2.2,"Listener follows controlled actor")
	check(AudioManager._ambient_key=="ambient","Base ambience active")
	var target: PhysicalEnemy = load("res://scenes/enemy_physics.tscn").instantiate()
	main.add_child(target)
	target.set_physics_process(false)
	var forward := -actor.visual_pivot.global_transform.basis.z
	forward.y=0.0
	target.global_position=actor.global_position+forward.normalized()*1.0
	var hp_before:=target.current_hp
	var speed_before:=Engine.time_scale
	actor._melee_strike()
	check(target.current_hp<hp_before,"Real melee contact still deals damage")
	check(is_equal_approx(Engine.time_scale,speed_before),"Melee hit does not slow time")
	target.queue_free()
	AudioManager.play_sfx("ui_select",-8)
	check(AudioManager._pool.any(func(p):return p.get_meta("cue","")=="ui_select" and p.bus=="UI"),"UI audio routed to UI bus")
	AudioManager.play_at("step",actor.global_position,-9.0,17.0)
	check(AudioManager._world_pool.any(func(p): return p.get_meta("cue","")=="step" and p.bus=="World"),"3D footsteps routed to World bus")
	var test_wall:=StaticBody3D.new()
	test_wall.collision_layer=PhysicsManager.WORLD_LAYER
	var collider:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(0.3,2.7,2.0)
	collider.shape=shape
	test_wall.add_child(collider)
	add_child(test_wall)
	test_wall.global_position=actor.global_position+Vector3(1.5,1.1,0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	AudioManager.play_at("door_hit",actor.global_position+Vector3(3.5,0,0),-8.0)
	check(AudioManager._world_pool.any(func(p): return p.get_meta("cue","")=="door_hit" and p.bus=="WorldMuffled"),"Closed wall muffles spatial sound")
	test_wall.queue_free()
	EconomyManager.add_resource("fuel",25)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Real expedition for sound transition")
	await wait(0.55)
	check(AudioManager._ambient_key=="raid_ambient","Raid atmosphere crossfades")
	check(AudioManager.service_hum().loop_mode==AudioStreamWAV.LOOP_FORWARD,"Machine hum loops")
	var old:=GameManager.current_phase
	AudioManager._on_phase_changed(GameManager.Phase.SIREN,1)
	await wait(0.1)
	check(AudioManager._siren_player.playing and AudioManager._siren_player.bus=="Alert","Siren audible through dedicated alert bus")
	AudioManager._on_phase_changed(GameManager.Phase.SAMOSBOR,1)
	check(is_equal_approx(AudioManager._siren_player.pitch_scale,0.83),"Samozbor siren state changes")
	AudioManager._on_phase_changed(old,1)
	if mode:
		if OS.get_cmdline_user_args().has("foley"):
			await _capture_foley(ExpeditionManager.squad_manager.get_active_leader())
		else:
			await _capture_mix(ExpeditionManager.squad_manager.get_active_leader())
	print("AUDIO DESIGN RESULT: %d failures | %d WAVs" % [failures,expected])
	get_tree().quit(failures)

func _capture_mix(actor: PlayerController) -> void:
	var recorder:=AudioEffectRecord.new()
	recorder.format=AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0,recorder)
	recorder.set_recording_active(true)
	await wait(0.7)
	AudioManager.play_at("step",actor.global_position,-9.0)
	await wait(0.28)
	AudioManager.play_at("step_wood",actor.global_position,-10.0)
	await wait(0.28)
	AudioManager.play_at("step_gravel",actor.global_position,-10.0)
	await wait(0.5)
	AudioManager.play_sfx("lift_call",-6.0)
	await wait(0.35)
	AudioManager.play_at("door_open",actor.global_position,-5.0)
	await wait(0.9)
	AudioManager.play_sfx("lift_travel",-5.0)
	await wait(2.2)
	AudioManager.play_sfx("lift_arrival",-5.0)
	await wait(0.9)
	AudioManager.play_at("loot",actor.global_position,-7.0)
	await wait(0.55)
	AudioManager.play_at("metal_prop",actor.global_position+Vector3(3,0,0),-8.0)
	await wait(0.55)
	AudioManager.play_at("enemy_presence",actor.global_position+Vector3(-4,0,3),-9.0)
	await wait(0.85)
	AudioManager.play_at("shot",actor.global_position,-3.0)
	AudioManager.play_at("door_hit",actor.global_position+Vector3(1,0,1),-3.0)
	AudioManager.play_at("hurt",actor.global_position,-5.0)
	await wait(0.9)
	AudioManager._on_phase_changed(GameManager.Phase.SIREN,1)
	await wait(2.2)
	AudioManager._on_phase_changed(GameManager.Phase.SAMOSBOR,1)
	await wait(1.6)
	AudioManager._on_phase_changed(GameManager.Phase.DAY,1)
	await wait(1.0)
	recorder.set_recording_active(false)
	var clip:=recorder.get_recording()
	if clip==null:
		check(false,"Recorded actual master audio")
		return
	var bytes:=clip.data
	var peak:=0.0
	var squares:=0.0
	for i in range(0,bytes.size(),2):
		var sample:=float(bytes.decode_s16(i))/32768.0
		peak=maxf(peak,absf(sample));squares+=sample*sample
	var rms:=sqrt(squares/maxf(1.0,float(bytes.size())/2.0))
	var target:=ProjectSettings.globalize_path("res://.godot/audio_mix_preview.wav")
	var err:=clip.save_to_wav(preload("res://tests/test_artifacts.gd").path(target))
	check(err==OK and clip.get_length()>10.0 and rms>0.005 and peak<0.997,"Real master capture: %.1fs, peak %.1f dBFS, RMS %.1f dBFS" % [clip.get_length(),linear_to_db(peak),linear_to_db(rms)])
func _capture_foley(actor: PlayerController) -> void:
	var recorder:=AudioEffectRecord.new()
	recorder.format=AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0,recorder)
	recorder.set_recording_active(true)
	await wait(0.5)
	for cue in ["step","step_wood","step_metal","step_gravel"]:
		for i in 3:
			AudioManager.play_at(cue,actor.global_position,-10.0,17.0)
			await wait(0.34)
		await wait(0.3)
	for i in 4:
		AudioManager.play_at("shot",actor.global_position,-2.0,48.0)
		await wait(0.78)
	await wait(0.65)
	recorder.set_recording_active(false)
	var clip:=recorder.get_recording()
	if clip==null:
		check(false,"Foley capture exists")
		return
	var peak:=0.0
	var bytes:=clip.data
	for i in range(0,bytes.size(),2):
		peak=maxf(peak,absf(float(bytes.decode_s16(i)))/32768.0)
	var result:=clip.save_to_wav(preload("res://tests/test_artifacts.gd").path(ProjectSettings.globalize_path("res://.godot/step_shot_preview.wav")))
	check(result==OK and clip.get_length()>7.0 and peak<0.997,"Foley capture: %.1fs peak %.1f dBFS" % [clip.get_length(),linear_to_db(peak)])