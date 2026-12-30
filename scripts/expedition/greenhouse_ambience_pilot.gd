extends Node3D

# Approved GREENHOUSE atmosphere only. No gameplay noise, extra lamps, physics,
# or global fog. One quiet dedicated voice cannot steal footsteps/combat voices.
const INFECTION := preload("res://scripts/expedition/greenhouse_infection_pilot.gd")
const SPORES_PER_EMITTER := 20
const STEAM_PARTICLES := 12
const VOICES := 1
const EQUIPMENT_KEYS := ["greenhouse/18_pump","greenhouse/40_filter_valve","greenhouse/41_pump_valve","greenhouse/17_filter","greenhouse/03_sink","greenhouse/24_shower"]
const NODE_NAME := "GreenhouseAmbiencePilot"
const ORIGINAL_FLAG := "--greenhouse-air-original"
var sector: ExpeditionSector
var enabled := false
var room: ModularRoom
var spores: Array[GPUParticles3D] = []
var steam: GPUParticles3D
var voice: AudioStreamPlayer3D
var _rng := RandomNumberGenerator.new()
var _cells := {}
var _sources := {}
var _refresh_left := 0.0
var _detail_left := 5.0
var _last_actor := Vector3.INF
var _active_sources: Array[Vector3] = []
var _voice_source := Vector3.INF
var _played := 0
static var _soft_texture: ImageTexture

static func default_enabled() -> bool:
	return ORIGINAL_FLAG not in OS.get_cmdline_user_args()

static func set_for_sector(site: ExpeditionSector, on: bool) -> void:
	if not is_instance_valid(site) or site.biome_id!="GREENHOUSE":
		return
	var pilot := site.get_node_or_null(NODE_NAME)
	if not on and not pilot:
		return
	if not pilot:
		pilot = load("res://scripts/expedition/greenhouse_ambience_pilot.gd").new()
		pilot.name = NODE_NAME
		pilot.sector = site
		site.add_child(pilot)
	pilot.set_enabled(on)

func _ready() -> void:
	add_to_group("greenhouse_ambience_pilot")
	process_mode = Node.PROCESS_MODE_PAUSABLE
	set_process(false)
	_rng.randomize() # separate local audio/visual clock, never uses gameplay RNG
	for r: ModularRoom in sector._get_all_modular_rooms():
		for cell: Vector2i in r.occupied_cells:
			_cells[cell] = r
	for i in 2:
		var emitter := _make_particles(false)
		emitter.name = "Spores%d" % i
		add_child(emitter)
		spores.append(emitter)
	steam = _make_particles(true)
	steam.name = "LocalSteam"
	add_child(steam)
	voice = AudioStreamPlayer3D.new()
	voice.name = "QuietEquipmentVoice"
	voice.bus = &"Ambience"
	voice.unit_size = 3.0
	voice.max_distance = 13.0
	voice.attenuation_filter_cutoff_hz = 4200.0
	voice.attenuation_filter_db = -10.0
	add_child(voice)
	GameManager.phase_changed.connect(_phase_changed)

func set_enabled(on: bool) -> void:
	if enabled == on:
		return
	enabled = on
	sector.set_meta("greenhouse_ambience_pilot_enabled",on)
	set_process(on)
	_suspend()
	room = null
	_last_actor = Vector3.INF
	_refresh_left = 0.0
	_detail_left = _rng.randf_range(4.0,8.0)

func _exit_tree() -> void:
	_suspend()

func _notification(what: int) -> void:
	if what==NOTIFICATION_PAUSED and is_instance_valid(voice):
		# Never play a background event over the pause menu.
		_suspend()
	elif what==NOTIFICATION_UNPAUSED:
		_refresh_left = 0.0

func _phase_changed(phase: int, _day: int) -> void:
	if not enabled:
		return
	if phase!=GameManager.Phase.DAY:
		_suspend()
		_detail_left = _rng.randf_range(5.0,10.0)
	_refresh_left = 0.0

func _suspend() -> void:
	for emitter in spores:
		if is_instance_valid(emitter):
			_stop_emitter(emitter)
	if is_instance_valid(steam):
		_stop_emitter(steam)
	if is_instance_valid(voice):
		voice.stop()
		voice.stream = null
	_voice_source = Vector3.INF
	_active_sources.clear()

