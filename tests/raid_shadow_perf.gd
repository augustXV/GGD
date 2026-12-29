extends Node

const LIGHTING := preload("res://scripts/expedition/raid_lighting.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
const WARM := 36
const SAMPLES := 144
var printed_profile := false
var can_profile := false
var all_shadows: Array[Light3D] = []
var candidate_trial := "--try-shadow-batch" in OS.get_cmdline_user_args()
var trial_originals: Array[MeshInstance3D] = []
var trial_batches: Array[MeshInstance3D] = []
var trial_images := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func shadow_set(enabled: bool) -> void:
	for light in all_shadows:
		if is_instance_valid(light):
			light.shadow_enabled = enabled

func collect_shadows() -> void:
	all_shadows.clear()
	for light: Light3D in get_tree().root.find_children("*","Light3D",true,false):
		if light.shadow_enabled:
			all_shadows.append(light)

func audit(scope: Node, title: String) -> void:
	var groups := {}
	var active := 0
	var meshes := 0
	var shadow_only := 0
	var opaque := 0
	var csg := 0
	var exact := 0
	var aabb := 0
	var bounds_groups := {}
	var duplicates := []
	for light: Light3D in scope.find_children("*","Light3D",true,false):
		if light.is_visible_in_tree() and light.shadow_enabled:
			active += 1
	for mesh: MeshInstance3D in scope.find_children("*","MeshInstance3D",true,false):
		if not mesh.is_visible_in_tree() or mesh.layers==0 or mesh.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		meshes += 1
		if mesh.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			shadow_only += 1
		else:
			opaque += 1
		if mesh.name!="WallShadowCaster" or not mesh.mesh is BoxMesh:
			continue
		var xf := mesh.global_transform
		var k := [mesh.mesh.size,xf]
		groups.get_or_add(k,[]).append(str(mesh.get_path()))
		var b: AABB = xf*mesh.mesh.get_aabb()
		var bk := [b.position.snapped(Vector3.ONE*0.0001),b.size.snapped(Vector3.ONE*0.0001)]
		bounds_groups.get_or_add(bk,[]).append(str(mesh.get_path()))
	for key in groups:
		if groups[key].size()>1:
			exact += groups[key].size()-1
	for key in bounds_groups:
		if bounds_groups[key].size()>1:
			aabb += bounds_groups[key].size()-1
			if duplicates.size()<4: duplicates.append(bounds_groups[key])
	for shape: CSGShape3D in scope.find_children("*","CSGShape3D",true,false):
		if shape.is_visible_in_tree() and shape.layers!=0 and shape.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			csg += 1
	print("SHADOW_AUDIT ",JSON.stringify({"scene":title,"visible_shadow_lights":active,"mesh_casters":meshes,"shadow_only":shadow_only,"opaque_casters":opaque,"csg_casters":csg,"wall_proxies":groups.size()+exact,"exact_duplicate_proxies":exact,"aabb_duplicate_candidates":aabb,"examples":duplicates}))

# Test-only candidate. Keep original wall nodes and collision; switch only their
# shadow rendering for A/B. Do not select socket plugs, gates, scripted owners,
# doors or geometry outside known plain static subtrees.
func _candidate_path(node: Node, stop: Node) -> bool:
	while node != null and node != stop:
		if node.get_script()!=null or not node.get_class() in ["Node3D","StaticBody3D"]:
			return false
		for tag in node.get_groups():
			if not tag in ["expedition_flats","room_equipment","raid_worksites"]:
				return false
		node = node.get_parent()
	return node==stop

func build_shadow_trial(roots: Array, title: String) -> void:
	var start := Time.get_ticks_usec()
	var before_ram := Performance.get_monitor(Performance.MEMORY_STATIC)
	var before_vram := Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)
	var accepted := 0
	var rejected := 0
	for root: Node3D in roots:
		if root==null:
			continue
		var groups := {}
		for proxy: MeshInstance3D in root.find_children("WallShadowCaster","MeshInstance3D",true,false):
			if not proxy.mesh is BoxMesh or not proxy.is_visible_in_tree() or proxy.cast_shadow!=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			var wall := proxy.get_parent()
			if not wall is MeshInstance3D or not wall.is_in_group("base_wall_visuals"):
				continue
			var body := wall.get_parent()
			if not body is StaticBody3D or not _candidate_path(body,root):
				continue
			if not proxy.global_basis.get_scale().is_equal_approx(Vector3.ONE) or proxy.global_basis.determinant()<0.0:
				continue
			if maxf(proxy.mesh.size.x,proxy.mesh.size.z)>8.0:
				continue
			var at := root.to_local(proxy.global_position)
			var cell := Vector2i(floori(at.x/6.0),floori(at.z/6.0))
			var key := [cell,proxy.layers,proxy.material_override]
			groups.get_or_add(key,[]).append(proxy)
		for key in groups:
			var group: Array = groups[key]
			if group.size()<3:
				continue
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			var expected := PackedVector3Array()
			for proxy: MeshInstance3D in group:
				var xf := root.global_transform.affine_inverse()*proxy.global_transform
				tool.append_from(proxy.mesh,0,xf)
				for v in proxy.mesh.get_faces():
					expected.append(xf*v)
			var packed := tool.commit()
			if packed==null:
				rejected += group.size()
				continue
			var actual := packed.get_faces()
			var equal := actual.size()==expected.size()
			if equal:
				for i in actual.size():
					if actual[i].distance_to(expected[i])>0.0002:
						equal = false
						break
			if not equal:
				rejected += group.size()
				continue
			var first := group[0] as MeshInstance3D
			var batch := MeshInstance3D.new()
			batch.name = "ShadowTrialBatch"
			batch.mesh = packed
			batch.material_override = first.material_override
			batch.layers = first.layers
			batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			batch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			batch.visible = false
			root.add_child(batch)
			trial_batches.append(batch)
			for proxy: MeshInstance3D in group:
				trial_originals.append(proxy)
			accepted += group.size()
	print("SHADOW_TRIAL_BUILD ",JSON.stringify({"scene":title,"sources":accepted,"batches":trial_batches.size(),"rejected_face_order":rejected,"usec":Time.get_ticks_usec()-start,"engine_bytes_delta":Performance.get_monitor(Performance.MEMORY_STATIC)-before_ram,"buffer_bytes_delta":Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)-before_vram}))

