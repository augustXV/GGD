extends Node

var _failures: int = 0

func _ready() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	print("PASS: " if condition else "FAIL: ", label)
	if not condition:
		_failures += 1

func _run() -> void:
	if "--greenhouse-default-probe" in OS.get_cmdline_user_args():
		await _greenhouse_default_probe()
		return
	GameManager.current_floor_id = "54321"
	await _check_menu_layouts()
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in range(20):
		await get_tree().physics_frame
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var elevator := main.find_child("ElevatorEntry", true, false) as ElevatorEntry
	var overlay := get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	var destinations: Array[Dictionary] = ExpeditionManager.get_floor_destinations()
	_check(destinations.size() == 4 and destinations == ExpeditionManager.get_floor_destinations(), "Four stable numbered floors")
	var seen: Dictionary = {}
	var marked: int = 0
	var ordinary_index: int = -1
	var special_index: int = -1
	for i in range(destinations.size()):
		var d: Dictionary = destinations[i]
		_check(str(d.floor_number).is_valid_int() and d.floor_number != GameManager.current_floor_id and not seen.has(d.floor_number), "Distinct destination, never the base")
		seen[d.floor_number] = true
		if d.marked:
			marked += 1
			special_index = i
		else:
			ordinary_index = i
	_check(marked == 1 and normal_indices_ok(ordinary_index, special_index), "One specially marked floor")
	if elevator == null or overlay == null or not normal_indices_ok(ordinary_index, special_index):
		get_tree().quit(1)
		return
	var before: int = EconomyManager.get_amount("fuel")
	_check(not ExpeditionManager.start_destination(GameManager.current_floor_id) and EconomyManager.get_amount("fuel") == before, "Invalid floor cannot spend fuel")
	_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, [], false, false) and EconomyManager.get_amount("fuel") == before, "Empty explicit squad cannot spend fuel")
	var absent: Array[ResidentData] = [ResidentData.new()]
	_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, absent, true, false) and EconomyManager.get_amount("fuel") == before, "Missing squad member cannot spend fuel")
	var resident := get_tree().get_first_node_in_group("residents") as ResidentController
	if resident != null:
		var busy: Array[ResidentData] = [resident.data]
		resident.set_on_expedition(true)
		_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, busy, true, false) and EconomyManager.get_amount("fuel") == before, "Busy squad member cannot spend fuel")
		resident.set_on_expedition(false)
		resident.set_rest_requested(true)
		_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, busy, true, false) and EconomyManager.get_amount("fuel") == before, "Resting resident cannot be dispatched")
		resident.set_rest_requested(false)
		var saved_fatigue: int = resident.fatigue
		resident.fatigue = 100
		_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, busy, true, false) and EconomyManager.get_amount("fuel") == before, "Exhausted resident cannot be dispatched")
		resident.fatigue = saved_fatigue
	EconomyManager.try_spend({"fuel": before})
	elevator.interact(player)
	await get_tree().process_frame
	_check(overlay.panel.visible and overlay.profiles_box.get_child_count() == 4, "Actual elevator opens numbered choices")
	for node in overlay.profiles_box.get_children():
		_check((node as Button).disabled, "Cannot leave without fuel")
	overlay.close()
	EconomyManager.add_resource("fuel", before)
	elevator.interact(player)
	await get_tree().process_frame
	await get_tree().process_frame
	var viewport_rect: Rect2 = get_viewport().get_visible_rect()
	_check(viewport_rect.encloses(overlay.panel.get_global_rect()), "Elevator panel fits viewport")
	_check(get_viewport().gui_get_focus_owner() is Button, "Elevator gives button keyboard focus")
	if OS.get_cmdline_user_args().has("visual"):
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/expedition_floor_menu.png"))
		get_tree().quit(0 if _failures == 0 else 1)
		return
	for i in range(destinations.size()):
		var btn := overlay.profiles_box.get_child(i) as Button
		_check(btn.text.contains(destinations[i].floor_number) and not btn.text.contains("shallow") and not btn.text.contains("deep") and not btn.text.contains("Мелкий") and not btn.text.contains("Глубокий"), "Button contains concrete floor number")
	var chosen: Dictionary = destinations[ordinary_index]
	var button := overlay.profiles_box.get_child(ordinary_index) as Button
	button.pressed.emit()
	_check(ExpeditionManager.is_expedition_active and not overlay.panel.visible, "Pressing floor button launches selected expedition")
	_check(ExpeditionManager.current_destination == chosen.floor_number and ExpeditionManager.active_sector.floor_display_name == chosen.title, "Selected floor number propagated into raid")
	_check(EconomyManager.get_amount("fuel") == before - int(chosen.cost.fuel), "Shown cost equals charged cost")
	_check(GameManager.current_floor_id == "54321", "Base ID retained during raid")
	var signature: Array[String] = _layout_signature()
	ExpeditionManager.collect_supplies({"food": 1})
	var food: int = EconomyManager.get_amount("food")
	await _finish_raid()
	_check(ExpeditionManager.last_destination == chosen.floor_number and ExpeditionManager.current_destination.is_empty(), "Returned destination recorded, active destination cleared")
	_check(EconomyManager.get_amount("food") >= food, "Cargo deposited after return")
	_check(player.get_floor_index() == 0, "Player back in base")

	_check(ExpeditionManager.start_destination(chosen.floor_number, [], true, false), "Revisit same numbered floor")
	_check(_layout_signature() == signature, "Same floor and cycle preserve procedural layout")
	await _finish_raid()

	# Actual WardenBoard launch chooses a floor instead of bypassing the elevator menu.
	var warden := get_tree().get_first_node_in_group("warden_overlay") as WardenOverlay
	warden.open()
	warden.squad_roster.clear()
	warden.warden_check.button_pressed = true
	warden.launch_btn.pressed.emit()
	_check(overlay.panel.visible and not ExpeditionManager.is_expedition_active and not overlay._auto_fill_roster, "WardenBoard launches floor selector with explicit squad")
	var special: Dictionary = destinations[special_index]
	(overlay.profiles_box.get_child(special_index) as Button).pressed.emit()
	_check(ExpeditionManager.is_expedition_active and ExpeditionManager.current_destination == special.floor_number, "Marked numbered floor launches")
	_check(ExpeditionManager.squad_manager.members.size() == 1, "Explicit solo squad preserved")
	_check(int(ExpeditionManager.active_sector.generation_stats.get("marked_extra_enemies", 0)) > 0, "Marked floor has additional danger")
	var rich_loot: bool = false
	for node: Node in ExpeditionManager.active_sector.find_children("*", "LootContainer", true, false):
		var loot := node as LootContainer
		if int(loot.loot_items.get("fuel", 0)) >= 2 and int(loot.loot_items.get("meds", 0)) > 0:
			rich_loot = true
	_check(rich_loot, "Marked floor contains higher-value loot")
	await _finish_raid()
	overlay.open_secret()
	_check(overlay.profiles_box.get_child_count() == 1 and overlay.panel.visible, "Secret service vent remains a separate option")
	var fuel: int = EconomyManager.get_amount("fuel")
	(overlay.profiles_box.get_child(0) as Button).pressed.emit()
	_check(ExpeditionManager.is_expedition_active and ExpeditionManager.current_profile == "secret" and EconomyManager.get_amount("fuel") == fuel, "Secret trip still free and launches")
	if ExpeditionManager.is_expedition_active:
		var item: String = str(BaseEventManager.CATALOG.ITEMS.keys()[0])
		var stock_before: int = int(BaseEventManager.request_stock.get(item, 0))
		_check(BaseEventManager.collect_item(item) and BaseEventManager.carried_items.has(item), "Specific loot can be collected during secret raid")
		for i in range(8):
			await get_tree().physics_frame
		while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
			await get_tree().process_frame
		ExpeditionManager.abort_expedition()
		_check(BaseEventManager.carried_items.is_empty() and int(BaseEventManager.request_stock.get(item, 0)) == stock_before, "Abort loses undelivered request items immediately")
	var original_number := GameManager.current_floor_id
	var marked_bath := false
	for base in range(51000,51064):
		GameManager.current_floor_id = str(base)
		var archives := 0
		var baths := 0
		for dest in ExpeditionManager.get_floor_destinations().slice(0,4):
			var bath: bool = dest.biome_id=="BETONVOROT_BIOME"
			archives += int(dest.has_archive)
			baths += int(bath)
			if bath and dest.has_archive:
				_failures += 1
			if bath and dest.marked:
				marked_bath = true
		if archives!=1 or baths!=1:
			_failures += 1
		if marked_bath:
			break
	GameManager.current_floor_id = original_number
	_check(marked_bath,"Marked bath keeps the archive on a different destination")
	print("FLOOR SELECTION RESULT: ", _failures, " failures")
	get_tree().quit(0 if _failures == 0 else 1)

