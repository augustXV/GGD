extends Node
var tag := ""
func _ready() -> void:
	call_deferred("_run")
func count_nodes(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += count_nodes(child)
	return total
func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):
			tag = arg.trim_prefix("--tag=")
	var mode := "headless" if DisplayServer.get_name() == "headless" else "gpu"
	var output := "res://doc/modular-"+tag+"-"+mode+".json"
	if not tag.is_empty() and (FileAccess.file_exists(output) or (mode == "gpu" and FileAccess.file_exists("res://doc/modular-"+tag+".png"))):
		print("FAIL: refusing to overwrite evidence")
		get_tree().quit(1)
		return
	GameManager.current_floor_id = "54321"
	add_child(preload("res://scenes/main_test.tscn").instantiate())
	for i in 25:
		await get_tree().physics_frame
	var results := []
	for lap in 3:
		EconomyManager.add_resource("fuel",30)
		var start := Time.get_ticks_usec()
		if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320):
			get_tree().quit(1)
			return
		var sector := ExpeditionManager.active_sector
		var sync_usec := Time.get_ticks_usec() - start
		var first_draw_usec := -1
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			first_draw_usec = Time.get_ticks_usec() - start
		while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count() == 0:
			await get_tree().process_frame
		var ready_usec := Time.get_ticks_usec()-start
		var signature := []
		var rooms := sector.generator._placed_rooms
		var sockets := 0
		var connected := 0
		for room in rooms:
			var links := []
			for sock in room.get_sockets():
				sockets += 1
				if sock.is_connected:
					connected += 1
					var peer := sock.connected_to.get_parent().get_parent() as ModularRoom
					links.append([str(sock.name),rooms.find(peer),str(sock.connected_to.name)])
			signature.append([room.room_id,str(room.position),room.rotation_steps,str(room.occupied_cells),room.get_meta("route_role",""),room.get_meta("assigned_faction_anchor",""),room.get_meta("spawn_hidden_recruit",false),links])
		var row := {"lap":lap,"sync_usec":sync_usec,"ready_usec":ready_usec,"first_draw_usec":first_draw_usec,"generator":sector.generator.build_metrics.duplicate(),"fill_usec":sector.fill_usec,"nodes":count_nodes(sector),"meshes":sector.find_children("*","MeshInstance3D",true,false).size(),"sockets":sockets,"connected":connected,"nav_polys":sector.nav_region.navigation_mesh.get_polygon_count(),"signature":var_to_str(signature).sha256_text(),"stats":sector.generation_stats.duplicate()}
		results.append(row)
		print("MODULAR_METRIC ", JSON.stringify(row))
		if DisplayServer.get_name() != "headless" and lap == 0 and not tag.is_empty():
			var player := get_tree().get_first_node_in_group("player") as PlayerController
			var room: ModularRoom = rooms[1]
			player.global_position = room.to_global(Vector3(0,0.3,0))
			player.velocity = Vector3.ZERO
			for i in 70:
				await get_tree().physics_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://doc/modular-"+tag+".png"))
		ExpeditionManager.evacuate()
		for i in 25:
			await get_tree().physics_frame
	if "--compare" in OS.get_cmdline_user_args():
		var baseline: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://doc/modular-before-"+mode+".json"))
		if not baseline is Array or baseline.size() != results.size():
			get_tree().quit(1)
			return
		var actual: Variant = JSON.parse_string(JSON.stringify(results))
		for i in results.size():
			for field in ["signature","stats","nodes","meshes","sockets","connected","nav_polys"]:
				if JSON.stringify(actual[i][field]) != JSON.stringify(baseline[i][field]):
					print("FAIL: baseline mismatch ",field," lap ",i)
					get_tree().quit(1)
					return
		print("PASS: original actual 3D layout, connections, geometry and navmesh metrics")
	if not tag.is_empty():
		var file := FileAccess.open(output,FileAccess.WRITE)
		file.store_string(JSON.stringify(results,"\t"))
	get_tree().quit(0)
