extends Node

const CATALOG := preload("res://scripts/audio/audio_catalog.gd")
const GLOBAL_VOICES := 10
const WORLD_VOICES := 22
const IMPORTANT := ["shot","hurt","downed","lift_travel","lift_arrival","samosbor_start","day_start"]

var _streams: Dictionary = {}
var _last_variant: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _pool: Array[AudioStreamPlayer] = []
var _world_pool: Array[AudioStreamPlayer3D] = []
var _listener: AudioListener3D
var _siren_player: AudioStreamPlayer
var _ambience: Array[AudioStreamPlayer] = []
var _ambient_slot := 0
var _ambient_key := ""
var _ambient_fade: Tween
var _siren_fade: Tween
var _detail_timer := 7.0
var _last_phase := GameManager.Phase.DAY
var _last_ui_ms := -1000

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_load_bank()
	for i in GLOBAL_VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = "SFX"
		add_child(player)
		_pool.append(player)
	for i in WORLD_VOICES:
		var player := AudioStreamPlayer3D.new()
		player.bus = "World"
		player.unit_size = 5.0
		player.max_distance = 34.0
		player.max_db = 0.0
		player.attenuation_filter_cutoff_hz = 5500.0
		player.attenuation_filter_db = -11.0
		add_child(player)
		_world_pool.append(player)
	_listener = AudioListener3D.new()
	add_child(_listener)
	_listener.make_current()
	_siren_player = AudioStreamPlayer.new()
	_siren_player.bus = "Alert"
	_siren_player.volume_db = -5.0
	_siren_player.stream = _variant("siren")
	add_child(_siren_player)
	for i in 2:
		var player := AudioStreamPlayer.new()
		player.bus = "Ambience"
		player.volume_db = -55.0
		add_child(player)
		_ambience.append(player)
	_last_phase = GameManager.current_phase
	GameManager.phase_changed.connect(_on_phase_changed)
	get_tree().node_added.connect(_wire_ui)
	DialogueManager.dialogue_opened.connect(func(_data: Dictionary,_resident: ResidentController) -> void: play_sfx("clue",-15.0))
	DialogueManager.dialogue_closed.connect(func() -> void: play_sfx("ui_cancel",-12.0))

func _wire_ui(node: Node) -> void:
	if node is BaseButton and not node.has_meta("post_desk_audio") and not node.pressed.is_connected(_ui_pressed):
		node.pressed.connect(_ui_pressed)

func _ui_pressed() -> void:
	play_sfx("ui_select",-8.0)

func _exit_tree() -> void:
	if _siren_fade != null and _siren_fade.is_valid(): _siren_fade.kill()
	_stop_ambience()
	if is_instance_valid(_siren_player):
		_siren_player.stop()
		_siren_player.stream = null
	for player in _pool:
		player.stop()
		player.stream = null
	for player in _world_pool:
		player.stop()
		player.stream = null
	_streams.clear()

func _load_bank() -> void:
	for id: String in CATALOG.CUES:
		var spec: Array = CATALOG.CUES[id]
		var variants: Array[AudioStreamWAV] = []
		for i in int(spec[1]):
			var path := CATALOG.asset_path(id,i)
			var stream := load(path) as AudioStreamWAV if ResourceLoader.exists(path) else AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(path))
			if stream == null:
				push_error("Missing game sound: " + path)
				continue
			if bool(spec[4]):
				stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
				stream.loop_begin = 0
				stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
			variants.append(stream)
		_streams[id] = variants

func _variant(id: String) -> AudioStreamWAV:
	var variations: Array = _streams.get(id,[])
	if variations.is_empty():
		return null
	var last := int(_last_variant.get(id,-1))
	var index := _rng.randi_range(0,variations.size()-1)
	if variations.size()>1 and index==last:
		index=(index+1+_rng.randi_range(0,variations.size()-2))%variations.size()
	_last_variant[id]=index
	return variations[index] as AudioStreamWAV

func service_hum() -> AudioStreamWAV:
	return _variant("pump")

func play_sfx(sfx_id: String, volume_db: float = -6.0) -> void:
	if sfx_id=="ui_select":
		var now := Time.get_ticks_msec()
		if now-_last_ui_ms<45:
			return
		_last_ui_ms=now
	var stream := _variant(sfx_id)
	if stream == null:
		return
	var spec: Array = CATALOG.CUES[sfx_id]
	var player := _available_global(sfx_id)
	if player == null:
		return
	player.stream = stream
	player.bus = StringName(spec[3])
	player.volume_db = volume_db + _rng.randf_range(-1.0,0.6)
	player.pitch_scale = _rng.randf_range(0.96,1.04)
	player.set_meta("cue",sfx_id)
	player.play()