func _check_menu_layouts() -> void:
	for size: Vector2i in [Vector2i(1152, 648), Vector2i(1536, 864)]:
		var viewport := SubViewport.new()
		viewport.size = size
		get_tree().root.add_child(viewport)
		var sample := load("res://scenes/ui/expedition_overlay.tscn").instantiate() as ExpeditionOverlay
		viewport.add_child(sample)
		sample.open_elevator()
		await get_tree().process_frame
		await get_tree().process_frame
		var fits: bool = true
		var bounds := Rect2(Vector2.ZERO, Vector2(size))
		for node: Node in sample.find_children("*", "Control", true, false):
			var control := node as Control
			if control.is_visible_in_tree() and not bounds.encloses(control.get_global_rect()):
				fits = false
		_check(fits, "All visible elevator controls fit %s" % str(size))
		_check(viewport.gui_get_focus_owner() is Button, "Keyboard focus at %s" % str(size))
		viewport.free()

func _layout_signature() -> Array[String]:
	var layout: Array[String] = []
	for room: ModularRoom in ExpeditionManager.active_sector._get_all_modular_rooms():
		layout.append("%s:%s:%d" % [room.room_id, room.position, room.rotation_steps])
	layout.sort()
	return layout

func normal_indices_ok(ordinary_index: int, special_index: int) -> bool:
	return ordinary_index >= 0 and special_index >= 0

