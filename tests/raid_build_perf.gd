extends Node

# Use identical commands with/without --visible-sector-build.
# --verify prints exact signatures; its readbacks are not a timing sample.
# --capture (with --verify) optionally writes four controlled viewport frames.
func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")
func frames(n):
	for i in n:
		await get_tree().physics_frame
var resource_hashes: Dictionary = {}
var geometry_only := "--geometry-only" in OS.get_cmdline_user_args()
func digest_resource(r: Resource) -> String:
	if r==null: return ""
	var id := r.get_instance_id()
	if resource_hashes.has(id): return resource_hashes[id]
	var values := [r.get_class(),r.resource_path]
	if r is Mesh:
		for i in r.get_surface_count():
			values.append(r.surface_get_arrays(i))
			if not geometry_only:
				values.append(digest_resource(r.surface_get_material(i)))
	elif r is Material:
		for prop in r.get_property_list():
			var key: String = prop.name
			if prop.usage & PROPERTY_USAGE_STORAGE and not key.begins_with("resource_") and not key.begins_with("shader_parameter/fade_"):
				var v = r.get(key)
				if v is Resource: v = v.resource_path
				values.append([key,v])
	elif r is Shape3D:
		for prop in r.get_property_list():
			if prop.usage & PROPERTY_USAGE_STORAGE and not str(prop.name).begins_with("resource_"):
				values.append([prop.name,r.get(prop.name)])
	var result := var_to_bytes(values).hex_encode().sha256_text()
	resource_hashes[id] = result
	return result
func digest_tree(node: Node, ctx: HashingContext):
	var row := [node.get_class(),node.get_child_count(),node.get_script().resource_path if node.get_script()!=null else "",node.get_meta("prop_key",""),node.get_meta("decor_key","")]
	if node is Node3D:
		row.append_array([node.transform,node.visible,node.is_visible_in_tree()])
	if node is GeometryInstance3D:
		row.append_array([node.layers,node.cast_shadow])
		if not geometry_only: row.append(digest_resource(node.material_override))
	if node is MeshInstance3D:
		row.append(digest_resource(node.mesh))
		if node.mesh and not geometry_only:
			for j in node.mesh.get_surface_count(): row.append(digest_resource(node.get_active_material(j)))
	if node is CSGBox3D:
		row.append_array([node.size,node.use_collision])
		if not geometry_only: row.append(digest_resource(node.material))
	if node is CollisionShape3D: row.append_array([node.disabled,digest_resource(node.shape)])
	if node is CollisionObject3D: row.append_array([node.collision_layer,node.collision_mask])
	if node is OmniLight3D: row.append_array([node.omni_range,node.light_energy,node.light_color,node.shadow_enabled])
	if node is RoomSocket: row.append_array([node.is_connected,node.connected_to.global_position if node.connected_to else Vector3.ZERO])
	ctx.update(var_to_bytes(row))
	for child in node.get_children(): digest_tree(child,ctx)
func signature(s) -> String:
	resource_hashes.clear()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for room in s.generator._placed_rooms:
		ctx.update(var_to_bytes([room.room_id,room.occupied_cells,room.rotation_steps,room.get_meta("room_style","")]))
		digest_tree(room,ctx)
	for room in s.lighting.fixtures:
		for lamp in s.lighting.fixtures[room]:
			ctx.update(var_to_bytes([lamp.key,lamp.state,lamp.kind,lamp.phase,lamp.tint,lamp.reach,lamp.fed,lamp.start_at,lamp.glow]))
			digest_tree(lamp,ctx)
	return ctx.finish().hex_encode()
