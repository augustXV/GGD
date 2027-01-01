extends "res://scripts/dev_greenhouse.gd"
var failures := 0
const SURFACE := preload("res://scripts/building/base_surface.gd")

func _ready() -> void:
	super._ready()
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame

func wait_sector() -> bool:
	var sector := ExpeditionManager.active_sector
	if not is_instance_valid(sector):
		return false
	var deadline := Time.get_ticks_msec() + 25000
	while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count() == 0:
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	await frames(10)
	return true

func signature(sector: ExpeditionSector) -> String:
	var data := sector.generator._placed_rooms.map(func(r): return [r.room_id, r.position, r.rotation_steps, r.get_meta("room_style", "")])
	return str(data)

func move_player(player: PlayerController) -> bool:
	var start := player.global_position
	for action in ["move_forward","move_right","move_left","move_backward"]:
		Input.action_press(action)
		await frames(24)
		Input.action_release(action)
		if Vector2(player.global_position.x-start.x,player.global_position.z-start.z).length() > .2:
			return true
	return false

func exit_raid() -> void:
	var sector := ExpeditionManager.active_sector
	var actor := ExpeditionManager.squad_manager.members[0]
	var parent := ExpeditionManager._return_parent
	var point := ExpeditionManager._return_position
	var interactor := sector._entry_room.get_node_or_null("ElevatorExit")
	check(interactor is ExpeditionExit, "real lift interaction")
	if not interactor is ExpeditionExit:
		return
	var lift := interactor as ExpeditionExit
	actor.global_position = sector.get_exit_position()
	actor.velocity = Vector3.ZERO
	await frames(5)
	var remaining := 1200 - (Time.get_ticks_msec()-lift._spawn_time_msec)
	if remaining > 0:
		await get_tree().create_timer(float(remaining)/1000.0+.05).timeout
	lift.interact(actor)
	if ExpeditionManager.is_expedition_active:
		lift.interact(actor)
	await frames(8)
	check(not ExpeditionManager.is_expedition_active and not is_instance_valid(ExpeditionManager.active_sector), "lift returns to base")
	check(is_instance_valid(actor) and actor.get_parent() == parent and actor.global_position.distance_to(point) < 1.5, "warden restored")
	check(get_tree().get_nodes_in_group("iso_camera").size() == 1, "one camera after evacuation")