func _finish_raid() -> void:
	if not ExpeditionManager.is_expedition_active:
		return
	for i in range(8):
		await get_tree().physics_frame
	while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
		await get_tree().process_frame
	ExpeditionManager.evacuate()
	await get_tree().process_frame
# Actual F5 entry scene, input-triggered lift and numbered floor choice.
# Test fixture chooses a real base address with both target biomes.
func _greenhouse_default_probe() -> void:
	var default_b := preload("res://scripts/expedition/raid_lighting.gd").greenhouse_default_enabled()
	var infection := preload("res://scripts/expedition/greenhouse_infection_pilot.gd")
	var default_infection := infection.default_enabled()
	var air := preload("res://scripts/expedition/greenhouse_ambience_pilot.gd")
	var default_air := air.default_enabled()
	var world_pool := AudioManager._world_pool.duplicate()
	var good_base := ""
	for base in range(54320,54440):
		GameManager.current_floor_id = str(base)
		var biomes := ExpeditionManager.get_floor_destinations().map(func(d): return d.biome_id)
		if "GREENHOUSE" in biomes and "RESIDENTIAL" in biomes:
			good_base = str(base)
			break
	_check(not good_base.is_empty(),"F5 base has real GREENHOUSE and RESIDENTIAL destinations")
	if good_base.is_empty():
		get_tree().quit(1)
		return
	GameManager.current_floor_id = good_base
	var entry := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	_check(entry != null and entry.resource_path == "res://scenes/role_menu.tscn", "F5 opens role selection")
	if _failures:
		get_tree().quit(1)
		return
	var menu := entry.instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	await get_tree().process_frame
	var warden := menu.find_child("Warden", true, false) as Button
	_check(warden != null and warden.is_visible_in_tree() and not warden.disabled, "F5 Warden button available")
	if _failures:
		get_tree().quit(1)
		return
	warden.pressed.emit()
	await _probe_frames(25)
	var world := get_tree().current_scene
	_check(is_instance_valid(world) and world.scene_file_path == "res://scenes/main_test.tscn" and not GameManager.liquidator and world.has_node("WardenOverlay"), "F5 Warden enters residential base")
	if _failures:
		get_tree().quit(1)
		return
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var elevator := world.find_child("ElevatorEntry",true,false) as ElevatorEntry
	var overlay := get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	var camera := get_viewport().get_camera_3d()
	_check(player != null and elevator != null and overlay != null and camera != null, "F5 player, elevator, overlay and camera ready")
	if _failures:
		get_tree().quit(1)
		return
	var base_camera_env := camera.environment
	var base_env := base_camera_env if base_camera_env else camera.get_world_3d().environment
	var base_ambient := base_env.ambient_light_energy
	var base_contrast := base_env.adjustment_contrast
	EconomyManager.add_resource("fuel",50)
	for target in ["GREENHOUSE","RESIDENTIAL","GREENHOUSE"]:
		# Normal Space interaction, then the actual visible menu button.
		player.global_position = elevator.global_position+Vector3(0,0.12,0.8)
		player._set_current_interactable(elevator)
		_probe_interact(player)
		await _probe_frames(2)
		_check(overlay.panel.visible,"F5 Space opens production elevator menu")
		var index := -1
		var destinations := ExpeditionManager.get_floor_destinations()
		for i in destinations.size():
			if destinations[i].biome_id == target:
				index = i
				break
		if index<0 or not overlay.panel.visible:
			_check(false,"F5 destination present: "+target)
			get_tree().quit(1)
			return
		var fuel := EconomyManager.get_amount("fuel")
		(overlay.profiles_box.get_child(index) as Button).pressed.emit()
		_check(ExpeditionManager.is_expedition_active and ExpeditionManager.current_biome == target and not overlay.panel.visible,"F5 floor button enters "+target)
		_check(fuel-EconomyManager.get_amount("fuel") == int(destinations[index].cost.fuel),"F5 actual fuel cost charged once")
		if not ExpeditionManager.is_expedition_active:
			get_tree().quit(1)
			return
		var sector := ExpeditionManager.active_sector
		var deadline := Time.get_ticks_msec()+25000
		while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count()==0:
			if Time.get_ticks_msec()>deadline:
				_check(false,"F5 nav ready")
				get_tree().quit(1)
				return
			await get_tree().process_frame
		await _probe_frames(10)
		var grid = sector.lighting
		if target == "GREENHOUSE":
			var pilot = sector.get_node_or_null(air.NODE_NAME)
			_check(is_instance_valid(pilot)==default_air and sector.get_meta("greenhouse_ambience_pilot_enabled",false)==default_air,"F5 approved air B or original fallback")
			_check(get_tree().get_nodes_in_group("greenhouse_ambience_pilot").size()==int(default_air),"F5 one local pool or none")
			if default_air and is_instance_valid(pilot):
				await _probe_air(sector,player,pilot)
			var art := sector.find_children("InfectionPilot*","MeshInstance3D",true,false)
			_check(sector.get_meta("infection_art_enabled",false)==default_infection and (art.size()>0)==default_infection,"F5 approved infection B or original fallback")
			for room: ModularRoom in sector._get_all_modular_rooms():
				if infection.stage(room)==0:
					_check(room.find_children("InfectionPilot*","MeshInstance3D",true,false).is_empty(),"F5 stage zero unchanged")
			for visual: MeshInstance3D in art:
				_check(visual.is_in_group(infection.GROUP) and visual.visible and visual.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"F5 visual-only infection instance")
			var mesh := sector.nav_region.navigation_mesh
			var polygons := []
			for i in mesh.get_polygon_count():
				polygons.append(mesh.get_polygon(i))
			print("INFECTION_DEFAULT_METRICS ",JSON.stringify({"mode":"B" if default_infection else "A","art":art.size(),"art_usec":sector.fill_stage_usec.get("infection_art",0),"fill_usec":sector.fill_usec,"layout_hash":hash(_layout_signature()),"nav_hash":hash([mesh.get_vertices(),polygons]),"nav_count":mesh.get_polygon_count(),"slots":grid.pool.size()}))
			_check(grid.greenhouse_atmosphere_pilot == default_b and grid.greenhouse_wet_version==2,"F5 default approved V2 or original fallback")
			var floor_count := 0
			for room: ModularRoom in sector._get_all_modular_rooms():
				var floor := room.get_node_or_null("Floor") as CSGBox3D
				if floor and floor.material is ShaderMaterial and floor.material.shader.resource_path in ["res://scripts/expedition/greenhouse_floor.gdshader","res://scripts/expedition/greenhouse_wing.gdshader"]:
					_check(bool(floor.material.get_shader_parameter("atmosphere_pilot")) == default_b and int(floor.material.get_shader_parameter("atmosphere_wet_version"))==2,"F5 floor uniform "+str(room.get_center_cell()))
					floor_count+=1
			_check(floor_count>0,"F5 real greenhouse floor materials checked")
			var panel: TechPanel = grid.sectors[sector._landmark]
			player.global_position = sector._landmark.to_global(Vector3(21,0.12,19))
			player.velocity = Vector3.ZERO
			grid.switch(panel,true,false)
			await get_tree().create_timer(0.75).timeout
			var env := get_viewport().get_camera_3d().environment
			var gain := 0.62 if default_b else 1.55
			var flatten := 0.30 if default_b else 1.0
			_check(env!=null and env!=base_env and grid._strength>0 and is_equal_approx(env.ambient_light_energy,base_ambient+gain*grid._strength) and is_equal_approx(env.adjustment_contrast,lerpf(base_contrast,1.0,grid._strength*flatten)),"F5 correct live local camera fill")
			_check(is_equal_approx(base_env.ambient_light_energy,base_ambient) and is_equal_approx(base_env.adjustment_contrast,base_contrast),"F5 original environment untouched")
		else:
			_check(get_tree().get_nodes_in_group("greenhouse_ambience_pilot").is_empty() and not sector.has_meta("greenhouse_ambience_pilot_enabled"),"RESIDENTIAL has no air pool")
			_check(not grid.greenhouse_atmosphere_pilot and get_viewport().get_camera_3d().environment==base_camera_env,"Non-GREENHOUSE raid retains original environment")
			_check(not sector.has_meta("infection_art_built") and sector.find_children("InfectionPilot*","MeshInstance3D",true,false).is_empty() and not sector.fill_stage_usec.has("infection_art"),"Non-GREENHOUSE has no infection art or build cost")
		var lift := sector._entry_room.get_node_or_null("ElevatorExit") as ExpeditionExit
		_check(lift != null,"F5 real raid elevator exit")
		if not lift:
			get_tree().quit(1)
			return
		var remaining := 1200-(Time.get_ticks_msec()-lift._spawn_time_msec)
		if remaining>0:
			await get_tree().create_timer(float(remaining)/1000.0+0.07).timeout
		player.global_position = sector.get_exit_position()
		player.velocity = Vector3.ZERO
		player._set_current_interactable(lift)
		_probe_interact(player)
		if ExpeditionManager.is_expedition_active:
			_probe_interact(player)
		await _probe_frames(10)
		_check(not ExpeditionManager.is_expedition_active and not is_instance_valid(sector),"F5 real Space return from "+target)
		_check(get_viewport().get_camera_3d().environment==base_camera_env and is_equal_approx(base_env.ambient_light_energy,base_ambient) and is_equal_approx(base_env.adjustment_contrast,base_contrast),"F5 base ambient/contrast restored after "+target)
		_check(get_tree().get_nodes_in_group(infection.GROUP).is_empty(),"F5 base has no remaining infection batches after "+target)
		_check(get_tree().get_nodes_in_group("greenhouse_ambience_pilot").is_empty() and AudioManager._world_pool==world_pool and AudioManager._ambient_key=="ambient","F5 base restores original ambience; no local pool or changed world voices")
		if ExpeditionManager.is_expedition_active:
			get_tree().quit(1)
			return
	print("GREENHOUSE_DEFAULT_RESULT failures=",_failures)
	get_tree().quit(1 if _failures else 0)

