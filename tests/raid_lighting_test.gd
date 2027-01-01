extends Node
var failures := 0

const EFFECTS := preload("res://scripts/combat/shot_effects.gd")

func _wall_hit(hit: Dictionary) -> bool:
	var body := hit.get("collider") as StaticBody3D
	if body == null:
		return false
	for child: Node in body.get_children():
		if child is CollisionShape3D and child.shape is BoxShape3D:
			var size: Vector3 = child.shape.size
			if size.y >= 1.8 and minf(size.x, size.z) <= 0.65:
				return true
	return false

func _reachable(nav: RID, start: Vector3, goal: Vector3) -> bool:
	var path := NavigationServer3D.map_get_path(nav, start, goal, true)
	return path.size() >= 2 and path[-1].distance_to(goal) < 1.0

func _side_wing_case(sector: ExpeditionSector, actor: PlayerController, excluded: Node3D) -> Dictionary:
	var nav := sector.nav_region.get_navigation_map()
	var pivot_offset := actor.visual_pivot.global_position - actor.global_position
	var lamps := get_tree().get_nodes_in_group("raid_lamps")
	for wing: Node in sector.find_children("SideWing2", "Node3D", true, false):
		var back: StaticBody3D
		for child: Node in wing.get_children():
			if child is StaticBody3D and child.get_child_count() > 0 and child.get_child(0) is CollisionShape3D:
				var shape := (child.get_child(0) as CollisionShape3D).shape as BoxShape3D
				if shape != null and shape.size.y > 2 and shape.size.z < 0.5 and child.position.z < -4:
					back = child
		if back == null:
			continue
		var size: Vector3 = (back.get_child(0) as CollisionShape3D).shape.size
		for lamp in lamps:
			if lamp == excluded or lamp.kind != "wall" or lamp.state != "normal":
				continue
			var p: Vector3 = (wing as Node3D).to_local(lamp.global_position)
			if absf(p.z - back.position.z - 0.26) > 0.18 or absf(p.x - back.position.x) > size.x / 2:
				continue
			var blocked := Vector3.INF
			var clear := Vector3.INF
			for dx in range(-24, 25, 2):
				for dz in range(-24, 25, 2):
					var at := (wing as Node3D).to_global(Vector3(p.x + dx, 0.12, p.z + dz))
					var point := NavigationServer3D.map_get_closest_point(nav, at)
					if point.distance_to(at) > 0.7:
						continue
					var origin := point + pivot_offset
					var distance: float = origin.distance_to(lamp.global_position)
					if distance < 1.5 or distance > minf(28.0, actor.weapon_config.fire_range - 1.0):
						continue
					var ray := PhysicsRayQueryParameters3D.create(origin, lamp.global_position, EFFECTS.MASK, [actor.get_rid()])
					var hit := sector.get_world_3d().direct_space_state.intersect_ray(ray)
					if hit.is_empty() and point.distance_to(lamp.global_position) < 3.8 and not clear.is_finite() and _reachable(nav, sector.get_entry_position(), point):
						clear = point
					elif not hit.is_empty() and _wall_hit(hit) and not blocked.is_finite() and _reachable(nav, sector.get_entry_position(), point):
						blocked = point
				if blocked.is_finite() and clear.is_finite():
					return {"lamp": lamp, "blocked": blocked, "clear": clear}
	return {}

func _side_wing_lighting(sector: ExpeditionSector, grid, actor: PlayerController, excluded: Node3D) -> void:
	var sample := _side_wing_case(sector, actor, excluded)
	check(not sample.is_empty(), "SideWing2 has reachable blocked and clear positions")
	if sample.is_empty():
		return
	var lamp: Node3D = sample.lamp
	var original := actor.global_position
	var physics := actor.is_physics_processing()
	actor.set_physics_process(false)
	var initial: String = lamp.get("state")
	var fed: bool = lamp.get("fed")
	var key: String = lamp.get("key")
	var changes_before: Variant = grid.changes.get(key)
	for position: Vector3 in [sample.blocked, sample.clear]:
		actor.global_position = position + Vector3.UP * 0.08
		await frames(12)
		var camera := get_viewport().get_camera_3d()
		var cursor := camera.unproject_position(lamp.global_position)
		var selected: bool = grid.aimed(camera, cursor) == lamp
		check(selected, "SideWing2 fixture selected by normal aiming")
		if not selected:
			break
		var origin := actor.visual_pivot.global_position
		var ray := PhysicsRayQueryParameters3D.create(origin, lamp.global_position, EFFECTS.MASK, [actor.get_rid()])
		var hit := sector.get_world_3d().direct_space_state.intersect_ray(ray)
		var obstructed: bool = position == sample.blocked
		check(_wall_hit(hit) if obstructed else hit.is_empty(), "SideWing2 wall blocks line" if obstructed else "SideWing2 direct line is clear")
		if obstructed and not _wall_hit(hit) or not obstructed and not hit.is_empty():
			break
		EFFECTS.fire(actor, lamp.global_position, false, cursor)
		if obstructed:
			check(lamp.get("state") == initial and lamp.get("fed") == fed and grid.changes.get(key) == changes_before, "Wall protects fixture state")
		else:
			check(lamp.get("state") == "broken" and lamp.get("glow") == 0.0 and grid.changes.get(key) == "broken", "Direct action breaks accessible fixture")
			ExpeditionManager.collect_supplies({"parts": 1})
			lamp.call("interact", actor)
			check(lamp.get("state") == "normal" and lamp.collision_layer == 0, "Accessible fixture repaired")
	actor.global_position = original
	actor.set_physics_process(physics)

