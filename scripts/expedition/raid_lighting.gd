extends Node3D

const LAMP := preload("res://scripts/expedition/raid_lamp.gd")
const SHADOW := preload("res://scripts/visual/lamp_shadow.gd")
const LIMIT := 14
const GREENHOUSE_ORIGINAL_FLAG := "--greenhouse-atmosphere-original"
var changes: Dictionary
var circuits := {}
var sectors := {}
var fixtures := {}
var buckets := {}
var pool: Array[OmniLight3D] = []
var assigned: Dictionary = {}
var nearby: Array[LAMP] = []
var dark_glass := StandardMaterial3D.new()
var paints := {}
var clock := 0.0
var surge := false
var timer := 0.0
var refresh_left := 0.0
var click_after := 0.0
var listener := Vector3.INF
var hum := AudioStreamPlayer3D.new()
var starter := AudioStreamPlayer3D.new()
var last_focus := Vector3.INF
var rng := RandomNumberGenerator.new()
var _greenhouse: ExpeditionSector
var _view: Camera3D
var _original: Environment
var _fill: Environment
var _ambient: float
var _contrast: float
var _strength := 0.0
var greenhouse_atmosphere_pilot := false
var greenhouse_wet_version := -1 # uninitialized until a GREENHOUSE floor is installed
# Opt-in benchmark counters; normal play does not time the refresh loop.
# Stable lamps change only on explicit state/power events or phase transitions.
# The full-refresh switch is the original reference / conservative fallback.
var full_refresh := "--full-lamp-refresh" in OS.get_cmdline_user_args()
var _timed_lamps: Array[LAMP] = []
var _schedule_dirty := true
var _scheduled_surge := false
var _last_schedule_clock := -INF
var profile_lamps := false
var lamp_profile := {"ticks":0,"calls":0,"usec":0,"max_usec":0}

func lamp_profile_reset() -> void:
	lamp_profile = {"ticks":0,"calls":0,"usec":0,"max_usec":0}

func invalidate_lamp_schedule() -> void:
	_schedule_dirty = true

func _refresh_fixtures() -> void:
	var started := Time.get_ticks_usec() if profile_lamps else 0
	var calls := 0
	if full_refresh or surge:
		# All working powered lamps may flicker during SAMOSBOR. The full
		# sweep costs less than scheduling them individually; retain old order.
		for room in fixtures:
			for lamp: LAMP in fixtures[room]:
				lamp.refresh(clock,surge)
				calls += 1
		_schedule_dirty = true
	elif _schedule_dirty or surge != _scheduled_surge or clock < _last_schedule_clock:
		# Rebuild in original order after any explicit event or phase change.
		_timed_lamps.clear()
		for room in fixtures:
			for lamp: LAMP in fixtures[room]:
				lamp.refresh(clock,surge)
				calls += 1
				if lamp.needs_clock_refresh(clock,surge):
					_timed_lamps.append(lamp)
		_schedule_dirty = false
	else:
		# Evaluate each timed lamp once on the same 75 ms tick as before;
		# retain its final transition tick before removing it from the list.
		var keep := 0
		for i in _timed_lamps.size():
			var lamp := _timed_lamps[i]
			if not is_instance_valid(lamp):
				continue
			lamp.refresh(clock,surge)
			calls += 1
			if lamp.needs_clock_refresh(clock,surge):
				_timed_lamps[keep] = lamp
				keep += 1
		_timed_lamps.resize(keep)
	_scheduled_surge = surge
	_last_schedule_clock = clock
	if profile_lamps:
		var elapsed := Time.get_ticks_usec()-started
		lamp_profile.ticks += 1
		lamp_profile.calls += calls
		lamp_profile.usec += elapsed
		lamp_profile.max_usec = maxi(lamp_profile.max_usec,elapsed)


static func greenhouse_default_enabled() -> bool:
	return GREENHOUSE_ORIGINAL_FLAG not in OS.get_cmdline_user_args()

