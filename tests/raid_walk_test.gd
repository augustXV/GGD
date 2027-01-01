extends Node

# Drives the normal player input and lift interaction. No position, HP, speed or time-scale overrides.
const CASES := [["RESIDENTIAL",54317,"54320"],["GREENHOUSE",78533,"54319"],["BETONVOROT_BIOME",701,"54318"],["RESIDENTIAL",54317,"54320"]]
var failures := 0
var sampling := false
var frames_drawn := 0
var sample_start := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ",label)

func _process(_delta: float) -> void:
	if sampling:
		frames_drawn += 1

func release() -> void:
	for action: String in ["move_left","move_right","move_forward","move_backward"]:
		Input.action_release(action)

func steer(player: PlayerController, direction: Vector3) -> void:
	var cam := player.camera_rig.get_active_camera()
	var right := Vector3(cam.global_basis.x.x,0,cam.global_basis.x.z).normalized()
	var back := Vector3(cam.global_basis.z.x,0,cam.global_basis.z.z).normalized()
	var x := direction.dot(right)
	var y := direction.dot(back)
	release()
	if x>0: Input.action_press("move_right",x)
	else: Input.action_press("move_left",-x)
	if y>0: Input.action_press("move_backward",y)
	else: Input.action_press("move_forward",-y)

func walk(player: PlayerController, nav: RID, goal: Vector3) -> bool:
	var path := PackedVector3Array()
	var last_plan := -100
	for tick in 900:
		await get_tree().physics_frame
		if not is_instance_valid(player) or GameManager.is_game_over or player.current_hp<=0:
			break
		var delta := goal-player.global_position
		delta.y = 0
		if delta.length()<1.0:
			release()
			return true
		if tick-last_plan>=24:
			path = NavigationServer3D.map_get_path(nav,player.global_position,goal,true)
			last_plan = tick
		var next := goal
		for point in path:
			var d := point-player.global_position
			d.y = 0
			if d.length()>0.85:
				next = point
				break
		var dir := next-player.global_position
		dir.y = 0
		if dir.length_squared()>0.001:
			steer(player,dir.normalized())
	release()
	return false

func turn_point(nav: RID, start: Vector3, rooms: Array) -> Vector3:
	for room: ModularRoom in rooms:
		var path := NavigationServer3D.map_get_path(nav,start,room.global_position,true)
		if path.size()<2 or path[-1].distance_to(room.global_position)>3:
			continue
		var distance := 0.0
		for i in range(1,path.size()):
			var length := path[i-1].distance_to(path[i])
			if distance+length>=11.0 and length>0.01:
				return path[i-1].lerp(path[i],(11.0-distance)/length)
			distance += length
	return Vector3.INF

func event_signature(sector: ExpeditionSector) -> String:
	var entries: Array[String] = []
	for room: ModularRoom in sector._get_non_entry_rooms():
		for zone: Dictionary in room.get_meta("inner_zones",[]):
			entries.append(str([room.get_center_cell(),zone.side,zone.incident,zone.wear]))
	for flat: Node3D in get_tree().get_nodes_in_group("expedition_flats"):
		if sector.is_ancestor_of(flat) and flat.has_meta("trace_event"):
			entries.append(str([sector.to_local(flat.global_position).snapped(Vector3.ONE*0.01),flat.get_meta("trace_event"),flat.get_meta("wear")]))
	entries.sort()
	return str(entries).sha256_text()
func ready_sector() -> bool:
	var deadline := Time.get_ticks_msec()+45000
	while Time.get_ticks_msec()<deadline:
		var sector := ExpeditionManager.active_sector
		var player := get_tree().get_first_node_in_group("player") as PlayerController
		if is_instance_valid(sector) and is_instance_valid(player) and not player.is_input_locked and sector.generator.build_metrics.has("nav_bake_usec") and not sector.nav_region.is_baking():
			var nav := sector.nav_region.get_navigation_map()
			if NavigationServer3D.map_get_iteration_id(nav)>0 and NavigationServer3D.map_get_closest_point(nav,player.global_position).distance_to(player.global_position)<3:
				return true
		await get_tree().physics_frame
	return false
func lift_interaction(player: PlayerController, sector: ExpeditionSector) -> bool:
	var lift := sector._entry_room.get_node("ElevatorExit") as ExpeditionExit
	for i in 6:
		if not ExpeditionManager.is_expedition_active:
			return true
		player.visual_pivot.look_at(lift.global_position+Vector3.UP*0.9)
		await get_tree().physics_frame
		player.visual_pivot.look_at(lift.global_position+Vector3.UP*0.9)
		player._refresh_interaction()
		if i==5: print("LIFT DEBUG distance=",player.global_position.distance_to(lift.global_position)," target=",player._current_target," bodies=",player.interaction_zone.get_overlapping_bodies())
		if player._current_target==lift:
			var event := InputEventAction.new()
			event.action = "interact"
			event.pressed = true
			Input.parse_input_event(event)
			await get_tree().physics_frame
			event = InputEventAction.new()
			event.action = "interact"
			event.pressed = false
			Input.parse_input_event(event)
			await get_tree().physics_frame
	return not ExpeditionManager.is_expedition_active

func capture(label: String) -> void:
	if DisplayServer.get_name()=="headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.godot/dev-tests/traces-patrol-stage8"))
	var path := "res://.godot/dev-tests/traces-patrol-stage8/"+label+".png"
	get_viewport().get_texture().get_image().save_png(path)
	print("FRAME ",path)

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25:
		await get_tree().physics_frame
	EconomyManager.add_resource("fuel",60)
	var signatures := {}
	for c: Array in CASES:
		if not ExpeditionManager.start_expedition("shallow",c[0],[],true,c[2],"",true,c[1]):
			check(false,str(c)+" launch")
			break
		if not await ready_sector():
			check(false,str(c)+" navigation/arrival")
			ExpeditionManager.abort_expedition()
			break
		var sector := ExpeditionManager.active_sector
		var player := get_tree().get_first_node_in_group("player") as PlayerController
		var nav := sector.nav_region.get_navigation_map()
		var start := player.global_position
		var hp := player.current_hp
		var goal := turn_point(nav,start,sector._get_non_entry_rooms())
		if not goal.is_finite():
			check(false,str(c)+" no route")
			ExpeditionManager.abort_expedition()
			break
		frames_drawn = 0
		sample_start = Time.get_ticks_usec()
		sampling = true
		var outward := await walk(player,nav,goal)
		await capture(str(c[1])+"-out")
		var lift_approach := sector.get_exit_position()-sector._entry_room.global_basis.x
		var home := await walk(player,nav,lift_approach) if outward else false
		sampling = false
		var seconds := (Time.get_ticks_usec()-sample_start)/1000000.0
		var traveled := Vector2(player.global_position.x-start.x,player.global_position.z-start.z).length()
		check(outward and home,str(c)+" walked route")
		var returned := await lift_interaction(player,sector) if home else false
		check(returned,str(c)+" lift interaction")
		print("WALK seed=",c[1]," biome=",c[0]," outward=",outward," home=",home," returned=",returned,
			" start_hp=",hp," end_hp=",player.current_hp," return_distance=",traveled,
			" seconds=",seconds," fps=",float(frames_drawn)/maxf(seconds,0.01)," renderer=",DisplayServer.get_name())
		if not returned:
			ExpeditionManager.abort_expedition()
			break
		for i in 20:
			await get_tree().physics_frame
	release()
	print("WALK RESULT failures=",failures)
	get_tree().quit(1 if failures else 0)