func _test() -> void:
	while roster == null or roster.item_count == 0 or status.text.is_empty():
		await get_tree().process_frame
	check(get_tree().paused and biome.get_item_text(biome.selected) == "GREENHOUSE" and profile.get_item_text(profile.selected) == "deep" and int(seed_number.value) == 78533, "F6 Greenhouse preset")
	if "--greenhouse-ambience-probe" in OS.get_cmdline_user_args():
		await _ambience_probe()
		return
	if "--greenhouse-infection-probe" in OS.get_cmdline_user_args():
		await _infection_probe()
		return
	if "--greenhouse-atmosphere-probe" in OS.get_cmdline_user_args() or "--greenhouse-moisture-probe" in OS.get_cmdline_user_args():
		await _atmosphere_probe()
		return
	var default_b := RAID_LIGHTING.greenhouse_default_enabled()
	check(atmosphere_pilot == default_b and atmosphere.selected == int(default_b), "F6 starts approved V2 (or explicit A fallback)")
	var default_infection := INFECTION_ART.default_enabled()
	check(infection_pilot==default_infection and infection_art.selected==int(default_infection),"F6 starts approved infection B or explicit A fallback")
	check(ambience_pilot==AMBIENCE_ART.default_enabled() and ambience_art.selected==int(ambience_pilot),"F6 starts approved air B or explicit A fallback")
	var snapshot := ""
	var original_env := get_viewport().get_camera_3d().environment
	var gpu := DisplayServer.get_name() != "headless"
	for lap in 3:
		if lap == 2:
			seed_number.value = 54001
		check(await rebuild(), "create #%d" % lap)
		if not await wait_sector():
			check(false, "navigation readiness")
			get_tree().quit(1)
			return
		var sector := ExpeditionManager.active_sector
		var metrics := sector.generator.build_metrics
		check(ExpeditionManager.current_biome == "GREENHOUSE", "real GREENHOUSE")
		var native_expected := FileAccess.file_exists("res://native/bin/greenhouse.gdextension") and OS.has_feature("windows")
		var expected_backend := "rust" if native_expected else "gdscript"
		check(metrics.planner == expected_backend, "available greenhouse planner")
		check(status.text.to_lower().contains(expected_backend), "backend shown in DEV")
		check(sector.lighting.greenhouse_atmosphere_pilot == default_b and _pilot_materials(sector,default_b,2)>0,"F6 default floor shader mode")
		check(sector.get_meta("infection_art_enabled",false)==default_infection and (_infection_visuals(sector)>0)==default_infection and _clean_stage_zero(sector),"F6 reset keeps infection selection and stage 0")
		check(get_tree().get_nodes_in_group("greenhouse_ambience_pilot").size()==int(ambience_pilot),"F6 reset has bounded single ambience controller or none")
		var current := signature(sector)
		if lap == 0:
			snapshot = current
		check(current == snapshot if lap < 2 else current != snapshot, "seed layout #%d" % lap)
		var actor := ExpeditionManager.squad_manager.members[0]
		check(sector.is_ancestor_of(actor) and not actor.is_input_locked, "warden in generated world")
		check(await move_player(actor), "actual WASD input moves warden")
		if lap == 0:
			var grid = sector.lighting
			var panel: TechPanel = grid.sectors[sector._landmark]
			var powered: bool = sector._landmark.is_lit
			actor.global_position = sector._landmark.to_global(Vector3(21,0.12,19))
			actor.velocity = Vector3.ZERO
			grid.switch(panel,true,false)
			await get_tree().create_timer(0.75).timeout
			var camera := get_viewport().get_camera_3d()
			var base := original_env if original_env else camera.get_world_3d().environment
			var env := camera.environment
			check(env != null and env != base and env.ambient_light_energy > base.ambient_light_energy, "powered greenhouse has local camera fill")
			if default_b:
				await _press_key()
				check(atmosphere.selected == 0 and not grid.greenhouse_atmosphere_pilot,"F7 from default V2 to original A")
			var a_energy: float = env.ambient_light_energy
			var pool_count: int = grid.pool.size()
			var layout_before := signature(sector)
			var nav_before := sector.nav_region.navigation_mesh.get_polygon_count()
			var physics_before := _physics_signature(sector)
			var nav_hash := _nav_signature(sector)
			if default_infection:
				await _press_key(KEY_F8)
				check(infection_art.selected==0 and _infection_visuals(sector)==0,"F6 F8 switches default B to A")
			var runner_state := _decorative_runner_signature(sector)
			await _press_key()
			check(atmosphere.selected == 1, "F7 changes selector to B")
			check(grid.greenhouse_atmosphere_pilot and env.ambient_light_energy < a_energy and env.ambient_light_energy > base.ambient_light_energy, "B reduces only camera fill")
			check(_pilot_materials(sector, true, 2) > 0, "B v2 hall/wing floor material uniforms")
			await _press_key(KEY_F8)
			check(infection_art.selected==1 and infection_pilot,"F8 enables staged infection pilot")
			check(_infection_visuals(sector)>0 and _clean_stage_zero(sector),"B creates visual-only growth, never stage-zero art")
			check(_physics_signature(sector)==physics_before and _nav_signature(sector)==nav_hash and grid.pool.size()==pool_count,"infection art preserves collision geometry, nav, lamp slots")
			check(_pilot_materials(sector,true,2)>0 and is_equal_approx(env.ambient_light_energy,base.ambient_light_energy+0.62*grid._strength) and is_equal_approx(env.adjustment_contrast,lerpf(base.adjustment_contrast,1.0,grid._strength*0.30)),"infection art does not alter approved atmosphere")
			await _press_key(KEY_F8)
			check(infection_art.selected==0 and _infection_visuals(sector)==0 and _decorative_runner_signature(sector)==runner_state,"F8 restores original art including early decorative runners without regenerating")
			await _press_key(KEY_F8)
			check(_infection_visuals(sector)>0 and _physics_signature(sector)==physics_before,"B restores cached visual meshes")
			await _press_key(KEY_F8)
			set_infection_pilot(default_infection)
			await _test_ambience(sector,actor)
			var b_energy: float = env.ambient_light_energy
			var b_contrast: float = env.adjustment_contrast
			set_atmosphere_variant(2)
			check(_pilot_materials(sector,true,1)>0 and is_equal_approx(env.ambient_light_energy,b_energy) and is_equal_approx(env.adjustment_contrast,b_contrast),"B v1 preserves same camera light")
			set_atmosphere_variant(3)
			check(_pilot_materials(sector,true,0)>0 and is_equal_approx(env.ambient_light_energy,b_energy) and is_equal_approx(env.adjustment_contrast,b_contrast),"B dry preserves same camera light")
			set_atmosphere_variant(1)
			check(_pilot_materials(sector,true,2)>0,"B v2 restored")
			check(signature(sector) == layout_before and sector.nav_region.navigation_mesh.get_polygon_count() == nav_before and grid.pool.size() == pool_count, "A/B geometry/nav/lighting pool unchanged")
			await _press_key()
			check(atmosphere.selected == 0, "F7 changes selector back to A")
			check(not grid.greenhouse_atmosphere_pilot and is_equal_approx(env.ambient_light_energy,base.ambient_light_energy+1.55*grid._strength) and _pilot_materials(sector,false) > 0, "A restored live")
			if gpu:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/greenhouse-user-probe/greenhouse_playable.png"))
			grid.switch(panel,false,false)
			await get_tree().create_timer(0.75).timeout
			check(env != null and is_equal_approx(env.ambient_light_energy,base.ambient_light_energy) and is_equal_approx(env.adjustment_contrast,base.adjustment_contrast), "no greenhouse fill without power")
			set_atmosphere(true)
			check(is_equal_approx(env.ambient_light_energy,base.ambient_light_energy), "B also restores dark fill when unpowered")
			set_atmosphere(default_b)
			grid.switch(panel,powered,false)
		if lap == 2:
			await exit_raid()
			check(get_tree().get_nodes_in_group("greenhouse_ambience_pilot").is_empty(),"raid exit removes ambience controller and pools")
			check(get_viewport().get_camera_3d().environment == original_env,"GREENHOUSE exit restores base camera environment")
		_set_open(true)
	for i in biome.item_count:
		if biome.get_item_text(i) == "RESIDENTIAL":
			biome.select(i)
			break
	check(await rebuild(), "reset into ordinary biome")
	if await wait_sector():
		check(ExpeditionManager.current_biome == "RESIDENTIAL" and ExpeditionManager.active_sector.generator.build_metrics.planner == "gdscript", "ordinary planner unchanged")
		check(await move_player(ExpeditionManager.squad_manager.members[0]), "ordinary controls")
		check(get_viewport().get_camera_3d().environment == original_env, "ordinary camera environment restored")
		var ordinary := ExpeditionManager.active_sector
		check(not ordinary.has_meta("infection_art_built") and ordinary.find_children("InfectionPilot*","MeshInstance3D",true,false).is_empty() and not ordinary.fill_stage_usec.has("infection_art"),"RESIDENTIAL has no infection art or build cost")
		check(get_tree().get_nodes_in_group("greenhouse_ambience_pilot").is_empty() and not ordinary.has_meta("greenhouse_ambience_pilot_enabled"),"RESIDENTIAL never creates or inherits ambience")
		await exit_raid()
	else:
		check(false, "ordinary navigation")
	get_tree().quit(1 if failures else 0)