func trial_set(enabled: bool) -> void:
	for proxy: MeshInstance3D in trial_originals:
		if is_instance_valid(proxy): proxy.visible = not enabled
	for batch: MeshInstance3D in trial_batches:
		if is_instance_valid(batch): batch.visible = enabled

func trial_clear() -> void:
	trial_set(false)
	for batch: MeshInstance3D in trial_batches:
		if is_instance_valid(batch): batch.queue_free()
	trial_batches.clear()
	trial_originals.clear()
	trial_images.clear()

func _run() -> void:
	if DisplayServer.get_name()=="headless":
		print("FAIL: GPU required")
		get_tree().quit(1)
		return
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(35)
	var camera := get_viewport().get_camera_3d()
	var env: Environment = get_viewport().world_3d.environment
	print("SHADOW_ENV ",JSON.stringify({"gpu":RenderingServer.get_video_adapter_name(),"renderer":ProjectSettings.get_setting("rendering/renderer/rendering_method","forward_plus"),"viewport":str(get_viewport().size),"reflection_probes":get_tree().root.find_children("*","ReflectionProbe",true,false).size(),"ssr":env.ssr_enabled,"ssil":env.ssil_enabled,"sdfgi":env.sdfgi_enabled,"ssao":env.ssao_enabled,"glow":env.glow_enabled,"reflected_source":env.reflected_light_source,"ambient_source":env.ambient_light_source,"exposure":env.tonemap_exposure}))
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	can_profile = RenderingServer.has_method("set_frame_profiling_enabled") and RenderingServer.has_method("get_frame_profile")
	if can_profile:
		RenderingServer.call("set_frame_profiling_enabled",true)
	print("SHADOW_PROFILE_AVAILABLE ",can_profile)
	if "--gpu-timestamps-only" in OS.get_cmdline_user_args():
		for i in 12:
			await RenderingServer.frame_post_draw
		var named_methods := []
		for method: Dictionary in RenderingServer.get_method_list():
			var method_name: String = method.name
			if "profile" in method_name or "timestamp" in method_name:
				named_methods.append(method_name)
		print("RENDERING_SERVER_METHODS ",named_methods)
		var device := RenderingServer.get_rendering_device()
		if device!=null and device.has_method("get_captured_timestamps_count"):
			RenderingServer.call_on_render_thread(func():
				var markers := []
				for i in int(device.call("get_captured_timestamps_count")):
					markers.append({"name":device.call("get_captured_timestamp_name",i),"gpu":device.call("get_captured_timestamp_gpu_time",i),"cpu":device.call("get_captured_timestamp_cpu_time",i)})
				print("RENDERING_DEVICE_TIMESTAMPS ",JSON.stringify(markers))
			)
		for i in 8:
			await RenderingServer.frame_post_draw
		get_tree().quit(0)
		return

	var actor := get_tree().get_first_node_in_group("player") as PlayerController
	var old_pos := actor.global_position
	var old_camera := camera.global_transform
	var old_zoom := camera.size
	var old_flash := actor.flashlight.visible
	var old_yaw := actor.visual_pivot.rotation.y
	var base_scope := main.get_node("BuildingManager").get_child(0)
	audit(base_scope,"base")
	get_tree().paused = true
	collect_shadows()
	if candidate_trial:
		build_shadow_trial([base_scope],"base")
	await scenario("base",actor,old_pos,null,camera,["steady","flashlight"])
	if candidate_trial: trial_clear()
	shadow_set(true)
	actor.global_position = old_pos
	actor.visual_pivot.rotation.y = old_yaw
	actor.set_flashlight_enabled(old_flash)
	camera.global_transform = old_camera
	camera.size = old_zoom
	get_tree().paused = false
	GameManager.current_phase = GameManager.Phase.DAY
	EconomyManager.add_resource("fuel",30)
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320):
		print("FAIL: expedition start")
		get_tree().quit(1)
		return
	await frames(35)
	var sector := ExpeditionManager.active_sector
	while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count()==0:
		await get_tree().process_frame
	var room: ModularRoom = sector.generator._placed_rooms[1]
	for candidate in sector._get_non_entry_rooms():
		if candidate.has_meta("flat_count"):
			room = candidate
			break
	actor = ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	var at := room.to_global(Vector3(0,0.2,0))
	actor.global_position = at
	await frames(50)
	get_tree().paused = true
	var grid: LIGHTING = sector.lighting
	collect_shadows()
	audit(sector,"raid")
	print("SHADOW_RAID ",JSON.stringify({"seed":54320,"room":room.room_id,"focus":str(at),"pool":grid.pool.size(),"fixtures":get_tree().get_nodes_in_group("raid_lamps").size()}))
	if candidate_trial:
		var roots := []
		for module in sector._get_all_modular_rooms():
			roots.append(module.get_node_or_null("FunctionalInterior"))
		build_shadow_trial(roots,"raid")
	await scenario("raid",actor,at,grid,camera,["steady","alarm","flashlight"])
	if candidate_trial: trial_clear()
	shadow_set(true)
	get_tree().paused = false
	GameManager.current_phase = GameManager.Phase.DAY
	if can_profile:
		RenderingServer.call("set_frame_profiling_enabled",false)
	print("SHADOW_BENCH RESULT: complete")
	get_tree().quit(0)

