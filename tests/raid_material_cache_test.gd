extends Node

const ACTOR := preload("res://scripts/visual/actor_visual.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok:
		failures += 1

func retained_ids(cache: Dictionary) -> Dictionary:
	var ids := {}
	for key in cache:
		var source := int(str(key).get_slice(":",0))
		if source==0 or is_instance_id_valid(source):
			ids[key] = cache[key].get_instance_id()
	return ids

func retains(cache: Dictionary, ids: Dictionary) -> bool:
	for key in ids:
		if not cache.has(key) or cache[key].get_instance_id()!=ids[key]:
			return false
	return true

func stale_skins() -> int:
	var count := 0
	for key in ACTOR._skin_cache:
		if not is_instance_id_valid(int(str(key).get_slice(":",0))):
			count += 1
	return count

func unused_stale_walls() -> int:
	var count := 0
	for key in SURFACE._walls:
		var source_id := int(str(key).get_slice(":",0))
		if source_id==0 or is_instance_id_valid(source_id):
			continue
		var material: ShaderMaterial = SURFACE._walls[key]
		if material.get_reference_count()==2:
			count += 1
	return count

func verify_live_shader() -> void:
	var source := StandardMaterial3D.new()
	source.albedo_color = Color(0.13,0.27,0.53)
	var id := source.get_instance_id()
	var key := "%s:%.2f:%.2f:%s:%s:%s" % [id,2.71,0.12,false,false,false]
	var probe := MeshInstance3D.new()
	probe.mesh = BoxMesh.new()
	probe.material_override = SURFACE.wall_material_from(source,2.71,0.12)
	add_child(probe)
	source = null
	check(not is_instance_id_valid(id),"Original source gone while live fade shader is still attached")
	var material_id := probe.material_override.get_instance_id()
	SURFACE.prune_unused_wall_materials()
	check(SURFACE._walls.has(key) and SURFACE._walls[key].get_instance_id()==material_id,"Live material remains registered and same resource")
	var focus := Vector3(3.2,0.0,6.1)
	SURFACE.update_wall_fade(focus)
	check(probe.material_override.get_shader_parameter("fade_center")==focus,"Live shader still receives camera fade uniforms")
	probe.free()
	SURFACE.prune_unused_wall_materials()
	check(not SURFACE._walls.has(key),"Only unused material from dead source removed")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(35)
	var skins := retained_ids(ACTOR._skin_cache)
	var walls := retained_ids(SURFACE._walls)
	var nav_maps := NavigationServer3D.get_maps().size()
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var warm_counts := Vector2i.ZERO
	for lap in 3:
		EconomyManager.add_resource("fuel",30)
		check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320),"Start fixed-seed trip "+str(lap+1))
		if not ExpeditionManager.is_expedition_active:
			get_tree().quit(1)
			return
		var sector := ExpeditionManager.active_sector
		var retired := sector.get_instance_id()
		while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count()==0:
			await get_tree().process_frame
		await frames(20)
		sector = null
		ExpeditionManager.evacuate()
		await frames(25)
		check(not is_instance_id_valid(retired) and not ExpeditionManager.is_expedition_active and get_tree().get_nodes_in_group("raid_lamps").is_empty(),"Old sector and lamps fully freed")
		check(stale_skins()==0 and unused_stale_walls()==0,"No unusable stale skin/wall cache entries")
		check(retains(ACTOR._skin_cache,skins) and retains(SURFACE._walls,walls),"Live shared base materials retain exact resource IDs")
		check(NavigationServer3D.get_maps().size()==nav_maps and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))==orphans,"No new nav maps or orphan nodes")
		var counts := Vector2i(ACTOR._skin_cache.size(),SURFACE._walls.size())
		if lap==0:
			warm_counts = counts
		else:
			check(counts==warm_counts,"Same biome warm material cache plateaus "+str(counts))
		print("CLEANUP ",ExpeditionManager.material_cache_cleanup_stats)
	verify_live_shader()
	print("RAID MATERIAL CACHE RESULT: ",failures)
	get_tree().quit(failures)
