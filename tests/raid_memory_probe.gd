extends Node

const PROP := preload("res://scripts/visual/prop_visual.gd")
const PARTS := preload("res://scripts/expedition/interior_parts.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
const CLEAN := preload("res://scripts/building/coplanar_face_cleanup.gd")
const PBR := preload("res://scripts/building/period_pbr.gd")
const WALL := preload("res://scripts/building/wall_material_library.gd")
const MOUNT := preload("res://scripts/building/wall_attachment.gd")
const ROOM := preload("res://scripts/expedition/expedition_room_layout.gd")
const ACTOR := preload("res://scripts/visual/actor_visual.gd")
const WEAPON := preload("res://scripts/visual/armory_weapon_model.gd")

const ROUTE := [
	["RESIDENTIAL","54320"], ["RESIDENTIAL","54320"], ["RESIDENTIAL","54320"],
	["ABANDONED","54322"], ["INDUSTRIAL","54323"], ["CONTAMINATED","54324"],
	["GREENHOUSE","54325"], ["FROST_CONDENSER_BIOME","54326"], ["SANTEKH_BIOME","54327"],
	["RESIDENTIAL","54320"]
]

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func settle(n: int) -> void:
	await frames(n)
	if DisplayServer.get_name()!="headless":
		for i in 4:
			await RenderingServer.frame_post_draw

func point(lap: int, phase: String, biome: String, extra: Dictionary = {}) -> void:
	var stale_skin := 0
	for key in ACTOR._skin_cache:
		if not is_instance_id_valid(int(str(key).get_slice(":",0))): stale_skin += 1
	var stale_wall := 0
	var unused_wall := 0
	var wall_refs := {}
	for key in SURFACE._walls:
		var source_id := int(str(key).get_slice(":",0))
		if source_id==0 or is_instance_id_valid(source_id):
			continue
		stale_wall += 1
		var material: ShaderMaterial = SURFACE._walls[key]
		var count := material.get_reference_count()
		wall_refs[count] = wall_refs.get(count,0)+1
		if count<=2: unused_wall += 1
	var report := {
		"lap":lap,"phase":phase,"biome":biome,"ticks_msec":Time.get_ticks_msec(),
		"static_bytes":Performance.get_monitor(Performance.MEMORY_STATIC),
		"static_peak_bytes":Performance.get_monitor(Performance.MEMORY_STATIC_MAX),
		"objects":Performance.get_monitor(Performance.OBJECT_COUNT),
		"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"orphans":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"video_bytes":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
		"texture_bytes":Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),
		"buffer_bytes":Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED),
		"nav_maps":NavigationServer3D.get_maps().size(),
		"raid_lamps":get_tree().get_nodes_in_group("raid_lamps").size(),
		"floor_memories":ExpeditionManager.floor_memories.size(),"cache_cleanup":ExpeditionManager.material_cache_cleanup_stats.duplicate(),
		"caches":{
			"prop_scene":PROP._models.size(),"prop_bounds":PROP._model_bounds.size(),"prop_worn":PROP._worn_materials.size(),
			"part_material":PARTS.materials.size(),"part_mesh":PARTS.shapes.size(),"part_collision":PARTS._collision_shapes.size(),
			"surface_floor":SURFACE._cache.size(),"surface_wall":SURFACE._walls.size(),"surface_wall_stale":stale_wall,"surface_wall_unused":unused_wall,"surface_wall_stale_refs":wall_refs,"surface_shadow":SURFACE._shadow_meshes.size(),
			"coplanar_mesh":CLEAN._render_meshes.size(),"pbr_textures":PBR._textures.size(),"wall_material":WALL._cache.size(),
			"wall_buckets":MOUNT._buckets.size(),"wall_previous":MOUNT._previous.size(),
			"room_material":ROOM._object_materials.size(),"actor_skin":ACTOR._skin_cache.size(),"actor_skin_stale":stale_skin,
			"weapon_mesh":WEAPON._meshes.size(),"weapon_material":WEAPON._materials.size(),"weapon_asset":WEAPON._assets.size()
		}
	}
	report.merge(extra,true)
	print("MEMORY_POINT ",JSON.stringify(report))
	# Keep the sampled state stable while the external observer queries the PID.
	OS.delay_msec(150)

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await settle(35)
	print("MEMORY_BENCH ",JSON.stringify({"pid":OS.get_process_id(),"renderer":DisplayServer.get_name(),"gpu":RenderingServer.get_video_adapter_name(),"viewport":str(get_viewport().size),"route":ROUTE}))
	point(0,"base_initial","")
	for i in ROUTE.size():
		var biome: String = ROUTE[i][0]
		var number: String = ROUTE[i][1]
		EconomyManager.add_resource("fuel",30)
		var start := Time.get_ticks_usec()
		if not ExpeditionManager.start_expedition("shallow",biome,[],true,number,"",false,int(number)):
			print("FAIL: expedition start ",i+1," ",biome)
			get_tree().quit(1)
			return
		var sector := ExpeditionManager.active_sector
		var sector_id := sector.get_instance_id()
		var sync_usec := Time.get_ticks_usec()-start
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
		var first_draw_usec := Time.get_ticks_usec()-start
		while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count()==0:
			await get_tree().process_frame
		var ready_usec := Time.get_ticks_usec()-start
		await settle(20)
		point(i+1,"raid_ready",biome,{"sync_usec":sync_usec,"first_draw_usec":first_draw_usec,"ready_usec":ready_usec,"fill_usec":sector.fill_usec,"rooms":sector.generator._placed_rooms.size(),"nav_polys":sector.nav_region.navigation_mesh.get_polygon_count(),"mesh_count":sector.find_children("*","MeshInstance3D",true,false).size()})
		sector = null
		var back := Time.get_ticks_usec()
		ExpeditionManager.evacuate()
		var return_sync_usec := Time.get_ticks_usec()-back
		await settle(3)
		var early_usec := Time.get_ticks_usec()-back
		point(i+1,"base_early",biome,{"return_sync_usec":return_sync_usec,"return_early_usec":early_usec,"sector_freed":not is_instance_id_valid(sector_id)})
		await settle(35)
		point(i+1,"base_settled",biome,{"sector_freed":not is_instance_id_valid(sector_id),"raid_active":ExpeditionManager.is_expedition_active})
		if is_instance_id_valid(sector_id) or ExpeditionManager.is_expedition_active or not get_tree().get_nodes_in_group("raid_lamps").is_empty():
			print("FAIL: lingering expedition tree ",i+1)
			get_tree().quit(1)
			return
	await settle(90)
	point(10,"base_final","RESIDENTIAL")
	print("MEMORY_BENCH RESULT: 10 trips completed")
	get_tree().quit(0)