func _available_global(id: String) -> AudioStreamPlayer:
	var quietest: AudioStreamPlayer
	for player in _pool:
		if not player.playing:
			return player
		if str(player.get_meta("cue","")) not in IMPORTANT and (quietest==null or player.volume_db<quietest.volume_db):
			quietest=player
	if id in IMPORTANT or str(CATALOG.CUES[id][3])=="UI":
		return quietest
	return null

func play_at(sfx_id: String, position: Vector3, volume_db: float = -6.0, distance: float = 34.0) -> void:
	var stream := _variant(sfx_id)
	if stream == null or not is_instance_valid(_listener):
		return
	var listener_pos := _listener.global_position
	if _listener.is_current() and listener_pos.distance_to(position)>distance:
		return
	var player := _available_world(sfx_id, listener_pos)
	if player == null:
		return
	var bus: String = str(CATALOG.CUES[sfx_id][3])
	player.bus = (&"WorldMuffled" if _occluded(listener_pos,position) else &"World") if bus=="SFX" else StringName(bus)
	player.stream=stream
	player.global_position=position
	player.max_distance=distance
	player.volume_db=volume_db+_rng.randf_range(-1.6,0.6)
	var spread := 0.028 if sfx_id in CATALOG.RECORDED else 0.06
	player.pitch_scale=_rng.randf_range(1.0-spread,1.0+spread)
	player.set_meta("cue",sfx_id)
	player.play()

# One ray at sound start, not per frame. This affects sound only, never enemy hearing.
func _occluded(listener_pos: Vector3, source: Vector3) -> bool:
	var target := source+Vector3.UP*0.65
	if listener_pos.distance_to(target)<1.6 or not _listener.is_inside_tree():
		return false
	var world := _listener.get_world_3d()
	if world==null:
		return false
	var query:=PhysicsRayQueryParameters3D.create(listener_pos,target,PhysicsManager.WORLD_LAYER)
	var hit:=world.direct_space_state.intersect_ray(query)
	return not hit.is_empty() and listener_pos.distance_to(hit.position)<listener_pos.distance_to(target)-0.7

func _available_world(id: String, listener_pos: Vector3) -> AudioStreamPlayer3D:
	var farthest: AudioStreamPlayer3D
	var repeated := 0
	var free: AudioStreamPlayer3D
	for player in _world_pool:
		if not player.playing:
			if free==null: free=player
			continue
		if str(player.get_meta("cue",""))==id:
			repeated+=1
		if str(player.get_meta("cue","")) not in IMPORTANT and (farthest==null or player.global_position.distance_squared_to(listener_pos)>farthest.global_position.distance_squared_to(listener_pos)):
			farthest=player
	if repeated>=5 and id not in IMPORTANT:
		return null
	if free!=null:
		return free
	return farthest if id in IMPORTANT else null

func footstep(actor: Node3D, volume_db: float = -13.0) -> void:
	var pos := actor.global_position
	var key := "step"
	var found_surface := false
	for tile: Node3D in get_tree().get_nodes_in_group("audio_floor_tiles"):
		if absf(tile.global_position.y-pos.y)>0.55 or tile.global_position.distance_squared_to(pos)>180.0:
			continue
		var size: Vector3 = ((tile as MeshInstance3D).mesh as BoxMesh).size
		var local := tile.to_local(pos)
		if absf(local.x)<=size.x*0.5 and absf(local.z)<=size.z*0.5:
			if str(tile.get_meta("audio_surface","")) in ["parquet","living"]:
				key="step_wood"
			found_surface=true
			break
	if not found_surface and ExpeditionManager.is_expedition_active and is_instance_valid(ExpeditionManager.active_sector):
		var sector := ExpeditionManager.active_sector
		var at := sector.to_local(pos)
		var cell := Vector2i(roundi(at.x/ExpeditionGenerator.CELL_SIZE),roundi(at.z/ExpeditionGenerator.CELL_SIZE))
		for room: ModularRoom in sector._get_all_modular_rooms():
			if room.occupied_cells.has(cell):
				var style := str(room.get_meta("room_style",""))
				if style in ["ruins","mold"]: key="step_gravel"
				elif style=="service": key="step_metal"
				break
	play_at(key,pos,volume_db,17.0)

