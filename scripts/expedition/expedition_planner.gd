extends RefCounted

const CELL_SIZE := 42.0
const SOCKET_MATCH_TOLERANCE := 0.75
const BIOMES := preload("res://data/biome_catalog_data.tres")
const SOCKET_SCRIPT := "res://scripts/expedition/room_socket.gd"
const ROOM_SCRIPT := "res://scripts/expedition/modular_room.gd"

var _specs := {}
var _rng := RandomNumberGenerator.new()
var _rooms: Array[Dictionary] = []
var _sockets: Array[Dictionary] = []
var _occupied := {}
var _links: Array[Vector2i] = []
var _biome := "DEFAULT"
var _parent := Transform3D.IDENTITY
var _parent_inverse := Transform3D.IDENTITY
var _districts: Array[Vector2i] = []
var _growth_axis := Vector2i.RIGHT
var _unique_faction := ""
var _has_unique := false
var _attempts := 0
var _needs_loop := true

# SceneState is the authored metadata. It allocates no room, wall, marker or collision node.
func spec_for(scene: PackedScene) -> Dictionary:
	if scene == null:
		return {}
	if _specs.has(scene):
		return _specs[scene]
	var state := scene.get_state()
	var transforms := {".": Transform3D.IDENTITY}
	var sockets: Array[Dictionary] = []
	var root := {}
	var has_scope := false
	for i in state.get_node_count():
		var path := str(state.get_node_path(i)).trim_prefix("./")
		var props := {}
		for j in state.get_node_property_count(i):
			props[str(state.get_node_property_name(i,j))] = state.get_node_property_value(i,j)
		if i == 0:
			root = props
			continue
		if path == "Sockets":
			has_scope = true
		var parent_path := path.get_base_dir()
		if parent_path.is_empty():
			parent_path = "."
		var local: Transform3D = props.get("transform",Transform3D.IDENTITY)
		var transformed: Transform3D = transforms.get(parent_path,Transform3D.IDENTITY) * local
		transforms[path] = transformed
		var script: Variant = props.get("script")
		if script is Script and script.resource_path == SOCKET_SCRIPT:
			sockets.append({"path":path,"transform":transformed,"type":int(props.get("socket_type",0))})
	if has_scope:
		sockets = sockets.filter(func(sock): return str(sock.path).begins_with("Sockets/"))
	var root_script: Variant = root.get("script")
	if not root_script is Script or root_script.resource_path != ROOM_SCRIPT or sockets.is_empty() or root.get("transform",Transform3D.IDENTITY) != Transform3D.IDENTITY:
		push_error("Room needs a direct identity ModularRoom root and authored sockets: " + scene.resource_path)
		return {}
	var spec := {"scene":scene,"room_id":str(root.get("room_id","room_generic")),"grid":root.get("grid_size",Vector2i.ONE),"category":int(root.get("category",3)),"allowed":root.get("allowed_biomes",[]),"faction":str(root.get("unique_faction_id","")),"anchor":not root.get("faction_anchor_points",[]).is_empty(),"recruit":not root.get("recruit_hide_points",[]).is_empty(),"sockets":sockets}
	_specs[scene] = spec
	return spec