func _run():
	GameManager.current_floor_id = "54321"
	var sandbox: Node = null
	var dev := "--sandbox" in OS.get_cmdline_user_args()
	if dev:
		sandbox = preload("res://scenes/dev_sandbox.tscn").instantiate()
		sandbox.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(sandbox)
		while sandbox.status == null or not sandbox.panel.visible or not get_tree().paused:
			await get_tree().process_frame
		process_mode = Node.PROCESS_MODE_ALWAYS
	else:
		var main := preload("res://scenes/main_test.tscn").instantiate()
		get_tree().root.add_child(main)
		get_tree().current_scene = main
		await frames(30)
	var route := ["INDUSTRIAL","GREENHOUSE","SANTEKH_BIOME"] if dev else ["RESIDENTIAL","RESIDENTIAL","RESIDENTIAL"]
	if dev and not "--verify" in OS.get_cmdline_user_args(): route += route.duplicate()+route.duplicate()
	if not dev and "--verify" in OS.get_cmdline_user_args(): route = ["RESIDENTIAL"]
	for i in route.size():
		var t := Time.get_ticks_usec()
		var ok: bool
		if dev:
			for j in sandbox.biome.item_count:
				if sandbox.biome.get_item_text(j)==route[i]: sandbox.biome.select(j)
			sandbox.floor_number.value=54320+i%3
			sandbox.seed_number.value=54320+i%3
			ok=await sandbox.rebuild()
		else:
			EconomyManager.add_resource("fuel",30)
			ok=ExpeditionManager.start_expedition("shallow",route[i],[],true,"54320","",false,54320)
		if not ok:
			print("FAIL start")
			get_tree().quit(1)
			return
		var s := ExpeditionManager.active_sector
		var sync := Time.get_ticks_usec()-t
		if not s.visible or s.lighting.pool.size()!=14 or ExpeditionManager.squad_manager.members[0].is_input_locked:
			print("FAIL ready visibility/player/light pool")
			get_tree().quit(1)
			return
		if "--verify" in OS.get_cmdline_user_args():
			print("FILL_SIGNATURE ",route[i], " ",signature(s))
			if DisplayServer.get_name()!="headless": get_tree().paused = true
		if DisplayServer.get_name()!="headless": await RenderingServer.frame_post_draw
		var redraw := Time.get_ticks_usec()-t
		var deadline := Time.get_ticks_msec()+15000
		while s.nav_region.is_baking() or s.nav_region.navigation_mesh.get_polygon_count()==0:
			if Time.get_ticks_msec()>deadline:
				print("FAIL navigation bake timeout")
				get_tree().quit(1)
				return
			await get_tree().process_frame
		await get_tree().physics_frame
		while NavigationServer3D.map_get_closest_point(s.nav_region.get_navigation_map(),s.get_entry_position()).distance_to(s.get_entry_position())>5.0:
			if Time.get_ticks_msec()>deadline:
				print("FAIL navigation map attachment timeout")
				get_tree().quit(1)
				return
			await get_tree().physics_frame
		var ready := Time.get_ticks_usec()-t
		if "--verify" in OS.get_cmdline_user_args():
			var nav: NavigationMesh = s.nav_region.navigation_mesh
			var polygons := []
			for j in nav.get_polygon_count(): polygons.append(nav.get_polygon(j))
			print("FILL_NAV ",route[i]," ",var_to_bytes([nav.get_vertices(),polygons]).hex_encode().sha256_text())
			if DisplayServer.get_name()!="headless" and i<3 and "--capture" in OS.get_cmdline_user_args():
				var player := get_tree().get_first_node_in_group("player") as PlayerController
				var camera := get_viewport().get_camera_3d()
				get_tree().paused = true
				var at: Vector3 = s.generator._placed_rooms[1].to_global(Vector3(0,0.3,0))
				player.global_position = at
				player.velocity = Vector3.ZERO
				player.visual_pivot.rotation.y=0.0
				camera.global_position = at+Vector3(10,12,10)
				camera.look_at(at)
				camera.size = 14
				preload("res://scripts/building/base_surface.gd").update_wall_fade(at,camera.global_basis.z)
				s.lighting.clock = 10
				s.lighting.timer = 0
				s.lighting._process(0.0)
				for layer in get_tree().root.find_children("*","CanvasLayer",true,false): layer.hide()
				for j in 10: await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/ggd-fill-"+("b" if not "--visible-sector-build" in OS.get_cmdline_user_args() else "a")+"-"+route[i]+".png"))
			get_tree().paused = false
		print("FILL_METRIC ",JSON.stringify({"mode": "sandbox" if dev else "main","biome":route[i],"lap":i,"viewport":str(get_viewport().size),"sync":sync,"redraw":redraw,"ready":ready,"fill":s.fill_usec,"stages":s.fill_stage_usec,"gen":s.generator.build_metrics,"nav":s.nav_region.navigation_mesh.get_polygon_count(),"stats":s.generation_stats,"ram":Performance.get_monitor(Performance.MEMORY_STATIC),"vram":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)}))
		if not dev:
			ExpeditionManager.evacuate()
			await frames(25)
	get_tree().quit(0)