# Independent foley for NPC locomotion; this never emits gameplay noise.
func movement_foley(actor: CharacterBody3D, delta: float) -> void:
	if not is_instance_valid(_listener) or _listener.global_position.distance_squared_to(actor.global_position)>15.0*15.0:
		return
	var speed := Vector2(actor.velocity.x,actor.velocity.z).length()
	if speed<0.8 or not actor.is_on_floor():
		actor.set_meta("audio_step_left",0.1)
		return
	var remaining := float(actor.get_meta("audio_step_left",0.12))-delta
	if remaining<=0.0:
		footstep(actor,-17.0 if speed<3.5 else -13.0)
		remaining=clampf(1.0/speed,0.24,0.52)
	actor.set_meta("audio_step_left",remaining)

func _active_actor() -> Node3D:
	if ExpeditionManager.is_expedition_active and is_instance_valid(ExpeditionManager.squad_manager):
		var leader := ExpeditionManager.squad_manager.get_active_leader()
		if is_instance_valid(leader):
			return leader
	return get_tree().get_first_node_in_group("player") as Node3D

func _process(delta: float) -> void:
	var actor := _active_actor()
	if is_instance_valid(actor):
		_listener.global_position=actor.global_position+Vector3.UP*1.15
		var camera := get_viewport().get_camera_3d()
		if camera!=null:
			_listener.global_basis=camera.global_basis.orthonormalized()
	if not is_instance_valid(actor):
		_stop_ambience()
		return
	var raid := ExpeditionManager.is_expedition_active and is_instance_valid(ExpeditionManager.active_sector)
	var wanted := "samosbor_ambient" if GameManager.current_phase==GameManager.Phase.SAMOSBOR else ("raid_ambient" if raid else "ambient")
	_set_ambience(wanted)
	if not is_instance_valid(actor) or GameManager.current_phase!=GameManager.Phase.DAY:
		return
	# In the approved GREENHOUSE ambience, the one local equipment voice replaces
	# generic random detail events; do not consume its RNG or gameplay voices.
	if raid and ExpeditionManager.active_sector.biome_id=="GREENHOUSE" and ExpeditionManager.active_sector.get_meta("greenhouse_ambience_pilot_enabled",false):
		return
	_detail_timer-=delta
	if _detail_timer<=0.0:
		_detail_timer=_rng.randf_range(12.0,25.0)
		var angle := _rng.randf_range(0,TAU)
		var point := actor.global_position+Vector3(cos(angle),0.3,sin(angle))*_rng.randf_range(6.0,12.0)
		play_at("drip" if _rng.randf()<0.42 else "pipe_knock",point,-13.0,20.0)

func _stop_ambience() -> void:
	if _ambient_key.is_empty(): return
	if _ambient_fade != null and _ambient_fade.is_valid(): _ambient_fade.kill()
	for player in _ambience:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_ambient_key = ""

func _set_ambience(id: String) -> void:
	if id==_ambient_key or _ambience.size()!=2:
		return
	var stream := _variant(id)
	if stream==null:
		return
	if _ambient_fade!=null and _ambient_fade.is_valid():
		_ambient_fade.kill()
	var old := _ambience[_ambient_slot]
	_ambient_slot=1-_ambient_slot
	var current := _ambience[_ambient_slot]
	current.stop()
	current.stream=stream
	current.volume_db=-48.0
	current.play()
	_ambient_key=id
	_ambient_fade=create_tween().set_parallel(true)
	_ambient_fade.tween_property(old,"volume_db",-48.0,1.15)
	_ambient_fade.tween_property(current,"volume_db",-7.0,1.15)
	_ambient_fade.chain().tween_callback(old.stop)

func _on_phase_changed(phase: int, _day: int) -> void:
	if _siren_fade!=null and _siren_fade.is_valid():
		_siren_fade.kill()
	if phase==GameManager.Phase.SIREN or phase==GameManager.Phase.SAMOSBOR:
		_siren_player.pitch_scale=1.0 if phase==GameManager.Phase.SIREN else 0.83
		_siren_player.volume_db=-5.0
		if not _siren_player.playing:
			_siren_player.play()
		if phase==GameManager.Phase.SAMOSBOR and _last_phase!=phase:
			play_sfx("samosbor_start",-4.0)
	else:
		_siren_fade=create_tween()
		_siren_fade.tween_property(_siren_player,"volume_db",-48.0,0.65)
		_siren_fade.tween_callback(_siren_player.stop)
		if _last_phase!=GameManager.Phase.DAY:
			play_sfx("day_start",-7.0)
	_last_phase=phase