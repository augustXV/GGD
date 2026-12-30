extends Node
var failures := 0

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
		while sector.nav_region.is_baking():
			OS.delay_msec(15)
			await frames(1)
		var grid = sector.lighting
		var lamps := get_tree().get_nodes_in_group("raid_lamps")
		var actor := ExpeditionManager.squad_manager.get_active_leader()
		var original := actor.global_position
		var found := false
		var models := {}
		var fixture
		for lamp in lamps:
			models[lamp.kind] = models.get(lamp.kind,0)+1
			if lamp.key==id: found = lamp.state=="empty" and not lamp.fed
			if lamp.kind=="chandelier" and lamp.working(): fixture = lamp
		print("MODELS ",models," circuits ",grid.circuits.size())
		if lap:
			check(found,"Removed bulb and breaker persist")
			check(BaseEventManager.request_stock.get("light_bulb",0)==1,"Bulb delivered")
		else:
			check(models.has("floor") and models.has("desk") and models.has("tube") and fixture!=null,"Layout fixtures")
			var count := 0
			for panel in grid.circuits:
				count += panel.room_count
			check(count==sector._get_all_modular_rooms().size() and grid.circuits.size()<count,"Each room on one shared circuit")
			var breaker = grid.sectors[fixture.room]
			id = fixture.key
			actor.global_position = fixture.global_position - Vector3.UP*2.35
			actor.set_physics_process(false)
			breaker.set_power(true)
			await frames(145)
			check(fixture.fed and fixture.glow>0 and grid.pool.size()==14,"Power restored")
			check(grid.pool.all(func(light: OmniLight3D) -> bool: return light.shadow_enabled and light.omni_shadow_mode==OmniLight3D.SHADOW_CUBE),"Every pooled lamp has correct cube shadows")
			var rig := get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
			fixture.change("normal")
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
			check(bag.get("light_bulb",0)==1 and fixture.glow==0,"Unscrew")
			fixture.interact(actor)
			check(not bag.has("light_bulb") and fixture.glow>0,"Replace")
			var cam := get_viewport().get_camera_3d()
			actor.global_position += cam.global_basis.x*1.15
			await frames(20)
			var cursor := cam.unproject_position(fixture.global_position)
			check(grid.aimed(cam,cursor)==fixture,"Pick the fixture under the mouse")
			var rules := preload("res://scripts/combat/combat_rules.gd")
			var outcome := rules.fire_outcome(actor,fixture.global_position,false,cursor)
			check(rules.contacted_target(outcome) and outcome.fixture_hit,"Shattered fixture is a real contact outcome")
			check(fixture.state=="broken" and fixture.glow==0,"Shatter")
			ExpeditionManager.collect_supplies({"parts":1})
			fixture.interact(actor)
			check(fixture.state=="empty","Repair socket")
			fixture.change("normal")
			fixture.interact(actor)
			var other: TechPanel = grid.circuits.keys().filter(func(p):return p!=breaker)[0]
			var was_on := other.is_activated
			breaker.interact(actor)
			check(other.is_activated==was_on and grid.circuits[other][0].is_lit==was_on,"Independent breakers")
			check(not fixture.fed and not breaker.is_activated,"Switch off")
			actor.global_position = original
			actor.set_physics_process(true)
		ExpeditionManager.evacuate()
		await frames(12)
	print("LIGHTING RESULT ",failures)
	get_tree().quit(failures)