func generate(entry: PackedScene, standard: Array[PackedScene], unique: Array[PackedScene], biome: String, seed_value: int, base_target_cells: int, size_variance: float, parent_transform := Transform3D.IDENTITY) -> Dictionary:
	var begin := Time.get_ticks_usec()
	_rooms = []
	_sockets = []
	_occupied = {}
	_links = []
	_attempts = 0
	_needs_loop = true
	_has_unique = false
	_unique_faction = ""
	_biome = biome
	_parent = parent_transform
	_parent_inverse = _parent.affine_inverse()
	var ordinary_pool := _filter(standard)
	var unique_pool := _filter(unique)
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	# Geometry uses the floor seed, independently of travel cost or danger.
	var shape := RandomNumberGenerator.new()
	shape.seed = hash([_rng.seed,"districts"])
	var mult := 1.0+shape.randf_range(-1.0,1.0)*size_variance
	var target := maxi(10,roundi(float(base_target_cells)*mult))
	_growth_axis = Vector2i.RIGHT if _rng.randf() < 0.5 else Vector2i.DOWN
	var side := Vector2i(_growth_axis.y,_growth_axis.x)
	var reach := clampi(roundi(sqrt(float(target))*0.65),2,5)
	_districts.clear()
	for sign_axis: int in [-1,1]:
		_districts.append(_growth_axis * (sign_axis * reach) + side * shape.randi_range(-2,2))
	_districts.append(side * (reach if shape.randf()<0.5 else -reach) + _growth_axis * shape.randi_range(-1,1))
	var entry_spec := spec_for(entry)
	if entry_spec.is_empty():
		return {}
	var native := _biome == "GREENHOUSE" and _greenhouse(entry_spec,ordinary_pool,unique_pool,target)
	if not native:
		_grow(entry_spec,ordinary_pool,unique_pool,target)
	var route := _describe_routes()
	var factions := _setup_faction_anchors()
	var recruit := _try_spawn_single_recruit()
	var stats := {"target_cells":target,"district_centers":_districts.duplicate(),"cells_count":_occupied.size(),"route_depth":route.depth,"route_loops":route.loops,"route_branches":route.branches,"rooms_count":_rooms.size(),"scale_multiplier":snappedf(mult,0.01),"unique_faction_hub":_unique_faction,"active_factions":factions,"has_recruit":recruit}
	return {"rooms":_rooms,"sockets":_sockets,"links":_links,"stats":stats,"rng_state":_rng.state,"metrics":{"planner":"rust" if native else "gdscript","planning_usec":Time.get_ticks_usec()-begin,"candidate_attempts":_attempts,"candidate_instances":0,"filter_instances":0}}

func _greenhouse(entry: Dictionary, standard: Array[Dictionary], unique: Array[Dictionary], target: int) -> bool:
	const EXTENSION := "res://native/bin/greenhouse.gdextension"
	if not ClassDB.class_exists("GreenhousePlanner") and FileAccess.file_exists(EXTENSION) and OS.has_feature("windows"):
		GDExtensionManager.load_extension(EXTENSION)
	if not ClassDB.class_exists("GreenhousePlanner"):
		return false
	var specs: Array[Dictionary] = [entry]
	specs.append_array(standard)
	specs.append_array(unique)
	var rotations: Array[Transform3D] = []
	for rot in 4:
		rotations.append(Transform3D(Basis.from_euler(Vector3(0,float(rot)*PI*0.5,0)),Vector3.ZERO))
	var planner: RefCounted = ClassDB.instantiate("GreenhousePlanner")
	var saved_state := _rng.state
	var result: Dictionary = planner.generate(specs,standard.size(),target,_growth_axis == Vector2i.RIGHT,_parent,rotations,_rng)
	if result.is_empty():
		_rng.state = saved_state
		return false
	for room in result.rooms:
		var spec := specs[room.id]
		_register(spec,room.transform,room.rotation,_cells(spec,room.transform))
	for edge: Vector2i in result.links:
		_link(edge.x,edge.y)
	_attempts = result.attempts
	return true

func _grow(entry_spec: Dictionary, ordinary_pool: Array[Dictionary], unique_pool: Array[Dictionary], target: int) -> void:
	_register(entry_spec,Transform3D.IDENTITY,0,_cells(entry_spec,Transform3D.IDENTITY))
	var iterations := 0
	var failed := 0
	while _occupied.size() < target and iterations < 180 and failed < 40:
		iterations += 1
		var open := _open_sockets()
		if open.is_empty():
			break
		var target_socket := _pick_growth(open)
		var candidate := _pick_candidate(ordinary_pool,unique_pool,target-_occupied.size())
		if candidate.is_empty():
			break
		if _attempt(target_socket,candidate,target-_occupied.size()):
			failed = 0
		else:
			failed += 1
	_connect_adjacent()

# Single accepted module for the room preview, using the same metadata and assembler.
func single(scene: PackedScene, rot: int = 0) -> Dictionary:
	_rooms = []
	_sockets = []
	_occupied = {}
	_links = []
	_parent = Transform3D.IDENTITY
	_parent_inverse = Transform3D.IDENTITY
	var spec := spec_for(scene)
	if spec.is_empty():
		return {}
	var transform := Transform3D(Basis.from_euler(Vector3(0,float(rot)*PI*0.5,0)),Vector3.ZERO)
	_register(spec,transform,rot,_cells(spec,transform))
	_rooms[0].meta = {"route_depth":2,"route_role":"passage","route_label":"02"}
	return {"rooms":_rooms,"sockets":_sockets,"links":_links,"metrics":{"planning_usec":0,"candidate_attempts":0,"candidate_instances":0,"filter_instances":0}}