func _press_key(code: Key = KEY_F7) -> void:
	for pressed in [true,false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = pressed
		Input.parse_input_event(key)
		Input.flush_buffered_events()
		await get_tree().process_frame

func _pilot_materials(sector: ExpeditionSector, enabled: bool, wet_version := -1) -> int:
	var count := 0
	for room: ModularRoom in sector._get_all_modular_rooms():
		var floor := room.get_node_or_null("Floor") as CSGBox3D
		if floor and floor.material is ShaderMaterial and floor.material.shader.resource_path in ["res://scripts/expedition/greenhouse_floor.gdshader", "res://scripts/expedition/greenhouse_wing.gdshader"]:
			if bool(floor.material.get_shader_parameter("atmosphere_pilot")) != enabled:
				return -1
			if enabled and wet_version >= 0 and int(floor.material.get_shader_parameter("atmosphere_wet_version")) != wet_version:
				return -1
			if floor.material.shader.resource_path.ends_with("greenhouse_wing.gdshader"):
				var mask: Texture2D = floor.material.get_shader_parameter("water_footprint")
				if not mask or mask.get_width() != 252:
					return -1
			count += 1
	return count

func _percentile(samples: Array[float], q: float) -> float:
	samples.sort()
	return samples[mini(samples.size()-1,int(samples.size()*q))]

# Opt-in GPU diagnostics in the actual F6 sandbox, same generated layout and
# camera for both variants. No production state or persistent save is used.
func _atmosphere_probe() -> void:
	if DisplayServer.get_name() == "headless":
		check(false, "GPU required")
		get_tree().quit(1)
		return
	if not await rebuild() or not await wait_sector():
		check(false,"probe expedition/nav ready")
		get_tree().quit(1)
		return
	var sector := ExpeditionManager.active_sector
	var actor := ExpeditionManager.squad_manager.members[0]
	var camera := get_viewport().get_camera_3d()
	var grid = sector.lighting
	var landmark: ModularRoom = sector._landmark
	var filter: ModularRoom
	var filter_point := Vector3.ZERO
	for room: ModularRoom in sector._get_all_modular_rooms():
		for zone in room.get_meta("inner_zones",[]):
			if zone.activity == "filter":
				filter = room
				var point: Vector2 = (zone.start+Vector2(zone.side_cut,zone.cut))*0.5*zone.side
				filter_point = Vector3(point.x,0.12,point.y)
				break
		if filter:
			break
	check(is_instance_valid(landmark) and is_instance_valid(filter), "hall and filter available")
	if failures:
		get_tree().quit(1)
		return
	get_tree().paused = true
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var before := signature(sector)
	var nav := sector.nav_region.navigation_mesh.get_polygon_count()
	var fixture_count: int = grid.pool.size()
	var moisture_only := "--greenhouse-moisture-probe" in OS.get_cmdline_user_args()
	var targets := [{"name":"hall","room":landmark,"at":landmark.to_global(Vector3(21,0.12,19)),"size":30.0},{"name":"filter","room":filter,"at":filter.to_global(filter_point),"size":24.0}]
	for target: Dictionary in targets:
		var at: Vector3 = target.at
		var room: ModularRoom = target.room
		var panel: TechPanel = grid.sectors[room]
		# Stand on the main aisle, never inside the filter equipment.
		actor.global_position = at if target.name == "hall" else room.to_global(Vector3(0,0.12,0))
		actor.velocity = Vector3.ZERO
		actor.visual_pivot.rotation.y = 0
		# Aim the existing light down a clear aisle for the diagnostic, without changing its settings.
		actor.flashlight.look_at(actor.global_position+Vector3(0,0.15,-8.0),Vector3.UP)
		camera.global_position = at+Vector3(10,12,10)
		camera.look_at(at)
		camera.size = target.size * (0.78 if moisture_only else 1.0)
		SURFACE.update_wall_fade(at,camera.global_basis.z)
		var states: Array = ["on","siren"] if moisture_only and target.name == "hall" else (["on"] if moisture_only else (["flashlight"] if "--greenhouse-flashlight-only" in OS.get_cmdline_user_args() else ["on","off","siren","flashlight"]))
		for state in states:
			GameManager.current_phase = GameManager.Phase.SIREN if state == "siren" else GameManager.Phase.DAY
			GameManager.phase_changed.emit(GameManager.current_phase,GameManager.current_day)
			grid.switch(panel,state in ["on","siren"],false)
			actor.set_flashlight_enabled(state == "flashlight")
			check(actor.flashlight.is_visible_in_tree() == (state == "flashlight"),"actual hand light "+target.name+"/"+state)
			var variants := [2,1,3] if moisture_only else [0,1,1,0]
			for lap in variants.size():
				var variant: int = variants[lap]
				var enabled := variant != 0
				set_atmosphere_variant(variant)
				grid.clock = 10.0
				grid.timer = 0.0
				grid.last_focus = Vector3.INF
				grid.refresh_left = 0.0
				grid.invalidate_lamp_schedule()
				for i in 12:
					grid._process(0.075)
				for i in 24:
					await RenderingServer.frame_post_draw
				if moisture_only or lap < 2:
					var tag: String = ["a","v2","v1","dry"][variant] if moisture_only else ("b" if enabled else "a")
					var path := preload("res://tests/test_artifacts.gd").path("res://.godot/greenhouse-"+target.name+"-"+state+"-"+tag+".png")
					check(get_viewport().get_texture().get_image().save_png(path) == OK,"capture "+target.name+"/"+state+"/"+tag)
				var gpu: Array[float] = []
				var cpu: Array[float] = []
				for i in (60 if moisture_only else 100):
					await RenderingServer.frame_post_draw
					gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
					cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
				print("ATMOSPHERE ", JSON.stringify({"room":target.name,"state":state,"b":enabled,"variant":variant,"lap":lap,"viewport":str(get_viewport().size),"gpu_p50":_percentile(gpu,0.50),"gpu_p95":_percentile(gpu,0.95),"cpu_p50":_percentile(cpu,0.50),"cpu_p95":_percentile(cpu,0.95),"slots":grid.pool.size(),"draws":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)}))
			set_atmosphere(false)
			check(_pilot_materials(sector,false)>0 and grid.pool.size() == fixture_count and signature(sector)==before and sector.nav_region.navigation_mesh.get_polygon_count()==nav,"pair preserves layout, nav and pool")
	GameManager.current_phase = GameManager.Phase.DAY
	print("ATMOSPHERE_DONE failures=",failures)
	get_tree().quit(1 if failures else 0)