static func _texture() -> ImageTexture:
	if not _soft_texture:
		var img := Image.create(32,32,false,Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var p := (Vector2(x,y)+Vector2(0.5,0.5)-Vector2(16,16))/16.0
				var alpha := pow(1.0-smoothstep(0.0,1.0,p.length()),1.7)
				img.set_pixel(x,y,Color(1,1,1,alpha))
		_soft_texture = ImageTexture.create_from_image(img)
	return _soft_texture

static func _make_particles(is_steam: bool) -> GPUParticles3D:
	var emitter := GPUParticles3D.new()
	emitter.amount = STEAM_PARTICLES if is_steam else SPORES_PER_EMITTER
	emitter.lifetime = 2.0 if is_steam else 3.5
	emitter.preprocess = 1.5 if is_steam else 2.4
	emitter.fixed_fps = 30
	emitter.local_coords = true
	emitter.visibility_aabb = AABB(Vector3(-2,-2,-2),Vector3(4,4,4))
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.14,0.08,0.14) if is_steam else Vector3(0.85,0.55,0.85)
	process.direction = Vector3.UP
	process.spread = 22.0 if is_steam else 95.0
	process.initial_velocity_min = 0.17 if is_steam else 0.03
	process.initial_velocity_max = 0.34 if is_steam else 0.13
	process.gravity = Vector3(0,0.055,0) if is_steam else Vector3(0,0.012,0)
	process.scale_min = 0.45 if is_steam else 0.50
	process.scale_max = 1.05 if is_steam else 1.0
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0,0.22,0.72,1.0])
	var alpha := 0.115 if is_steam else 0.52
	var tint := Color(0.78,0.80,0.77) if is_steam else Color(0.84,0.82,0.75)
	ramp.colors = PackedColorArray([Color(tint,0),Color(tint,alpha),Color(tint,alpha*0.68),Color(tint,0)])
	var gradient := GradientTexture1D.new()
	gradient.gradient = ramp
	process.color_ramp = gradient
	emitter.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE*(0.66 if is_steam else 0.095)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _texture()
	mat.roughness = 1.0 # lit, not emissive
	quad.material = mat
	emitter.draw_pass_1 = quad
	emitter.emitting = false
	emitter.hide()
	return emitter

static func _stop_emitter(emitter: GPUParticles3D) -> void:
	emitter.emitting = false
	emitter.hide()

static func _place_emitter(emitter: GPUParticles3D, at: Vector3) -> void:
	if not emitter.emitting or emitter.global_position.distance_squared_to(at)>0.42:
		emitter.emitting = false
		emitter.global_position = at
		emitter.show()
		emitter.restart()
		emitter.emitting = true

func _room_at(at: Vector3) -> ModularRoom:
	var local := sector.to_local(at)
	var cell := Vector2i(roundi(local.x/ExpeditionGenerator.CELL_SIZE),roundi(local.z/ExpeditionGenerator.CELL_SIZE))
	return _cells.get(cell) as ModularRoom

func _room_sources(r: ModularRoom) -> Dictionary:
	if _sources.has(r):
		return _sources[r]
	var colonies: Array[Vector3] = []
	var equipment: Array[Vector3] = []
	for body in INFECTION._wet_props(r):
		var key := ""
		for child in body.get_children():
			if child.has_meta("prop_key"):
				key = str(child.get_meta("prop_key"))
				break
		var shape := body.get_child(0) as CollisionShape3D
		var box := shape.shape as BoxShape3D
		var top := body.to_global(shape.position+Vector3(0,box.size.y*0.5+0.035,box.size.z*0.18))
		if key in EQUIPMENT_KEYS:
			equipment.append(top)
		if key in ["greenhouse/37_fungal_planter","greenhouse/25_cot_infected"] or INFECTION.stage(r)>=3:
			colonies.append(body.to_global(shape.position+Vector3(0,box.size.y*0.5+0.10,box.size.z*0.18)))
	var data := {"colonies":colonies,"equipment":equipment}
	_sources[r] = data
	return data