func check(ok: bool, msg: String) -> void:
	print("PASS: " if ok else "FAIL: ",msg)
	if not ok: failures += 1

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	var base := main.get_node("BuildingManager").get_child(0) as BuildingFloor
	check(not base._lights.is_empty() and base._lights.all(func(light: OmniLight3D) -> bool: return light.shadow_enabled and light.omni_shadow_mode==OmniLight3D.SHADOW_CUBE),"All actual home base lamps cast cube shadows")
	EconomyManager.add_resource("fuel",40)
	var id := ""
	for lap in 2:
		check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Launch")
		await frames(30)
		var sector := ExpeditionManager.active_sector
		var deadline := Time.get_ticks_msec() + 16000
		var nav := sector.nav_region.get_navigation_map()
		while (sector.nav_region.is_baking() or NavigationServer3D.map_get_closest_point(nav, sector.get_entry_position()).distance_to(sector.get_entry_position()) > 5.0) and Time.get_ticks_msec() < deadline:
			OS.delay_msec(15)
			await frames(1)
		check(NavigationServer3D.map_get_closest_point(nav, sector.get_entry_position()).distance_to(sector.get_entry_position()) <= 5.0, "Navigation synchronized")
		var grid = sector.lighting
		var lamps := get_tree().get_nodes_in_group("raid_lamps")
		var actor := ExpeditionManager.squad_manager.get_active_leader()
		var original := actor.global_position
		var found := false
		var models := {}
		var fixture
		for lamp in lamps:
			if lamp.kind not in ["desk","floor","wall"]:
				check(not lamp.visual.visible and lamp.collision_layer==0,"Ceiling does not obscure or interact")
			models[lamp.kind] = models.get(lamp.kind,0)+1
			if lamp.key==id: found = lamp.state=="normal" and not lamp.fed
			if lamp.kind=="wall" and lamp.state=="normal": fixture = lamp
		print("MODELS ",models," circuits ",grid.circuits.size())
		if lap:
			check(found,"Repair and breaker persist")
			check(BaseEventManager.request_stock.get("light_bulb",0)==0,"No bulbs delivered")
		else:
			check(models.has("floor") and models.has("desk") and models.has("tube") and fixture!=null,"Layout fixtures")
			var count := 0
			for panel in grid.circuits:
				count += panel.room_count
			check(count==sector._get_all_modular_rooms().size() and grid.circuits.size()<count,"Each room on one shared circuit")
			var breaker = grid.sectors[fixture.room]
			id = fixture.key
			actor.global_position = fixture.global_position - Vector3.UP*1.8
			actor.set_physics_process(false)
			breaker.set_power(true)
			await frames(145)
			check(fixture.fed and fixture.glow>0 and grid.pool.size()==14,"Power restored")
			check(grid.pool.all(func(light: OmniLight3D) -> bool: return light.shadow_enabled and light.omni_shadow_mode==OmniLight3D.SHADOW_CUBE),"Every pooled lamp has correct cube shadows")
			var rig := get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
			var initial_zoom := rig.camera.size
			var initial_target := rig._target_zoom_size
			for zoom in [10.0,14.0,36.0]:
				rig.camera.size = zoom
				rig._target_zoom_size = zoom
				await frames(22)
				check(is_instance_valid(fixture.visual) and fixture.visual.is_visible_in_tree() and fixture.glass.is_visible_in_tree(),"Lamp stays visible directly above player at zoom %s" % zoom)
				check(fixture.glow>0.0 and grid.pool.any(func(light: OmniLight3D) -> bool: return light.visible and light.global_position.distance_to(fixture.global_position-Vector3.UP*0.12)<0.02),"Actual pooled light stays on at zoom %s" % zoom)
				if DisplayServer.get_name()!="headless":
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/lamp_close_fix_%s.png" % int(zoom)))
			var original_source := grid.assigned.get(fixture) as OmniLight3D
			check(original_source != null,"Fixture retains its light slot")
			actor.global_position += rig.camera.global_basis.x*0.5
			await frames(30)
			check(grid.assigned.get(fixture) == original_source,"Nearby reorder preserves light slot and shadow cache")
			actor.global_position -= rig.camera.global_basis.x*0.5
			rig.camera.size = initial_zoom
			rig._target_zoom_size = initial_target
			if DisplayServer.get_name()!="headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/lights_flat.png"))
			var bag := BaseEventManager.carried_items
			fixture.interact(actor)
			check(not bag.has("light_bulb") and fixture.glow>0 and fixture.collision_layer==0 and fixture.get_prompt_text()=="","Working lamps stay installed")
			var other: TechPanel = grid.circuits.keys().filter(func(p):return p!=breaker)[0]
			var was_on := other.is_activated
			breaker.interact(actor)
			check(other.is_activated==was_on and grid.circuits[other][0].is_lit==was_on,"Independent breakers")
			check(not fixture.fed and not breaker.is_activated,"Switch off")
			actor.global_position = original
			actor.set_physics_process(true)
			await _side_wing_lighting(sector, grid, actor, fixture)
		ExpeditionManager.evacuate()
		await frames(12)
	print("LIGHTING RESULT ",failures)
	get_tree().quit(failures)

