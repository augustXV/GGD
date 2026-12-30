extends Node

const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _wait(20)
	EconomyManager.add_resource("fuel", 30)
	var destination: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	_check(ExpeditionManager.start_destination(str(destination.floor_number), [], true, false), "Start numbered expedition")
	await _wait(40)
	var sector := ExpeditionManager.active_sector
	if sector == null:
		get_tree().quit(1)
		return
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var entry := sector._get_all_modular_rooms()[0]
	var wall := entry.get_node("Walls/South_L") as CSGBox3D
	var lintel := entry.get_node("Walls/South_Lintel") as CSGBox3D
	var plug: CSGBox3D
	var total := 0
	var themed := 0
	var interiors := 0
	for room: ModularRoom in sector._get_all_modular_rooms():
		for name_ in ["Walls", "Sockets"]:
			for box: CSGBox3D in room.get_node(name_).find_children("*", "CSGBox3D", true, false):
				total += 1
				if box.material is ShaderMaterial and box.use_collision:
					themed += 1
				if name_ == "Sockets":
					plug = box
		for mesh: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
			if mesh.is_in_group("base_wall_visuals") and mesh.material_override is ShaderMaterial:
				interiors += 1
	_check(total > 0 and total == themed, "Every outer wall and closed plug retains collider and fade material (%d/%d)" % [themed, total])
	_check(interiors > 0, "Interior partitions retain fade (%d)" % interiors)
	_check(lintel.material.get_shader_parameter("wall_bottom") > 2.0, "Door lintel knows floor-relative elevation")
	_check(is_instance_valid(plug), "Closed socket plug exists")
	var camera := get_viewport().get_camera_3d()
	var direction := camera.global_basis.z
	var focus := wall.global_position - entry.global_basis.z * 1.8
	focus.y = entry.global_position.y
	player.global_position = focus + Vector3.UP * 0.4
	await _wait(45)
	_check((wall.material as ShaderMaterial).get_shader_parameter("fade_center").distance_to(player.global_position) < 0.1, "Live expedition player controls wall fade")
	_check(_hit(player, wall.global_position - entry.global_basis.z, wall.global_position + entry.global_basis.z), "Outer wall still collides at torso height")
	_check(_hit(player, lintel.global_position - entry.global_basis.z, lintel.global_position + entry.global_basis.z), "Lintel still collides overhead")
	if is_instance_valid(plug):
		_check(_hit(player, plug.global_position - plug.global_basis.z, plug.global_position + plug.global_basis.z), "Sealed socket still collides")
	var probe := preload("res://scripts/building/base_wall_visual.gd")
	var bounds := Rect2(wall.global_position.x-2,wall.global_position.z-4,4,4)
	SURFACE.update_wall_fade(focus, Vector3.ONE.normalized(),bounds)
	_check(probe.wall_opacity(wall,wall.global_position,Vector2.ZERO)<0.1,"Occupied front wall is cut")
	_check(probe.wall_opacity(wall,wall.global_position+Vector3.RIGHT*2.6,Vector2.ZERO)>0.99,"Next room stays opaque on same wall")
	var sample_zone := Rect2()
	for module in sector.sight_rooms:
		if module.has_meta("flat_count"):
			sample_zone = sector.sight_rooms[module][0]
			break
	_check(sample_zone.has_area(),"Found a residential sight zone")
	if sample_zone.has_area():
		var c := sample_zone.get_center()
		var center := Vector3(c.x,player.global_position.y,c.y)
		_check(sector._sight_bounds(center).is_equal_approx(sample_zone),"Cutaway follows the flat room")
		SURFACE.update_wall_fade(center,Vector3.ONE.normalized(),sample_zone)
		var clip: Vector4 = wall.material.get_shader_parameter("room_clip")
		_check(clip==Vector4(sample_zone.position.x,sample_zone.position.y,sample_zone.end.x,sample_zone.end.y),"Only current room reaches shader")
		SURFACE.update_wall_fade(focus,direction,sector._sight_bounds(focus))
	var faults := get_tree().get_nodes_in_group("room_faults")
	_check(not faults.is_empty(),"Seed has active faults")
	if not faults.is_empty():
		var fault = faults[0]
		var previous := player.global_position
		player.global_position = fault.global_position
		fault.interact(player)
		_check(fault.fixes.has(fault.key) and fault.is_queued_for_deletion(),"Bypass persists on the floor")
		player.global_position = previous
	var nav_map := sector.nav_region.get_navigation_map()
	var timeout := Time.get_ticks_msec() + 12000
	while (sector.nav_region.is_baking() or NavigationServer3D.map_get_closest_point(nav_map, sector.get_entry_position()).distance_to(sector.get_entry_position()) > 10.0) and Time.get_ticks_msec() < timeout:
		OS.delay_msec(20)
		await get_tree().physics_frame
	var route := NavigationServer3D.map_get_path(nav_map, sector.get_entry_position(), sector._get_room_spawn_point(sector._get_non_entry_rooms()[0]), true)
	_check(route.size() >= 2, "Navigation still connects entrance to neighboring module")
	if DisplayServer.get_name() != "headless":
		# Keep the viewpoint absolutely still and compare the same wall pixels.
		for floor_: BuildingFloor in main.find_children("*", "BuildingFloor", true, false):
			floor_.set_process(false)
		sector.set_process(false)
		var fixed := Camera3D.new()
		fixed.projection = Camera3D.PROJECTION_ORTHOGONAL
		fixed.size = 13.0
		get_tree().root.add_child(fixed)
		fixed.global_position = focus + direction * 25.0
		fixed.look_at(focus)
		fixed.make_current()
		SURFACE.update_wall_fade(focus, direction, sector._sight_bounds(focus))
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var near := get_viewport().get_texture().get_image()
		near.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/exp_wall_near.png"))
		SURFACE.update_wall_fade(focus + Vector3(1000, 0, 1000), direction)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var far := get_viewport().get_texture().get_image()
		far.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/exp_wall_opaque.png"))
		_check(near.get_data() != far.get_data(), "Actual renderer changes wall appearance")
		if not sector.passages.is_empty():
			var point: Vector2 = sector.passages[0].get_center()
			var aim := Vector3(point.x,entry.global_position.y,point.y)
			player.global_position = aim + Vector3.UP*0.2
			await _wait(25)
			fixed.size = 29
			fixed.global_position = aim + direction*56
			fixed.look_at(aim)
			SURFACE.update_wall_fade(aim,direction,sector._sight_bounds(aim))
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://.godot/blk_passage.png")
	print("EXPEDITION WALL FADE: ", "OK" if failures == 0 else "FAIL", " | failures=", failures)
	get_tree().quit(failures)

func _hit(player: PlayerController, a: Vector3, b: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(a, b)
	query.exclude = [player.get_rid()]
	return not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _wait(frames: int) -> void:
	for i in range(frames):
		await get_tree().physics_frame

func _check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1