func _physics_signature(sector: ExpeditionSector) -> int:
	var shapes := []
	for room: ModularRoom in sector._get_all_modular_rooms():
		for node in room.find_children("*","CollisionShape3D",true,false):
			var shape := node as CollisionShape3D
			if shape.get_parent() is StaticBody3D:
				shapes.append([str(shape.get_path()),shape.global_transform,shape.disabled,shape.shape.get_instance_id() if shape.shape else 0])
		for box: CSGBox3D in room.find_children("*","CSGBox3D",true,false):
			if box.use_collision:
				shapes.append([str(box.get_path()),box.global_transform,box.size,box.use_collision])
	return hash(shapes)

func _nav_signature(sector: ExpeditionSector) -> int:
	var mesh := sector.nav_region.navigation_mesh
	var polygons := []
	for i in mesh.get_polygon_count():
		polygons.append(mesh.get_polygon(i))
	return hash([mesh.get_vertices(),polygons])

func _infection_visuals(sector: ExpeditionSector) -> int:
	var count := 0
	for mesh: MeshInstance3D in sector.find_children("InfectionPilot*","MeshInstance3D",true,false):
		if mesh.is_in_group(INFECTION_ART.GROUP) and mesh.visible:
			count+=1
	return count

func _clean_stage_zero(sector: ExpeditionSector) -> bool:
	for room: ModularRoom in sector._get_all_modular_rooms():
		if INFECTION_ART.stage(room)==0 and not room.find_children("InfectionPilot*","MeshInstance3D",true,false).is_empty():
			return false
	return true

