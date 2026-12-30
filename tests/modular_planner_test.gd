extends Node
const PLAN := preload("res://scripts/expedition/expedition_planner.gd")
const CFG := preload("res://data/default_expedition_config.tres")
const BIOMES := preload("res://data/biome_catalog_data.tres")

class ReferencePlanner extends PLAN:
	func _greenhouse(_entry: Dictionary, _standard: Array[Dictionary], _unique: Array[Dictionary], _target: int) -> bool:
		return false

var failures := 0
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ",label)
func signature(p: Dictionary) -> String:
	var rows := []
	for r in p.rooms:
		rows.append([r.spec.room_id,r.transform,r.rotation,r.cells,r.meta])
	return var_to_str([rows,p.links,p.stats,p.rng_state]).sha256_text()
func _ready() -> void:
	var planner := PLAN.new()
	var reference := ReferencePlanner.new()
	var entry := load(CFG.entry_room_path) as PackedScene
	var standard: Array[PackedScene] = []
	var unique: Array[PackedScene] = []
	for path in CFG.standard_room_paths:
		standard.append(load(path) as PackedScene)
	for path in CFG.unique_room_paths:
		unique.append(load(path) as PackedScene)
	if "--verify-scenes" in OS.get_cmdline_user_args():
		# One separate comparison of metadata against authored nodes, never used by planning.
		for scene in [entry] + standard + unique:
			var spec: Dictionary = planner.spec_for(scene)
			var actual := (scene as PackedScene).instantiate() as ModularRoom
			check(spec.room_id == actual.room_id and spec.grid == actual.grid_size and spec.category == actual.category,"metadata root")
			check(spec.anchor == not actual.faction_anchor_points.is_empty() and spec.recruit == not actual.recruit_hide_points.is_empty(),"marker metadata")
			var sockets := actual.get_sockets()
			check(sockets.size() == spec.sockets.size(),"socket count")
			for i in sockets.size():
				check(str(actual.get_path_to(sockets[i])).trim_prefix("./") == str(spec.sockets[i].path).trim_prefix("./") and sockets[i].socket_type == spec.sockets[i].type,"socket order/type %s vs %s (%d/%d)" % [actual.get_path_to(sockets[i]),spec.sockets[i].path,sockets[i].socket_type,spec.sockets[i].type])
				var relative := sockets[i].transform
				var ancestor := sockets[i].get_parent() as Node3D
				while ancestor != actual:
					relative = ancestor.transform * relative
					ancestor = ancestor.get_parent() as Node3D
				check(relative.is_equal_approx(spec.sockets[i].transform),"authored socket transform")
			actual.free()
	var node_count := get_tree().get_node_count()
	var start := Time.get_ticks_usec()
	var plans := 0
	var rooms := 0
	var sockets := 0
	var attempts := 0
	var counts := {}
	var worst_usec := 0
	var total_usec := 0
	for biome in BIOMES.ordinary + BIOMES.special + ["DEFAULT"]:
		for n in 50:
			var seed_value := 54000+n
			var offset := Transform3D(Basis.IDENTITY,Vector3(2000,0,2000))
			var p: Dictionary = planner.generate(entry,standard,unique,biome,seed_value,CFG.base_target_cells,CFG.size_variance,offset)
			var q: Dictionary = planner.generate(entry,standard,unique,biome,seed_value,CFG.base_target_cells,CFG.size_variance,offset)
			if p.is_empty() or q.is_empty():
				check(false,"empty plan %s %d"%[biome,seed_value])
				continue
			check(signature(p) == signature(q),"determinism %s %d"%[biome,seed_value])
			if biome=="GREENHOUSE" and p.metrics.planner=="rust":
				var previous := reference.generate(entry,standard,unique,biome,seed_value,CFG.base_target_cells,CFG.size_variance,offset)
				check(signature(p)==signature(previous) and p.sockets==previous.sockets,"Rust/GDScript parity %d"%seed_value)
			var occupied := {}
			var neighbours := []
			for i in p.rooms.size():
				neighbours.append([])
				for cell in p.rooms[i].cells:
					check(not occupied.has(cell),"intersection %s %d"%[biome,seed_value])
					occupied[cell] = true
			for edge: Vector2i in p.links:
				var a: Dictionary = p.sockets[edge.x]
				var b: Dictionary = p.sockets[edge.y]
				check(a.peer == edge.y and b.peer == edge.x,"reciprocal sockets")
				check((a.world as Transform3D).origin.distance_to((b.world as Transform3D).origin) <= 0.75,"socket distance")
				check((a.world as Transform3D).basis.z.normalized().dot((b.world as Transform3D).basis.z.normalized()) < -0.9,"opposite sockets")
				neighbours[a.room].append(b.room)
				neighbours[b.room].append(a.room)
			var reached := {0:true}
			var queue := [0]
			while not queue.is_empty():
				for peer in neighbours[queue.pop_front()]:
					if not reached.has(peer):
						reached[peer] = true
						queue.append(peer)
			check(reached.size() == p.rooms.size(),"all rooms reachable")
			check(occupied.size() == p.stats.cells_count and occupied.size() >= 21 and occupied.size() <= 35,"grid size/coverage")
			check(p.metrics.candidate_instances == 0 and p.metrics.filter_instances == 0,"no candidate nodes")
			counts[biome] = int(counts.get(biome,0))+1
			plans += 1
			rooms += p.rooms.size()
			sockets += p.sockets.size()
			attempts += p.metrics.candidate_attempts
			total_usec += p.metrics.planning_usec
			worst_usec = maxi(worst_usec,p.metrics.planning_usec)
	check(get_tree().get_node_count() == node_count,"pure plans leave node count unchanged")
	var result := {"plans":plans,"replays":plans,"rooms":rooms,"sockets":sockets,"attempts":attempts,"mean_plan_ms":float(total_usec)/plans/1000.0,"max_plan_ms":worst_usec/1000.0,"wall_ms":(Time.get_ticks_usec()-start)/1000.0,"nodes_before":node_count,"nodes_after":get_tree().get_node_count(),"biomes":counts,"failures":failures}
	print("PLANNER_RESULT ",JSON.stringify(result))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--record="):
			var path := "res://doc/"+arg.trim_prefix("--record=").get_file()
			if FileAccess.file_exists(path):
				check(false,"refuse to overwrite evidence")
			else:
				var file := FileAccess.open(path,FileAccess.WRITE)
				file.store_string(JSON.stringify(result,"\t"))
	get_tree().quit(1 if failures else 0)
