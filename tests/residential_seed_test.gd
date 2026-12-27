extends Node

const LAYOUT := preload("res://scripts/expedition/residential_layout.gd")

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var signatures := {}
	var decor_signatures: Array[int] = []
	var distribution := {}
	var routes := {}
	var failures := 0
	for value in range(200):
		var rng := RandomNumberGenerator.new()
		rng.seed = value
		var room := ModularRoom.new()
		var slab := CSGBox3D.new()
		slab.name = "Floor"
		room.add_child(slab)
		room.set_meta("route_label","01")
		add_child(room)
		LAYOUT.new().build(room,room,rng,{})
		var n := int(room.get_meta("flat_count"))
		var targets: Array = room.get_meta("walk_targets")
		var variants := []
		for flat in get_tree().get_nodes_in_group("expedition_flats"):
			var route: String = flat.get_meta("route")
			routes[route] = int(routes.get(route,0)) + 1
			variants.append(route)
			if route in ["linked","sealed"] and flat.position.x < 8:
				print("FAIL: missing neighboring apartment ",value)
				failures += 1
		var decor: Array[String] = []
		for detail: Node3D in get_tree().get_nodes_in_group("room_dressing"):
			decor.append("%s:%s:%s" % [detail.get_meta("decor_key"),room.to_local(detail.global_position).snapped(Vector3.ONE*0.001),snappedf(detail.rotation.y,0.001)])
		decor.sort()
		if decor.is_empty():
			failures += 1
		decor_signatures.append(hash(decor))
		var signature := hash([targets,variants])
		if n < 4 or n > 6 or targets.size() != 4 + 6*n + (8-n) or signatures.has(signature):
			print("FAIL: seed ",value," flats ",n," targets ",targets.size())
			failures += 1
		signatures[signature] = value
		distribution[n] = int(distribution.get(n,0)) + 1
		room.free()
		if value % 10 == 0:
			await get_tree().process_frame
	if routes.size() != 5:
		failures += 1
	print("DRESSING DIGEST: ",hash(decor_signatures))
	print("ROUTES: ",routes)
	print("SEEDS: ",signatures.size()," distinct, ",distribution," digest ",hash(signatures.keys())," failures ",failures)
	get_tree().quit(failures)