func _filter(pool: Array[PackedScene]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for scene in pool:
		var spec := spec_for(scene)
		if not spec.is_empty() and (spec.allowed.is_empty() or _biome in spec.allowed):
			result.append(spec)
	return result

func _shuffle(items: Array) -> void:
	for i in range(items.size()-1,0,-1):
		var j := _rng.randi_range(0,i)
		var item: Variant = items[i]
		items[i] = items[j]
		items[j] = item

func _pick_candidate(pool: Array[Dictionary], unique: Array[Dictionary], remaining: int) -> Dictionary:
	if remaining >= 4 and not _has_unique and not unique.is_empty():
		if _rooms.size() >= 3 and _rng.randf() < 0.30:
			return unique[_rng.randi_range(0,unique.size()-1)]
	if pool.is_empty():
		return {}
	var ordinary := []
	var large := []
	for spec in pool:
		if spec.grid.x * spec.grid.y >= 4:
			large.append(spec)
		else:
			ordinary.append(spec)
	var has_large := _rooms.any(func(r): return r.spec.grid != Vector2i.ONE)
	var special := _biome in BIOMES.special
	if remaining >= 4 and not large.is_empty() and (ordinary.is_empty() or (special and not has_large and _rooms.size() >= 3) or (not has_large and _rng.randf() < 0.13)):
		return large[_rng.randi_range(0,large.size()-1)]
	if not ordinary.is_empty():
		return ordinary[_rng.randi_range(0,ordinary.size()-1)]
	return pool[_rng.randi_range(0,pool.size()-1)]

func _cells(spec: Dictionary, transform: Transform3D) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for x in spec.grid.x:
		for z in spec.grid.y:
			var center := transform * Vector3(float(x)*CELL_SIZE,0,float(z)*CELL_SIZE)
			result.append(Vector2i(roundi(center.x/CELL_SIZE),roundi(center.z/CELL_SIZE)))
	return result

func _register(spec: Dictionary, transform: Transform3D, rot: int, cells: Array[Vector2i]) -> void:
	var index := _rooms.size()
	var socket_ids: Array[int] = []
	for i in spec.sockets.size():
		var socket: Dictionary = spec.sockets[i]
		var world: Transform3D = _parent * transform * socket.transform
		socket_ids.append(_sockets.size())
		_sockets.append({"room":index,"index":i,"world":world,"type":socket.type,"peer":-1})
	_rooms.append({"spec":spec,"transform":transform,"rotation":rot,"cells":cells,"sockets":socket_ids,"meta":{}})
	for cell in cells:
		_occupied[cell] = index
	if spec.category == ModularRoom.RoomCategory.UNIQUE_FACTION:
		_has_unique = true
		_unique_faction = spec.faction

func _open_sockets() -> Array[int]:
	var result: Array[int] = []
	for i in _sockets.size():
		if _sockets[i].peer == -1:
			result.append(i)
	return result

func _direction(transform: Transform3D) -> Vector3:
	return -transform.basis.z.normalized()

func _pick_growth(sockets: Array[int]) -> int:
	var scores := {}
	var candidates: Array[int] = []
	for index in sockets:
		var socket: Dictionary = _sockets[index]
		var world: Transform3D = socket.world
		var center := _parent_inverse * (world.origin + _direction(world)*CELL_SIZE*0.5)
		var cell := Vector2i(roundi(center.x/CELL_SIZE),roundi(center.z/CELL_SIZE))
		if _occupied.has(cell):
			continue
		var neighbours := 0
		for d in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			if _occupied.has(cell+d):
				neighbours += 1
		# Reach separated groups first, then fill locally. Keep some unbuilt
		# frontage for wings and avoid closing every gap into a solid rectangle.
		var nearest := INF
		var attraction := -INF
		for hub in _districts:
			var distance := Vector2(cell-hub).length()
			nearest = minf(nearest,distance)
			attraction = maxf(attraction, -distance * (0.9 if _occupied.has(hub) else 1.5) + (0.0 if _occupied.has(hub) else 3.5))
		var density := 0.95 if nearest <= 1.6 else -1.15
		# Once there is a possible shortcut, spend the rest of the area on branches.
		if _needs_loop and neighbours>1:
			attraction += 6.0
		var exits := 0
		for id in _rooms[socket.room].sockets:
			if _sockets[id].peer != -1:
				exits += 1
		var junction_cost := 2.2 if exits >= 3 else 0.0
		scores[index] = attraction + density * (neighbours-1) - junction_cost + _rng.randf_range(0.0,3.5)
		candidates.append(index)
	if candidates.is_empty():
		return sockets[_rng.randi_range(0,sockets.size()-1)]
	candidates.sort_custom(func(a:int,b:int): return scores[a]>scores[b])
	return candidates[0]

func _compatible(a: Dictionary, b_type: int, b_world: Transform3D) -> bool:
	if _direction(a.world).dot(_direction(b_world)) > -0.9:
		return false
	return a.type == b_type or (a.type == RoomSocket.SocketType.MAIN_DOOR and b_type == RoomSocket.SocketType.ARCH) or (a.type == RoomSocket.SocketType.ARCH and b_type == RoomSocket.SocketType.MAIN_DOOR)

func _link(a: int,b: int) -> void:
	_sockets[a].peer = b
	_sockets[b].peer = a
	_links.append(Vector2i(a,b))

func _attempt(target: int, spec: Dictionary, remaining: int) -> bool:
	var rotations := [0,1,2,3]
	_shuffle(rotations)
	var target_socket: Dictionary = _sockets[target]
	for rot in rotations:
		_attempts += 1
		var transform := Transform3D(Basis.from_euler(Vector3(0,float(rot)*PI*0.5,0)),Vector3.ZERO)
		var order := range(spec.sockets.size())
		_shuffle(order)
		for i in order:
			var socket: Dictionary = spec.sockets[i]
			var world: Transform3D = _parent * transform * socket.transform
			if not _compatible(target_socket,socket.type,world):
				continue
			var offset: Vector3 = (target_socket.world as Transform3D).origin-world.origin
			transform.origin = _parent_inverse * ((_parent*transform).origin + offset)
			var cells := _cells(spec,transform)
			if cells.size() <= remaining and cells.all(func(cell): return not _occupied.has(cell)):
				var first := _sockets.size()
				_register(spec,transform,rot,cells)
				_link(target,first+i)
				if _needs_loop:
					for id in range(first,_sockets.size()):
						if _sockets[id].peer != -1: continue
						for other in first:
							if _sockets[other].peer != -1: continue
							var endpoint: Transform3D = _sockets[other].world
							if endpoint.origin.distance_to(_sockets[id].world.origin) <= SOCKET_MATCH_TOLERANCE and _compatible(_sockets[id],_sockets[other].type,endpoint):
								_needs_loop = false
								break
						if not _needs_loop: break
				return true
	return false

func _connect_adjacent() -> void:
	var open := _open_sockets()
	var shortcuts := 0
	# Reserve one remote leaf, provided a shortcut elsewhere is available.
	var leaf := -1
	for index in range(_rooms.size()-1,1,-1):
		var links := 0
		for id in _rooms[index].sockets:
			if _sockets[id].peer != -1: links += 1
		if links==1:
			leaf = index
			break
	var fallback := Vector2i(-1,-1)
	for i in open.size():
		var a := open[i]
		if _sockets[a].peer != -1:
			continue
		for j in range(i+1,open.size()):
			var b := open[j]
			if _sockets[b].peer != -1:
				continue
			if (_sockets[a].world as Transform3D).origin.distance_to((_sockets[b].world as Transform3D).origin) > SOCKET_MATCH_TOLERANCE or not _compatible(_sockets[a],_sockets[b].type,_sockets[b].world):
				continue
			if _sockets[a].room==leaf or _sockets[b].room==leaf:
				fallback = Vector2i(a,b)
				continue
			# Keep shortcuts local and leave terminal branches intact.
			if shortcuts >= maxi(1, floori(_rooms.size()/5.0)):
				return
			var chance := 0.35 if _sockets[a].type == RoomSocket.SocketType.BREACH else 0.46
			if shortcuts > 0 and _rng.randf() > chance:
				continue
			shortcuts += 1
			_link(a,b)
			break
	if shortcuts==0 and fallback.x>=0:
		_link(fallback.x,fallback.y)

func _describe_routes() -> Dictionary:
	var depths := {0:0}
	var pending: Array[int] = [0]
	var max_depth := 0
	var edges := 0
	var branches := 0
	while not pending.is_empty():
		var index: int = pending.pop_front()
		var depth: int = depths[index]
		var neighbours: Array[int] = []
		for id in _rooms[index].sockets:
			var peer: int = _sockets[id].peer
			if peer == -1:
				continue
			var other: int = _sockets[peer].room
			edges += 1
			if not neighbours.has(other):
				neighbours.append(other)
			if not depths.has(other):
				depths[other] = depth+1
				pending.append(other)
		max_depth = maxi(max_depth,depth)
		var role := "passage"
		if depth <= 1:
			role = "arrival"
		elif neighbours.size() == 1:
			role = "branch"
			branches += 1
		elif neighbours.size() >= 3:
			role = "junction"
		var cell: Vector2i = _rooms[index].cells[0]
		var district := 0
		for i in range(1,_districts.size()):
			if cell.distance_squared_to(_districts[i]) < cell.distance_squared_to(_districts[district]):
				district = i
		_rooms[index].meta = {"district":district,"route_depth":depth,"route_role":role,"route_label":"%02d"%(index+1)}
	return {"depth":max_depth,"loops":edges/2-depths.size()+1,"branches":branches}

func _center(index: int) -> Vector2:
	var sum := Vector2.ZERO
	for cell in _rooms[index].cells:
		sum += Vector2(cell)
	return sum / float(_rooms[index].cells.size())

func _setup_faction_anchors() -> Array[String]:
	var active: Array[String] = ["player"]
	if _unique_faction != "" and not active.has(_unique_faction):
		active.append(_unique_faction)
	var hostile: Array[String] = ["mutants","shatuny","betonvorot","witnesses"]
	var quiet := _biome in BIOMES.quiet
	if _biome == "QUIET_DEN":
		active.append("skvoznyaki")
	elif _biome == "SANTEKH_BIOME":
		active.append("santekh")
	var neutral: Array[String] = ["liquidators","skvoznyaki","santekh"]
	_shuffle(hostile)
	_shuffle(neutral)
	var has_hostile := active.any(func(f): return hostile.has(f))
	if not has_hostile and (not quiet or _rng.randf() < 0.22):
		active.append(hostile.pop_back())
	var extra_count := _rng.randi_range(1,2)
	var combined: Array[String] = neutral.duplicate() if quiet else hostile+neutral
	_shuffle(combined)
	for i in extra_count:
		if combined.is_empty() or active.size() >= 5:
			break
		var next: String = combined.pop_back()
		if not active.has(next):
			active.append(next)
	var candidates: Array[int] = []
	for i in _rooms.size():
		if _rooms[i].spec.category != ModularRoom.RoomCategory.ENTRY_LIFT and _rooms[i].spec.anchor:
			candidates.append(i)
	candidates.sort_custom(func(a:int,b:int): return _center(a).length_squared()>_center(b).length_squared())
	var index := 0
	for faction in active:
		if faction == "player":
			continue
		if index >= candidates.size():
			break
		var target := candidates[index]
		if faction == _unique_faction:
			for r in candidates:
				if _rooms[r].spec.category == ModularRoom.RoomCategory.UNIQUE_FACTION:
					target = r
					break
		_rooms[target].meta.assigned_faction_anchor = faction
		index += 1
	return active

func _try_spawn_single_recruit() -> bool:
	var chance := float(BIOMES.recruit_chances.get(_biome,BIOMES.recruit_chances.DEFAULT))
	if _rng.randf() > chance:
		return false
	var candidates: Array[int] = []
	for i in _rooms.size():
		var r := _rooms[i]
		if r.spec.category != ModularRoom.RoomCategory.ENTRY_LIFT and r.spec.recruit and not r.meta.has("assigned_faction_anchor"):
			candidates.append(i)
	if candidates.is_empty():
		return false
	_rooms[candidates[_rng.randi_range(0,candidates.size()-1)]].meta.spawn_hidden_recruit = true
	return true