func _probe_frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	await get_tree().process_frame

func _probe_interact(actor: PlayerController) -> void:
	var event := InputEventAction.new()
	event.action = "interact"
	event.pressed = true
	actor._unhandled_input(event)

func _probe_air(sector: ExpeditionSector, player: PlayerController, pilot) -> void:
	var room: ModularRoom
	var point := Vector3.ZERO
	for candidate: ModularRoom in sector._get_all_modular_rooms():
		if candidate.get_meta("floor_biome","")!="GREENHOUSE" or preload("res://scripts/expedition/greenhouse_infection_pilot.gd").stage(candidate)<1:
			continue
		var data: Dictionary = pilot._room_sources(candidate)
		for source: Vector3 in data.equipment:
			var stand := source+Vector3(1.0,0,1.0)
			stand.y=candidate.global_position.y+0.12
			if pilot._room_at(stand)==candidate:
				room=candidate
				point=stand
				break
		if room:
			break
	_check(is_instance_valid(room),"F5 real local water device")
	if not room:
		return
	player.global_position=point
	player.velocity=Vector3.ZERO
	sector.lighting.switch(sector.lighting.sectors[room],true,false)
	await _probe_frames(10)
	pilot._refresh(player)
	var noise := [0]
	var count_noise := func(_at: Vector3,_radius: float): noise[0]+=1
	GameManager.noise_made.connect(count_noise)
	var rng := AudioManager._rng.state
	_check(pilot._play_detail("drip") and pilot.stats().voices==1,"F5 local detail actually plays")
	_check(noise[0]==0 and AudioManager._rng.state==rng and pilot.stats().pool_emitters==3 and AudioManager._world_pool.size()==22,"F5 local cue leaves gameplay noise, RNG and world pool untouched")
	GameManager.noise_made.disconnect(count_noise)
	var timer := AudioManager._detail_timer
	AudioManager._process(0.1)
	_check(AudioManager._detail_timer==timer,"F5 original generic detail suspended only during B")
	get_tree().paused=true
	_check(pilot.stats().voices==0 and pilot.stats().emitters==0,"F5 pause suspends local pool")
	get_tree().paused=false
	pilot._refresh(player)
	var phase := GameManager.current_phase
	GameManager.current_phase=GameManager.Phase.SIREN
	pilot._phase_changed(GameManager.Phase.SIREN,GameManager.current_day)
	_check(pilot.stats().voices==0 and pilot.stats().emitters==0 and not pilot._play_detail("drip"),"F5 SIREN suppresses local pool")
	GameManager.current_phase=phase
	pilot._phase_changed(phase,GameManager.current_day)
	player.global_position=sector.get_exit_position()
	player.velocity=Vector3.ZERO
	pilot._refresh(player)
	_check(pilot.stats().voices==0 and pilot.stats().emitters==0,"F5 return to clean entry releases local effects")