func install(site: ExpeditionSector, floor_seed: int) -> void:
	if site.biome_id=="GREENHOUSE":
		_greenhouse = site
	changes = site.floor_memory.get_or_add("lamps",{})
	dark_glass.albedo_color = Color("756e60")
	var rooms := site._get_all_modular_rooms()
	var queue: Array[ModularRoom] = []
	for room: ModularRoom in rooms:
		for node in room.get_children():
			if node is TechPanel and node.service==null:
				_bind(room,node,queue)
	# Each circuit follows connected doors. Limit the number of rooms per panel.
	var remaining := rooms.duplicate()
	while not remaining.is_empty():
		if queue.is_empty():
			var first: ModularRoom = remaining.front()
			var breaker := site._add_tech_panel(first,first.to_global(Vector3(1.1,0.05,1.1)),self)
			_bind(first,breaker,queue)
		var current: ModularRoom = queue.pop_front()
		remaining.erase(current)
		var source: TechPanel = sectors[current]
		for sock in current.get_sockets():
			if circuits[source].size() >= 5: break
			if not sock.is_connected or not sock.connected_to: continue
			var other: Node = sock.connected_to.get_parent()
			while other and not other is ModularRoom: other = other.get_parent()
			if other and not sectors.has(other):
				_bind(other,source,queue)
	for room: ModularRoom in rooms:
		rng.seed = hash([floor_seed,room.get_center_cell(),"lighting"])
		_furnish(room)
		for anchor in room.get_meta("passage_lamps",[]):
			var wall:=_add(room,anchor.at,"wall")
			wall.global_basis=anchor.basis
	for panel: TechPanel in circuits:
		panel.network = self
		panel.room_count = circuits[panel].size()
		var powered: bool = panel.is_activated or (not panel.repaired and posmod(hash([floor_seed,panel.memory_key]),3)!=0)
		panel.is_activated = powered
		if powered: panel.repaired = true
		switch(panel,powered,false)
	# Unique halls have their own lamps outside the modular room circuit pool.
	for light: OmniLight3D in site.find_children("*","OmniLight3D",true,false):
		if light.visible and not light.is_in_group("hand_lights") and not light.get_parent() is CharacterBody3D:
			SHADOW.configure(light)
	for i in LIMIT:
		var source := make_source(i)
		add_child(source)
		pool.append(source)
	_sound(hum,true)
	_sound(starter,false)
	# Approved V2, only for this biome. Use the same live setter as F6 review.
	if _greenhouse:
		set_greenhouse_atmosphere_pilot(greenhouse_default_enabled(),2)

static func make_source(_index: int) -> OmniLight3D:
	var source := OmniLight3D.new()
	source.visible = false
	SHADOW.configure(source)
	source.light_specular = 0.3
	return source

func _bind(room: ModularRoom, panel: TechPanel, queue: Array[ModularRoom]) -> void:
	sectors[room] = panel
	circuits.get_or_add(panel,[]).append(room)
	queue.append(room)

func _add(room: ModularRoom, pos: Vector3, kind: String, phyto := false) -> LAMP:
	var id := "%s/%s/%s" % [room.get_center_cell(),kind,room.to_local(pos).snapped(Vector3.ONE*0.1)]
	var lamp := LAMP.new()
	lamp.setup(room,pos,kind,id,self,rng)
	# Fixtures are physical geometry, not part of the distance-limited light pool.
	lamp.build_visual(phyto)
	var cell := _cell(pos)
	buckets.get_or_add(cell,[]).append(lamp)
	fixtures.get_or_add(room,[]).append(lamp)
	lamp.tree_exiting.connect(_forget_fixture.bind(lamp,room,cell),CONNECT_ONE_SHOT)
	invalidate_lamp_schedule()
	return lamp