func _infection_probe() -> void:
	if DisplayServer.get_name()=="headless" or not await rebuild() or not await wait_sector():
		check(false,"Real GPU GREENHOUSE required")
		get_tree().quit(1)
		return
	# Both art modes use the approved lighting/wetness V2 and the same scene.
	set_atmosphere_variant(1)
	var sector := ExpeditionManager.active_sector
	var actor := ExpeditionManager.squad_manager.members[0]
	var camera := get_viewport().get_camera_3d()
	var grid = sector.lighting
	var before := signature(sector)
	var physics := _physics_signature(sector)
	var nav := _nav_signature(sector)
	var slots: int = grid.pool.size()
	var targets := {}
	var scores := {}
	for room: ModularRoom in sector._get_all_modular_rooms():
		if room.get_meta("floor_biome","")!="GREENHOUSE":
			continue
		var stage := INFECTION_ART.stage(room)
		var score := INFECTION_ART._wet_props(room).size()+2*INFECTION_ART._pipes(room).size()
		if not targets.has(stage) or score>scores[stage]:
			targets[stage] = room
			scores[stage] = score
	targets[4] = sector._landmark
	check(targets.has(0) and targets.has(1) and targets.has(2) and targets.has(3) and is_instance_valid(targets[4]),"Real matched stages 0-4 exist")
	if failures:
		get_tree().quit(1)
		return
	get_tree().paused = true
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	for stage in ([2] if "--greenhouse-infection-stage2-only" in OS.get_cmdline_user_args() else [1,2,3,4]):
		var room: ModularRoom = targets[stage]
		var local := INFECTION_ART.preview_focus(room) if stage<4 else Vector3(21,0.12,19)
		var at := room.to_global(local)
		var center := room.to_global(local.lerp(Vector3(0,0.12,0),0.20)) if stage<4 else at
		var view_offset := Vector3(10,12,10)
		# For stage 2, frame the actual wall pipe and its near equipment from
		# the room side, instead of hiding the new shelves behind the cutaway.
		if stage==2 and not INFECTION_ART._pipes(room).is_empty():
			var mount := INFECTION_ART._pipes(room)[0].get_parent() as Node3D
			var normal := mount.global_basis.z.normalized()
			var tangent := mount.global_basis.x.normalized()
			at = mount.global_position+normal*2.0
			at.y = room.global_position.y+0.12
			center = at+normal*1.1
			view_offset = normal*10.0+tangent*7.0+Vector3.UP*12.0
		actor.global_position = center
		actor.velocity = Vector3.ZERO
		actor.set_flashlight_enabled(false)
		camera.global_position = at+view_offset
		camera.look_at(at)
		camera.size = 11.0 if stage==2 else (13.0 if stage<4 else 30.0)
		SURFACE.update_wall_fade(center,camera.global_basis.z)
		GameManager.current_phase = GameManager.Phase.SIREN if stage==4 else GameManager.Phase.DAY
		GameManager.phase_changed.emit(GameManager.current_phase,GameManager.current_day)
		grid.switch(grid.sectors[room],true,false)
		for lap in 2:
			var enabled := lap==1
			set_infection_pilot(enabled)
			grid.clock = 10.0
			grid.timer=0.0
			grid.last_focus=Vector3.INF
			grid.refresh_left=0.0
			grid.invalidate_lamp_schedule()
			for i in 12:
				grid._process(0.075)
			for i in 24:
				await RenderingServer.frame_post_draw
			var tag := "b" if enabled else "a"
			var path := preload("res://tests/test_artifacts.gd").path("res://.godot/infection-stage-"+str(stage)+"-"+tag+".png")
			check(get_viewport().get_texture().get_image().save_png(path)==OK,"capture stage "+str(stage)+"/"+tag)
			var gpu: Array[float] = []
			var cpu: Array[float] = []
			for i in 90:
				await RenderingServer.frame_post_draw
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
				cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
			var visual_count := room.find_children("InfectionPilot*","MeshInstance3D",true,false).size()
			print("INFECTION ",JSON.stringify({"stage":stage,"room":room.room_id,"style":room.get_meta("room_style",""),"b":enabled,"viewport":str(get_viewport().size),"gpu_p50":_percentile(gpu,0.50),"gpu_p95":_percentile(gpu,0.95),"cpu_p50":_percentile(cpu,0.50),"cpu_p95":_percentile(cpu,0.95),"slots":grid.pool.size(),"draws":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"visual_count":visual_count}))
			check(_physics_signature(sector)==physics and _nav_signature(sector)==nav and signature(sector)==before and grid.pool.size()==slots and _pilot_materials(sector,true,2)>0,"stage pair keeps collision/nav/layout/slots/V2")
		check(_clean_stage_zero(sector),"stage 0 receives no visual additions")
	set_infection_pilot(false)
	check(_infection_visuals(sector)==0,"A restored after comparison")
	GameManager.current_phase=GameManager.Phase.DAY
	print("INFECTION_DONE failures=",failures)
	get_tree().quit(1 if failures else 0)