func _refresh(actor: PlayerController) -> void:
	if not enabled or GameManager.current_phase!=GameManager.Phase.DAY or not is_instance_valid(actor):
		_suspend()
		return
	var next := _room_at(actor.global_position)
	if next!=room:
		_suspend()
		room = next
		_detail_left = _rng.randf_range(4.0,8.0)
	if not is_instance_valid(room) or room.get_meta("floor_biome","")!="GREENHOUSE" or INFECTION.stage(room)==0:
		_suspend()
		return
	var at := actor.global_position
	var data := _room_sources(room)
	_active_sources.clear()
	for source: Vector3 in data.equipment:
		if source.distance_squared_to(at)<=13.0*13.0:
			_active_sources.append(source)
	_active_sources.sort_custom(func(a,b): return a.distance_squared_to(at)<b.distance_squared_to(at))
	if voice.playing and (_voice_source.distance_squared_to(at)>13.0*13.0 or _active_sources.is_empty()):
		voice.stop()
		voice.stream=null
	# Only real powered fixtures with a nearby colony; the spotlight can reveal
	# the same static colony anchors when the circuit is off.
	var candidates: Array[Vector3] = []
	if INFECTION.stage(room)>=2:
		for source: Vector3 in data.colonies:
			if source.distance_squared_to(at)>14.0*14.0:
				continue
			var lit := false
			for lamp in sector.lighting.assigned:
				if lamp.room==room and lamp.kind!="alarm" and lamp.fed and lamp.glow>0.22 and lamp.global_position.distance_squared_to(source)<5.5*5.5:
					lit = true
					break
			if not lit and actor.flashlight and actor.flashlight.is_visible_in_tree():
				var offset: Vector3 = source-actor.flashlight.global_position
				lit = offset.length_squared()<8.5*8.5 and offset.normalized().dot(-actor.flashlight.global_basis.z)>0.77
			if lit:
				candidates.append(source)
	candidates.sort_custom(func(a,b): return a.distance_squared_to(at)<b.distance_squared_to(at))
	var limit := 1 if INFECTION.stage(room)==2 else 2
	for i in spores.size():
		if i<limit and i<candidates.size():
			_place_emitter(spores[i],candidates[i])
		else:
			_stop_emitter(spores[i])
	if not _active_sources.is_empty() and _active_sources[0].distance_squared_to(at)<10.0*10.0 and room.is_lit:
		_place_emitter(steam,_active_sources[0])
	else:
		_stop_emitter(steam)

# Selected from the existing local SFX bank without touching AudioManager's RNG,
# variant history, or its 22 gameplay/world voices.
func _play_detail(cue: String) -> bool:
	if not enabled or GameManager.current_phase!=GameManager.Phase.DAY or get_tree().paused or _active_sources.is_empty() or voice.playing:
		return false
	if cue not in ["drip","hinge_creak"]:
		return false
	var bank: Array = AudioManager._streams.get(cue,[])
	if bank.is_empty():
		return false
	var source: Vector3 = _active_sources[_rng.randi_range(0,mini(1,_active_sources.size()-1))]
	voice.stream = bank[_rng.randi_range(0,bank.size()-1)]
	voice.global_position = source
	_voice_source = source
	voice.pitch_scale = _rng.randf_range(0.90,1.06) if cue=="drip" else _rng.randf_range(0.38,0.50)
	voice.volume_db = -16.5 if cue=="drip" else -20.0
	if AudioManager._occluded(AudioManager._listener.global_position,source):
		voice.volume_db -= 6.0
	voice.play()
	_played+=1
	return true

func _process(delta: float) -> void:
	if not enabled or GameManager.current_phase!=GameManager.Phase.DAY:
		return
	var actor := AudioManager._active_actor() as PlayerController
	if not is_instance_valid(actor):
		_suspend()
		return
	_refresh_left-=delta
	if _refresh_left<=0.0 or actor.global_position.distance_squared_to(_last_actor)>1.0:
		_last_actor=actor.global_position
		_refresh_left=0.25
		_refresh(actor)
	if _active_sources.is_empty():
		return
	_detail_left-=delta
	if _detail_left<=0.0:
		_detail_left=_rng.randf_range(12.0,23.0)
		_play_detail("hinge_creak" if _rng.randf()<0.26 else "drip")

func stats() -> Dictionary:
	var spore_count := 0
	for p in spores:
		if p.emitting and p.visible:
			spore_count+=1
	var vapor := int(steam.emitting and steam.visible) if is_instance_valid(steam) else 0
	return {"emitters":spore_count+vapor,"spore_emitters":spore_count,"steam_emitters":vapor,"particle_cap":spore_count*SPORES_PER_EMITTER+vapor*STEAM_PARTICLES,"pool_emitters":spores.size()+int(is_instance_valid(steam)),"voice_cap":int(is_instance_valid(voice)),"voices":int(is_instance_valid(voice) and voice.playing),"played":_played}