func _forget_fixture(lamp: LAMP, room: ModularRoom, cell: Vector2i) -> void:
	# Lamps normally live as long as their floor. Removal must also be safe
	# while the rest of the circuit and its pooled rendering slots survive.
	if fixtures.has(room):
		fixtures[room].erase(lamp)
	if buckets.has(cell):
		buckets[cell].erase(lamp)
	nearby.erase(lamp)
	_timed_lamps.erase(lamp)
	if assigned.has(lamp):
		var light := assigned[lamp] as OmniLight3D
		if is_instance_valid(light):
			light.hide()
		assigned.erase(lamp)
	invalidate_lamp_schedule()
	refresh_left = 0.0

func _furnish(room: ModularRoom) -> void:
	var style: String = room.get_meta("room_style","gallery")
	var factory := style in ["workshop","service","storage","cold"]
	# Convert the layout's task lights into controlled fixtures. Replace broad ambient fills.
	for old: OmniLight3D in room.find_children("*","OmniLight3D",true,false):
		if old.is_in_group("hand_lights") or old.get_parent() is CharacterBody3D: continue
		if old.omni_range<15 and not old.get_parent().has_meta("address"):
			_add(room,old.global_position,"pendant" if factory else ("cage" if room.has_meta("flat_count") else "tube"),old.has_meta("phytolamp"))
		old.hide()
	for anchor in room.get_meta("lamp_anchors",[]):
		var placed:=_add(room,room.to_global(anchor.at),anchor.kind)
		if anchor.has("yaw"): placed.rotation.y=room.global_rotation.y+anchor.yaw
	for stand in room.find_children("*","Node3D",true,false):
		if stand.has_meta("reading_light"):
			_add(room,stand.to_global(stand.get_meta("reading_light")),"desk")
	for item in room.find_children("*","HeavyCargo",true,false):
		if not item.is_in_group("household_items") or item.record.kind not in ["table","desk"]: continue
		var lamp_pos: Vector3 = item.to_global(Vector3(-0.56 if item.record.kind=="desk" else 0.45,0.8,0))
		var desk_lamp := _add(room,lamp_pos,"desk")
		item.set_meta("desk_lamp",desk_lamp)
	var axis: Vector3 = room.get_meta("gallery_axis",Vector3.RIGHT)
	var center := Vector3(room.grid_size.x-1,0,room.grid_size.y-1)*21
	for i in range(-3,4):
		var at := center + axis*i*5.7 + Vector3.UP*2.58
		_add(room,room.to_global(at),"alarm" if i==-3 else ("cage" if room.has_meta("flat_count") else "tube"))
	for zone in room.get_meta("inner_zones",[]):
		var point: Vector2 = (zone.start+Vector2(zone.side_cut,zone.cut))*0.5*zone.side
		var phyto: bool = zone.activity=="seed" and room.get_meta("floor_biome","")=="GREENHOUSE"
		_add(room,room.to_global(Vector3(point.x,2.6,point.y)),"pendant" if factory else "tube",phyto)
	if not room.has_meta("flat_count") and not room.has_meta("inner_zones"):
		for x in [-12,12]:
			for z in [-12,12]:
				_add(room,room.to_global(center+Vector3(x,2.85,z)),"pendant" if factory else "cage")

func switch(panel: TechPanel, powered: bool, stagger := true) -> void:
	var index := 0
	for room: ModularRoom in circuits[panel]:
		var live := powered
		if GameManager.liquidator and room.has_meta("community_id"):
			var block: Dictionary=ExpeditionManager.communities.get(room.get_meta("community_id"),{})
			live=powered and not block.get("blackout",false) and block.get("utilities",{}).get("power",true)
		room.is_lit = live
		for material: ShaderMaterial in room.get_meta("greenhouse_circuit",[]):
			material.set_shader_parameter("powered",live)
		for lamp: LAMP in fixtures[room]:
			lamp.fed = live
			lamp.start_at = clock+0.12+fmod(lamp.phase,0.7)+index*0.08 if powered and stagger else 0.0
			lamp.refresh(clock,surge)
			if stagger: lamp._notify_prompt_updated()
		index += 1
	refresh_left = 0