func scenario(title: String, actor: PlayerController, at: Vector3, grid: LIGHTING, camera: Camera3D, modes: Array) -> void:
	for lap in 3:
		for zoom in [4.0,14.0,36.0]:
			for mode in modes:
				# Alternate the order to avoid a simple warm-up bias.
				var order := ([false,true] if lap%2==0 else [true,false]) if candidate_trial else ([true,false] if lap%2==0 else [false,true])
				for enabled: bool in order:
					await sample(title,actor,at,grid,camera,zoom,mode,lap,enabled)

func sample(title: String, actor: PlayerController, at: Vector3, grid: LIGHTING, camera: Camera3D, zoom: float, mode: String, lap: int, enabled: bool) -> void:
	shadow_set(true if candidate_trial else enabled)
	if candidate_trial: trial_set(enabled)
	GameManager.current_phase = GameManager.Phase.SAMOSBOR if mode=="alarm" else GameManager.Phase.DAY
	actor.set_flashlight_enabled(mode=="flashlight")
	actor.global_position = at
	camera.global_position = at+Vector3(10,12,10)
	camera.look_at(at)
	camera.size = zoom
	if is_instance_valid(grid):
		grid.clock = 10.0
		grid.timer = 0.0
		grid.refresh_left = 0.0
		grid.last_focus = Vector3.INF
		grid.invalidate_lamp_schedule()
		for light in grid.pool:
			light.hide()
		grid.assigned.clear()
		grid._process(0.075)
	var frame_times: Array[float] = []
	var sum := Vector4.ZERO
	var gpu_total := 0.0
	var cpu_total := 0.0
	var engine_ram := 0.0
	var vram := 0.0
	var passes := {}
	var pass_samples := 0
	var vp := get_viewport().get_viewport_rid()
	for i in WARM+SAMPLES:
		var before := Time.get_ticks_usec()
		# Deliberately move an original shadow caster and flashlight every frame.
		# Same positions/clock in each A/B, no altered gameplay collisions.
		actor.global_position = at+Vector3(sin(float(i)*0.04)*0.60,0,cos(float(i)*0.04)*0.60)
		actor.visual_pivot.rotation.y = sin(float(i)*0.027)*0.65
		SURFACE.update_wall_fade(actor.global_position,camera.global_basis.z)
		if is_instance_valid(grid):
			grid._process(1.0/60.0)
		await get_tree().process_frame
		if i<WARM:
			continue
		frame_times.append((Time.get_ticks_usec()-before)/1000.0)
		sum += Vector4(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),Performance.get_monitor(Performance.TIME_PROCESS)*1000,Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000)
		gpu_total += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu_total += RenderingServer.viewport_get_measured_render_time_cpu(vp)
		engine_ram = maxf(engine_ram,Performance.get_monitor(Performance.MEMORY_STATIC))
		vram = maxf(vram,Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
		if can_profile and i%18==0:
			var profile: Array = RenderingServer.call("get_frame_profile")
			if not profile.is_empty():
				if not printed_profile:
					print("GPU_PROFILE_RAW ",JSON.stringify(profile))
					printed_profile = true
				pass_samples += 1
				for p: Dictionary in profile:
					var key: String = str(p.get("name","?"))
					var value: Vector2 = passes.get(key,Vector2.ZERO)
					passes[key] = value+Vector2(float(p.get("cpu_msec",0.0)),float(p.get("gpu_msec",0.0)))
	frame_times.sort()
	var n := frame_times.size()
	var pass_mean := {}
	if pass_samples:
		for key in passes:
			var value: Vector2 = passes[key]/pass_samples
			pass_mean[key] = [value.x,value.y]
	print("SHADOW_SAMPLE ",JSON.stringify({"scene":title,"lap":lap,"zoom":zoom,"mode":mode,"shadows":true if candidate_trial else enabled,"candidate":enabled if candidate_trial else false,"fps":1000.0*n/frame_times.reduce(func(a,b):return a+b),"p95_ms":frame_times[int(n*0.95)],"p99_ms":frame_times[int(n*0.99)],"gpu_ms":gpu_total/n,"render_cpu_ms":cpu_total/n,"draws":sum.x/n,"triangles":sum.y/n,"process_ms":sum.z/n,"physics_ms":sum.w/n,"ram_mib":engine_ram/1048576.0,"vram_mib":vram/1048576.0,"pass_samples":pass_samples,"passes":pass_mean}))

	if candidate_trial and lap==0 and ((mode=="steady" and zoom==14.0) or (mode=="flashlight" and zoom==14.0) or (mode=="alarm" and zoom==36.0)):
		for i in 12: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var key := "%s/%s/%s" % [title,mode,zoom]
		var records: Dictionary = trial_images.get_or_add(key,{})
		records[enabled] = img
		if records.has(true) and records.has(false):
			var metrics: Dictionary = records[false].compute_image_metrics(records[true],false)
			print("SHADOW_TRIAL_IMAGE ",JSON.stringify({"key":key,"metrics":metrics,"ok":metrics.peak_snr>=45.0 and metrics.mean<0.2}))
			if "--capture-shadow-trial" in OS.get_cmdline_user_args() and not OS.get_environment("GGD_TEST_ARTIFACTS").is_empty():
				var path := OS.get_environment("GGD_TEST_ARTIFACTS").path_join(key.replace("/","_"))
				records[false].save_png(path+"_a.png")
				records[true].save_png(path+"_b.png")
			trial_images.erase(key)
