extends Node

const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, title: String) -> void:
	print("PASS: " if ok else "FAIL: ",title)
	if not ok:
		failures += 1

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func verify_dressing(scope: Node, minimum: int, title: String) -> void:
	var count := 0
	var keys := {}
	var nonblocking := true
	for node: Node3D in get_tree().get_nodes_in_group("room_dressing"):
		if not scope.is_ancestor_of(node):
			continue
		count += 1
		keys[node.get_meta("decor_key")] = true
		nonblocking = nonblocking and node.find_children("*","CollisionObject3D",true,false).is_empty() and node.find_child("Prop_*",true,false) != null
	check(count >= minimum and keys.size() >= 5 and nonblocking,"%s: %d GLB details / %d kinds, no extra collision bodies" % [title,count,keys.size()])

func verify_facilities() -> void:
	var slot := ApartmentSlot.new()
	add_child(slot)
	var choices := slot.type_choices()
	slot.free()
	for kind in choices:
		slot = ApartmentSlot.new()
		slot.facility_size = Vector2(3.1,4.6)
		add_child(slot)
		var ok := slot.build(kind,true)
		var keys := {}
		for visual in slot.find_children("Prop_*","",true,false):
			keys[visual.get_meta("prop_key")] = true
		if kind=="storage":
			ok = ok and keys.has("bunker_shelf") and keys.has("bunker_carton")
			for box: CSGBox3D in slot.find_children("*","CSGBox3D",true,false):
				var bounds: AABB = slot.global_transform.affine_inverse()*box.global_transform*AABB(-box.size/2,box.size)
				ok = ok and not bounds.intersects(AABB(Vector3(-0.65,0,-2.3),Vector3(1.3,1.8,2.3)))
		check(ok and keys.size()>=2,"Furnished base room "+kind)
		slot.free()

func verify_mounts(scope: Node, minimum: int) -> void:
	var count := 0
	var anchored := true
	for mount: Node3D in get_tree().get_nodes_in_group("dressing_wall_mounts"):
		if not scope.is_ancestor_of(mount):
			continue
		count += 1
		anchored = anchored and is_instance_valid(mount.support) and mount.get_child_count() == 1
	check(count >= minimum and anchored,"%d decorative wall fixtures with real support" % count)
	for mount: Node3D in get_tree().get_nodes_in_group("dressing_wall_mounts"):
		if not scope.is_ancestor_of(mount):
			continue
		var sample: Vector3 = mount.global_position + Vector3.UP*mount.sample_height
		var wall: GeometryInstance3D = mount.support
		var mat: ShaderMaterial = (wall.material if wall is CSGBox3D else wall.material_override) as ShaderMaterial
		var bottom: float = wall.global_position.y - float(mat.get_shader_parameter("wall_height"))*0.5
		var dir := Vector3(1,0.7,1).normalized()
		var toward := Vector3(dir.x,0,dir.z).normalized()
		SURFACE.update_wall_fade(Vector3(sample.x,bottom+0.4,sample.z)-toward*1.2,dir)
		check((mount.opacity_at(sample) < 0.02) == bool(mat.get_shader_parameter("cutaway_enabled")),"Decor follows wall")
		SURFACE.update_wall_fade(sample+Vector3(60,0,60),dir)
		check(mount.opacity_at(sample) > 0.98,"Decor restored with wall")
		break