func material_for(tint: Color) -> StandardMaterial3D:
	if not paints.has(tint):
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = tint
		paints[tint] = mat
	return paints[tint]

func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x/12),floori(at.z/12))

func lamps_near(at: Vector3, radius: float) -> Array[LAMP]:
	var result: Array[LAMP] = []
	var start := _cell(at-Vector3.ONE*radius)
	var end := _cell(at+Vector3.ONE*radius)
	for x in range(start.x,end.x+1):
		for z in range(start.y,end.y+1):
			for lamp: LAMP in buckets.get(Vector2i(x,z),[]):
				if lamp.global_position.distance_squared_to(at)<radius*radius:
					result.append(lamp)
	return result

func lit(at: Vector3) -> bool:
	for lamp in lamps_near(at,9):
		lamp.refresh(clock,surge)
		if lamp.glow<0.25 or lamp.global_position.distance_squared_to(at+Vector3.UP)>pow(lamp.reach*0.73,2): continue
		var ray := PhysicsRayQueryParameters3D.create(at+Vector3.UP,lamp.global_position,PhysicsManager.WORLD_LAYER)
		if get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): return true
	return false

func aimed(camera: Camera3D, mouse: Vector2) -> Node3D:
	if not camera: return null
	var best := 16.0
	var chosen: Node3D
	for lamp in nearby:
		if not lamp.visual.visible or lamp.state=="broken": continue
		var distance := camera.unproject_position(lamp.global_position).distance_to(mouse)
		if distance<best:
			best = distance
			chosen = lamp
	return chosen

func _exit_tree() -> void:
	_restore_view()

func _restore_view() -> void:
	if is_instance_valid(_view) and _view.environment==_fill:
		_view.environment = _original

# Simulate reflected light only in the expedition camera. Never edit the base environment.
func set_greenhouse_atmosphere_pilot(enabled: bool, wet_version := 2) -> void:
	wet_version = clampi(wet_version,0,2)
	if not is_instance_valid(_greenhouse) or (enabled == greenhouse_atmosphere_pilot and wet_version == greenhouse_wet_version):
		return
	greenhouse_atmosphere_pilot = enabled
	greenhouse_wet_version = wet_version
	for room: ModularRoom in _greenhouse._get_all_modular_rooms():
		var floor_node := room.get_node_or_null("Floor") as CSGBox3D
		if not floor_node or not floor_node.material is ShaderMaterial:
			continue
		var material := floor_node.material as ShaderMaterial
		if material.shader.resource_path in ["res://scripts/expedition/greenhouse_floor.gdshader", "res://scripts/expedition/greenhouse_wing.gdshader"]:
			# The hall copy and the wing materials belong only to this floor.
			material.set_shader_parameter("atmosphere_pilot",enabled)
			material.set_shader_parameter("atmosphere_wet_version",wet_version)
	_apply_greenhouse_fill()

func _apply_greenhouse_fill() -> void:
	if not _fill:
		return
	# Keep the original shadow pool, lamp energies, alarms and hand lights.
	var fill_gain := 0.62 if greenhouse_atmosphere_pilot else 1.55
	var flatten := 0.30 if greenhouse_atmosphere_pilot else 1.0
	_fill.ambient_light_energy = _ambient+fill_gain*_strength
	_fill.adjustment_contrast = lerpf(_contrast,1.0,_strength*flatten)