func _decorative_runner_signature(sector: ExpeditionSector) -> int:
	var state := []
	for mesh: MeshInstance3D in sector.find_children("RootRunners","MeshInstance3D",true,false):
		state.append([str(mesh.get_path()),mesh.visible])
	return hash(state)

func _test_ambience(sector: ExpeditionSector, actor: PlayerController) -> void:
	var nav_before := _nav_signature(sector)
	var physics_before := _physics_signature(sector)
	var initial = sector.get_node_or_null(AMBIENCE_ART.NODE_NAME)
	check((is_instance_valid(initial) and initial.enabled)==AMBIENCE_ART.default_enabled(),"F6 initial pool matches default/fallback")
	if ambience_pilot:
		await _press_key(KEY_F9)
		check(not initial.enabled and initial.stats().voices==0 and initial.stats().emitters==0,"F9 A stops default local pool")
	await _press_key(KEY_F9)
	var pilot = sector.get_node_or_null(AMBIENCE_ART.NODE_NAME)
	check(is_instance_valid(pilot) and ambience_pilot and ambience_art.selected==1,"F9 enables local ambience B")
	if not is_instance_valid(pilot):
		return
	var room := sector._landmark
	var data: Dictionary = pilot._room_sources(room)
	check(not data.equipment.is_empty() and not data.colonies.is_empty(),"real equipment and colonies discovered")
	if data.equipment.is_empty():
		return
	var source: Vector3 = data.equipment[0]
	var pos := source+Vector3(1.0,0,1.0)
	pos.y = room.global_position.y+0.12
	actor.global_position=pos
	actor.velocity=Vector3.ZERO
	sector.lighting.switch(sector.lighting.sectors[room],true,false)
	await get_tree().create_timer(0.35).timeout
	pilot._refresh(actor)
	pilot._detail_left=999.0
	var stats: Dictionary = pilot.stats()
	check(stats.pool_emitters==3 and stats.voice_cap==1 and stats.particle_cap<=52 and AudioManager._world_pool.size()==22,"bounded ambience pool does not consume gameplay voices")
	check(_physics_signature(sector)==physics_before and _nav_signature(sector)==nav_before and sector.lighting.pool.size()==14,"ambience has no collision/nav/lamp slots")
	check(_pilot_materials(sector,true,2)>0 and sector.get_meta("infection_art_enabled",false)==infection_pilot,"V2 and infection art unchanged")
	var rng_before := AudioManager._rng.state
	var history_before := AudioManager._last_variant.duplicate()
	check(pilot._play_detail("drip"),"local drip uses actual equipment source")
	check(AudioManager._rng.state==rng_before and history_before==AudioManager._last_variant,"ambience leaves shared audio RNG/variants untouched")
	var timer_before := AudioManager._detail_timer
	AudioManager._process(0.15)
	check(AudioManager._detail_timer==timer_before,"generic random detail suppressed only while B active")
	get_tree().paused=true
	check(pilot.stats().voices==0 and pilot.stats().emitters==0,"pause stops quiet voice and emitters")
	get_tree().paused=false
	pilot._refresh(actor)
	var prev_phase := GameManager.current_phase
	GameManager.current_phase=GameManager.Phase.SIREN
	pilot._phase_changed(GameManager.Phase.SIREN,GameManager.current_day)
	check(pilot.stats().voices==0 and pilot.stats().emitters==0 and not pilot._play_detail("drip"),"SIREN suppresses new local detail")
	GameManager.current_phase=prev_phase
	pilot._phase_changed(prev_phase,GameManager.current_day)
	pilot._refresh(actor)
	var clean: ModularRoom
	for r: ModularRoom in sector._get_all_modular_rooms():
		if INFECTION_ART.stage(r)==0:
			clean=r
			break
	check(is_instance_valid(clean),"stage zero room available")
	if clean:
		actor.global_position=clean.to_global(Vector3(0,0.12,0))
		actor.velocity=Vector3.ZERO
		pilot._refresh(actor)
		check(pilot.room==clean and pilot.stats().voices==0 and pilot.stats().emitters==0,"room transition releases old source and leaves stage zero quiet")
	actor.global_position=sector._landmark.to_global(Vector3(21,0.12,19))
	actor.velocity=Vector3.ZERO
	await _press_key(KEY_F9)
	check(not ambience_pilot and not sector.get_meta("greenhouse_ambience_pilot_enabled",false) and pilot.stats().voices==0 and pilot.stats().emitters==0,"F9 restores A without live audio or particles")
	# Reset/exit with B selected; the next sectors must own their own bounded pool.
	set_ambience_pilot(true)