func save_preview(focus: Vector3, heading: Vector3, zoom: float, filename: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	add_child(camera)
	camera.global_position = focus + heading.normalized()*18
	camera.look_at(focus)
	camera.make_current()
	await frames(5)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/"+filename+".png"))
	camera.queue_free()

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	verify_dressing(main,30,"Base dressing")
	verify_mounts(main,12)
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	for node: Node3D in get_tree().get_nodes_in_group("room_dressing"):
		if not main.is_ancestor_of(node) or node.get_meta("decor_key") not in ["dining_teapot","retro_kettle","dining_pot","dining_pitcher"]:
			continue
		var module := node.get_parent_node_3d()
		player.global_position = node.global_position+module.global_basis*Vector3(0,-0.9,-1.25)
		await save_preview(node.global_position+module.global_basis*Vector3(0,-0.5,-0.5),module.global_basis*Vector3(1,2,-1),6,"clutter_base_preview")
		break
	if DisplayServer.get_name() != "headless":
		player.global_position = Vector3(0,0.1,0)
		for mount: Node3D in get_tree().get_nodes_in_group("dressing_wall_mounts"):
			if main.is_ancestor_of(mount) and mount.global_position.distance_to(player.global_position) > 9 and mount.find_child("Dressing_bunker_clock",true,false) != null:
				await save_preview(mount.global_position,mount.global_basis.z+Vector3.UP*0.3,3.5,"clutter_wall_preview")
				break
	EconomyManager.add_resource("fuel",30)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Start actual residential raid")
	await frames(35)
	var sector := ExpeditionManager.active_sector
	var start := Time.get_ticks_msec()
	while sector.nav_region.is_baking() and Time.get_ticks_msec()-start < 16000:
		await get_tree().process_frame
	var nav_map := sector.nav_region.get_navigation_map()
	while NavigationServer3D.map_get_closest_point(nav_map,sector.get_entry_position()).distance_to(sector.get_entry_position()) > 5 and Time.get_ticks_msec()-start < 16000:
		await get_tree().physics_frame
		OS.delay_msec(20)
	verify_dressing(sector,40,"Raid dressing")
	verify_mounts(sector,10)
	var count := 0
	var rooms := sector._get_non_entry_rooms()
	for room: ModularRoom in rooms:
		var goal := sector._get_room_spawn_point(room)
		var path := NavigationServer3D.map_get_path(nav_map,sector.get_entry_position(),goal,true)
		if path.size() >= 2 and path[-1].distance_to(goal) < 5:
			count += 1
	check(count == rooms.size(),"All generated modules still reachable %d/%d" % [count,rooms.size()])
	player = ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	var anchored := 0
	var sites := 0
	var previews := {}
	for room: ModularRoom in rooms:
		if not room.has_meta("worksites"):
			continue
		var supports: Array[AABB] = []
		for slab in room.get_node("Walls").get_children():
			if slab is CSGBox3D:
				supports.append(slab.transform*AABB(-slab.size/2,slab.size))
		for collider in room.get_node("FunctionalInterior").get_children():
			if collider is StaticBody3D:
				for shape in collider.get_children():
					if shape is CollisionShape3D and shape.shape is BoxShape3D and shape.shape.size.y>=2:
						supports.append(collider.transform*shape.transform*AABB(-shape.shape.size/2,shape.shape.size))
		for bay: Node3D in room.get_node("FunctionalInterior").get_children():
			if not bay.is_in_group("raid_worksites"):
				continue
			sites += 1
			var anchor: Vector2 = bay.get_meta("wall_anchor")
			var delta := bay.position-Vector3(anchor.x,0,anchor.y)
			if delta.normalized().dot(bay.basis.z)>0.999 and delta.length()<=2.11:
				for support in supports:
					if support.grow(0.01).has_point(Vector3(anchor.x,1,anchor.y)):
						anchored += 1
						break
		var style: String = room.get_meta("room_style")
		if not room.get_meta("inner_corridors",[]).is_empty() and not previews.has("corridor"):
			previews["corridor"] = true
			var route: Rect2 = room.get_meta("inner_corridors")[0]
			var mid := route.get_center()
			player.global_position = room.to_global(Vector3(mid.x,0.1,mid.y))
			await save_preview(player.global_position,room.global_basis*Vector3(0.1,1,0.45),22,"inner_corridor")
		if room.has_meta("inner_zones") and not previews.has("inner"):
			previews["inner"] = true
			player.global_position = room.to_global(Vector3(0,0.1,0))
			await save_preview(room.to_global(Vector3.UP),Vector3(0,1,0.15),45,"inner_overview")
			var side: Vector2 = room.get_meta("inner_zones")[0].side
			var focus := room.to_global(Vector3(side.x*12,1,side.y*12))
			await save_preview(focus,room.global_basis*Vector3(-side.x*0.3,1,-side.y*0.48),21,"inner_detail")
		if style in ["gallery","service","workshop","storage"] and not previews.has(style) and room.grid_size==Vector2i.ONE:
			previews[style] = true
			player.global_position = room.to_global(Vector3(0,0.1,0))
			await save_preview(room.to_global(Vector3.UP),Vector3(0,1,0.19),45,"plan_"+style)
	check(sites>0 and sites==anchored,"Furniture runs facing away from walls %d/%d" % [anchored,sites])
	var read_count := 0
	var notes := 0
	player.set_physics_process(false)
	for note: Node3D in get_tree().get_nodes_in_group("shift_logs"):
		if not sector.is_ancestor_of(note):
			continue
		notes += 1
		var approach := note.get_parent_node_3d().to_global(Vector3(note.position.x,0.05,1.36))
		var route := NavigationServer3D.map_get_path(nav_map,sector.get_entry_position(),approach,true)
		if route.is_empty() or route[-1].distance_to(approach)>1.0:
			continue
		player.global_position = approach
		player.visual_pivot.look_at(player.visual_pivot.global_position-note.global_basis.z)
		await frames(4)
		player._refresh_interaction()
		if player._current_target != note:
			continue
		note.interact(player)
		if sector.floor_memory.shift_logs.has(note.key):
			read_count += 1
		if read_count <= 3:
			await save_preview(note.global_position,note.global_basis*Vector3(0.45,1.45,1),14,"shift_preview"+str(read_count))
	player.set_physics_process(true)
	check(notes>0 and read_count==notes,"Reach and read shift logs %d/%d" % [read_count,notes])
	for flat: Node3D in get_tree().get_nodes_in_group("expedition_flats"):
		if not sector.is_ancestor_of(flat):
			continue
		player.global_position = flat.to_global(Vector3(2.4,0.1,7))
		await save_preview(flat.to_global(Vector3(2.4,0.8,8.5)),Vector3(1,2,-1),6,"clutter_raid_preview")
		break
	for room: ModularRoom in rooms:
		if room.get_meta("room_style","") not in ["service","workshop","storage"]:
			continue
		player.global_position = room.to_global(Vector3(12,0.1,12))
		await save_preview(room.to_global(Vector3(12,1,15)),Vector3(1,2,-1),13,"clutter_utility_preview")
		break
	verify_facilities()
	print("ROOM DRESSING RESULT: ",failures)
	get_tree().quit(failures)