func _update_fill(active: Array[LAMP]) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera!=_view:
		_restore_view()
		_view = camera
		_fill = null
		_strength = 0.0
	if not camera:
		return
	if not _fill:
		_original = camera.environment
		var source := _original if _original else camera.get_world_3d().environment
		if not source:
			return
		_fill = source.duplicate()
		_ambient = source.ambient_light_energy
		_contrast = source.adjustment_contrast
		camera.environment = _fill
	var pos := _greenhouse.to_local(listener)
	var cell := Vector2i(roundi(pos.x/ExpeditionGenerator.CELL_SIZE),roundi(pos.z/ExpeditionGenerator.CELL_SIZE))
	var target := 0.0
	for lamp in active:
		if not lamp.fed or lamp.kind=="alarm" or cell not in lamp.room.occupied_cells:
			continue
		var distance := listener.distance_to(lamp.global_position)
		target = maxf(target,lamp.glow*(1.0-smoothstep(7.0,17.0,distance)))
	var next := move_toward(_strength,target,0.22)
	if not is_equal_approx(next,_strength):
		_strength = next
		_apply_greenhouse_fill()

func _process(delta: float) -> void:
	clock += delta
	timer -= delta
	refresh_left -= delta
	if timer>0: return
	timer = 0.075
	var actor := get_tree().get_first_node_in_group("player") as Node3D
	if not actor: return
	listener = actor.global_position
	surge = GameManager.is_samosbor_active()
	if refresh_left<=0 or listener.distance_squared_to(last_focus)>9:
		refresh_left = 0.3
		last_focus = listener
		var fresh := lamps_near(listener,28)
		nearby = fresh
		nearby.sort_custom(func(a,b): return a.global_position.distance_squared_to(listener)<b.global_position.distance_squared_to(listener))
	_refresh_fixtures()
	var active: Array[LAMP] = []
	var buzzing := false
	for lamp in nearby:
		var offset := lamp.global_position-listener
		if lamp.glow<=0.0 or active.size()>=LIMIT: continue
		active.append(lamp)
		if not buzzing and lamp.kind=="tube" and offset.length_squared()<81:
			buzzing = true
			hum.global_position = lamp.global_position
			if not hum.playing: hum.play()
	if _greenhouse and ExpeditionManager.active_sector==_greenhouse:
		_update_fill(active)
	# Retain a light's shadow atlas entry when the order of nearby lamps changes.
	for lamp in assigned.keys():
		if not active.has(lamp):
			assigned[lamp].hide()
			assigned.erase(lamp)
	for lamp in active:
		var light := assigned.get(lamp) as OmniLight3D
		if light == null:
			for slot in pool:
				if not slot.visible:
					light = slot
					break
			assigned[lamp] = light
			light.light_color = lamp.tint
			light.omni_range = lamp.reach
			light.show()
		var at: Vector3 = lamp.global_position-Vector3.UP*0.12
		if light.global_position != at: light.global_position = at
		var energy: float = lamp.glow*(3.25 if _greenhouse and lamp.kind!="alarm" else 1.85)
		if not is_equal_approx(light.light_energy,energy): light.light_energy = energy
	if not buzzing and hum.playing: hum.stop()

func click(at: Vector3) -> void:
	if clock<click_after or at.distance_squared_to(listener)>100: return
	click_after = clock+0.24
	starter.global_position = at
	starter.play()

func _sound(player: AudioStreamPlayer3D, looped: bool) -> void:
	var wave := AudioStreamWAV.new()
	wave.format = AudioStreamWAV.FORMAT_16_BITS
	wave.mix_rate = 16000
	var n := 8000 if looped else 1600
	var data := PackedByteArray()
	data.resize(n*2)
	for i in n:
		var t := i/16000.0
		var v := sin(TAU*100*t)*0.45+sin(TAU*200*t)*0.12+sin(TAU*300*t)*0.055
		if not looped: v = rng.randf_range(-1,1)*(exp(-160*t)+0.55*exp(-240*absf(t-0.054)))
		data.encode_s16(i*2,int(26000*v))
	wave.data = data
	if looped:
		wave.loop_end = n
		wave.loop_mode = AudioStreamWAV.LOOP_FORWARD
	player.stream = wave
	player.volume_db = -28 if looped else -14
	player.bus = "World"
	player.max_distance = 10
	add_child(player)