func _ambience_probe() -> void:
	if DisplayServer.get_name()=="headless" or not await rebuild() or not await wait_sector():
		check(false,"Real GPU GREENHOUSE required")
		get_tree().quit(1)
		return
	set_atmosphere_variant(1)
	set_infection_pilot(true)
	set_ambience_pilot(true)
	var sector := ExpeditionManager.active_sector
	var actor := ExpeditionManager.squad_manager.members[0]
	var pilot = sector.get_node(AMBIENCE_ART.NODE_NAME)
	var camera := get_viewport().get_camera_3d()
	var rig := get_tree().get_first_node_in_group("iso_camera")
	rig.set_physics_process(false)
	for member: PlayerController in ExpeditionManager.squad_manager.members:
		member.set_physics_process(false)
		member.get_node("SquadMateAI").set_physics_process(false)
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if sector.is_ancestor_of(enemy):
			enemy.set_physics_process(false)
	var grid = sector.lighting
	var landmark: ModularRoom
	var equipment := Vector3.ZERO
	var colony := Vector3.ZERO
	var stand := Vector3.ZERO
	var best := INF
	# Pick a real water device and nearby colony under a working lamp, and
	# require the standing point to belong to that same occupied module.
	for candidate: ModularRoom in sector._get_all_modular_rooms():
		if candidate.get_meta("floor_biome","")!="GREENHOUSE" or INFECTION_ART.stage(candidate)<2:
			continue
		var data: Dictionary = pilot._room_sources(candidate)
		for source: Vector3 in data.equipment:
			for infected: Vector3 in data.colonies:
				if source.distance_squared_to(infected)>6.0*6.0:
					continue
				for lamp in grid.fixtures.get(candidate,[]):
					if lamp.kind=="alarm" or not lamp.working() or lamp.global_position.distance_squared_to(infected)>4.8*4.8:
						continue
					for offset in [Vector3(1.7,0,1.3),Vector3(-1.7,0,1.3),Vector3(1.7,0,-1.3),Vector3(-1.7,0,-1.3)]:
						var point: Vector3 = source+offset
						point.y=candidate.global_position.y+0.12
						if pilot._room_at(point)!=candidate:
							continue
						var d: float = source.distance_squared_to(infected)+0.4*lamp.global_position.distance_squared_to(infected)+0.2*point.distance_squared_to(lamp.global_position)-0.25*INFECTION_ART.stage(candidate)
						if d<best:
							best=d
							landmark=candidate
							equipment=source
							colony=infected
							stand=point
	check(is_instance_valid(landmark),"real co-located working lamp, equipment and colony within one module")
	if failures:
		get_tree().quit(1)
		return
	var at := (equipment+colony+stand)/3.0
	at.y=landmark.global_position.y+0.12
	var clean: ModularRoom
	for r: ModularRoom in sector._get_all_modular_rooms():
		if INFECTION_ART.stage(r)==0 and r!=landmark:
			clean=r
			break
	check(is_instance_valid(clean),"transition target has stage zero")
	if failures:
		get_tree().quit(1)
		return
	var physics := _physics_signature(sector)
	var nav := _nav_signature(sector)
	var layout := signature(sector)
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp,true)
	var control := "--greenhouse-air-control" in OS.get_cmdline_user_args()
	var modes := ["calm","calm","calm"] if control else ["calm","flashlight","siren","transition"]
	var pair_index := 0
	for mode in modes:
		var target := clean if mode=="transition" else landmark
		var point := clean.to_global(Vector3(0,0.12,0)) if mode=="transition" else at
		actor.global_position=point+Vector3(1.3,0,1.3) if mode=="transition" else stand
		actor.velocity=Vector3.ZERO
		actor.visual_pivot.rotation.y=0.0
		camera.global_position=point+Vector3(10,12,10)
		camera.look_at(point)
		camera.size=12.0
		SURFACE.update_wall_fade(actor.global_position,camera.global_basis.z)
		GameManager.current_phase=GameManager.Phase.SIREN if mode=="siren" else GameManager.Phase.DAY
		GameManager.seconds_left = 120.0 if mode=="siren" else 0.0
		GameManager.phase_changed.emit(GameManager.current_phase,GameManager.current_day)
		grid.switch(grid.sectors[target],mode!="flashlight",false)
		actor.set_flashlight_enabled(mode=="flashlight")
		if mode=="flashlight":
			var aim := colony-actor.global_position
			actor.visual_pivot.rotation.y=atan2(-aim.x,-aim.z)
			actor.flashlight.look_at(colony,Vector3.UP)
		for lap in 2:
			var enabled := lap==1 if not control or pair_index%2==0 else lap==0
			set_ambience_pilot(enabled)
			pilot._detail_left=999.0
			await get_tree().create_timer(0.75).timeout
			pilot._refresh(actor)
			for i in 20:
				await RenderingServer.frame_post_draw
			var stats: Dictionary=pilot.stats()
			if enabled:
				print("AIR_SCOPE ", mode," actor=",actor.global_position," room=",pilot.room," landmark=",landmark," sources=",pilot._active_sources.size()," lit=",pilot.room.is_lit if is_instance_valid(pilot.room) else false," stage=",INFECTION_ART.stage(pilot.room) if is_instance_valid(pilot.room) else -1)
			if mode in ["siren","transition"] or not enabled:
				check(stats.emitters==0 and stats.voices==0,"quiet / off state "+mode+" "+str(enabled))
			elif mode=="calm":
				check(stats.spore_emitters>0 and stats.steam_emitters==1,"actual active spores and local steam under working equipment light")
			elif mode=="flashlight":
				check(stats.spore_emitters>0 and stats.steam_emitters==0,"actual flashlight reveals spores, unpowered steam off")
			check(stats.particle_cap<=52 and stats.pool_emitters==3 and stats.voice_cap==1,"bounded atmospheric pool")
			var tag := "b" if enabled else "a"
			var file := preload("res://tests/test_artifacts.gd").path("res://.godot/air-"+mode+"-"+tag+".png")
			if not control:
				check(get_viewport().get_texture().get_image().save_png(file)==OK,"capture "+mode+"/"+tag)
			var gpu: Array[float]=[]
			var cpu: Array[float]=[]
			for i in 90:
				await RenderingServer.frame_post_draw
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
				cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
			print("AIR ",JSON.stringify({"mode":mode,"b":enabled,"viewport":str(get_viewport().size),"gpu_p50":_percentile(gpu,0.50),"gpu_p95":_percentile(gpu,0.95),"cpu_p50":_percentile(cpu,0.50),"cpu_p95":_percentile(cpu,0.95),"draws":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"stats":stats}))
			check(_physics_signature(sector)==physics and _nav_signature(sector)==nav and signature(sector)==layout and grid.pool.size()==14,"air pair preserves collision/nav/layout/slots")
		pair_index+=1
	if control:
		print("AIR_CONTROL_DONE failures=",failures)
		get_tree().quit(1 if failures else 0)
		return
	# Real Master mixer recording in the running raid. Controlled event timing
	# makes both quiet cues and the alert audible without a long idle capture.
	GameManager.current_phase=GameManager.Phase.DAY
	GameManager.phase_changed.emit(GameManager.current_phase,GameManager.current_day)
	grid.switch(grid.sectors[landmark],true,false)
	actor.global_position=stand
	actor.velocity=Vector3.ZERO
	actor.set_flashlight_enabled(false)
	set_ambience_pilot(true)
	pilot._detail_left=999.0
	await get_tree().create_timer(0.9).timeout
	pilot._refresh(actor)
	var recorder:=AudioEffectRecord.new()
	recorder.format=AudioStreamWAV.FORMAT_16_BITS
	var index:=AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0,recorder)
	recorder.set_recording_active(true)
	await get_tree().create_timer(0.7).timeout
	check(pilot._play_detail("drip"),"real local drip event in master capture")
	await get_tree().create_timer(1.5).timeout
	check(pilot._play_detail("hinge_creak"),"real local slowed metal creak in master capture")
	await get_tree().create_timer(2.3).timeout
	AudioManager.footstep(actor,-13.0)
	await get_tree().create_timer(1.0).timeout
	GameManager.current_phase=GameManager.Phase.SIREN
	GameManager.seconds_left=120.0
	GameManager.phase_changed.emit(GameManager.current_phase,GameManager.current_day)
	check(pilot.stats().voices==0 and AudioManager._siren_player.playing,"real siren keeps alert voice, local ambience stopped")
	await get_tree().create_timer(2.0).timeout
	recorder.set_recording_active(false)
	var clip:=recorder.get_recording()
	AudioServer.remove_bus_effect(0,index)
	if clip:
		var bytes:=clip.data
		var peak:=0.0
		var squares:=0.0
		for i in range(0,bytes.size(),2):
			var sample:=float(bytes.decode_s16(i))/32768.0
			peak=maxf(peak,absf(sample))
			squares+=sample*sample
		var rms:=sqrt(squares/maxf(1.0,float(bytes.size())/2.0))
		var wav:=preload("res://tests/test_artifacts.gd").path(ProjectSettings.globalize_path("res://.godot/greenhouse-master-preview.wav"))
		check(clip.save_to_wav(wav)==OK and clip.get_length()>6.0 and rms>0.001 and peak<0.997,"Real Master capture %.2fs / peak %.1f dBFS / RMS %.1f dBFS" % [clip.get_length(),linear_to_db(peak),linear_to_db(rms)])
	else:
		check(false,"Master recording available")
	set_ambience_pilot(false)
	GameManager.current_phase=GameManager.Phase.DAY
	GameManager.phase_changed.emit(GameManager.current_phase,GameManager.current_day)
	print("AIR_DONE failures=",failures)
	get_tree().quit(1 if failures else 0)
