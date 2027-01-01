extends Node

const PLAN := preload("res://scripts/expedition/apartment_plan.gd")
const CATALOG := preload("res://scripts/expedition/apartment_catalog.gd")
const LAYOUT := preload("res://scripts/expedition/residential_layout.gd")
const FURNISH := preload("res://scripts/expedition/apartment_furnishing.gd")
const ITEMS := preload("res://scripts/expedition/household_item.gd")
const PART := preload("res://scripts/expedition/interior_parts.gd")
const STEP := 0.45
var failures := 0
var capsule := CapsuleShape3D.new()

func _ready() -> void:
	capsule.radius = 0.31
	capsule.height = 1.8
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)

static func stage(parent: Node, compiled: Dictionary, width: float, seed_value: int = 41) -> ModularRoom:
	var room := ModularRoom.new()
	parent.add_child(room)
	room.set_meta("sight_rooms", [])
	room.set_meta("lamp_anchors", [])
	var layout := LAYOUT.new()
	layout.room = room
	layout.rng = RandomNumberGenerator.new()
	layout.rng.seed = seed_value
	layout.memory = {}
	layout.serial = "test"
	var flat := Node3D.new()
	flat.name = "Flat"
	flat.set_meta("wear", 1)
	flat.set_meta("address", "test")
	flat.set_meta("trace_event", 0)
	room.add_child(flat)
	PART.solid(room, Vector3(width/2, -0.2, 3.25), Vector3(width, 0.4, 13.5))
	PART.wall(room, Vector3(width, 1.25, 5), Vector3(0.15, 2.5, 10))
	PART.wall(room, Vector3(width/2, 1.25, 10), Vector3(width, 2.5, 0.15))
	layout._build_plan(flat, width, compiled, "test", 0, 1)
	return room

func _reachable(portals: Array, start: String, blocked: String = "") -> Array:
	var seen := [start]
	var i := 0
	while i < seen.size():
		for portal in portals:
			var a: String = portal[0]
			var b: String = portal[1]
			if a == "" or b == "" or a == blocked or b == blocked:
				continue
			if a == seen[i] and b not in seen:
				seen.append(b)
			elif b == seen[i] and a not in seen:
				seen.append(a)
		i += 1
	return seen

func _geometry(compiled: Dictionary, width: float, label: String) -> void:
	var floors: Dictionary = compiled.floors
	var bounds := Rect2(0, 0, width, 10)
	var area := 0.0
	var keys := floors.keys()
	for i in keys.size():
		var a: Rect2 = floors[keys[i]]
		area += a.get_area()
		check(bounds.grow(0.001).encloses(a) and a.has_area(), label + " bounds")
		for j in range(i+1, keys.size()):
			var b: Rect2 = floors[keys[j]]
			check(a.intersection(b).get_area() < 0.0001, label + " overlap")
			# Every shared edge is covered exactly once by wall or doorway.
			for vertical in [true, false]:
				var axis := 1 if vertical else 0
				var normal := 1-axis
				var line: float
				if is_equal_approx(a.end[normal], b.position[normal]):
					line = a.end[normal]
				elif is_equal_approx(b.end[normal], a.position[normal]):
					line = b.end[normal]
				else:
					continue
				var lo := maxf(a.position[axis], b.position[axis])
				var hi := minf(a.end[axis], b.end[axis])
				if hi-lo < 0.001:
					continue
				var pair := [keys[i],keys[j]]
				var reverse := [keys[j],keys[i]]
				var open: Array = compiled.plan.get("open", [])
				var is_open: bool = pair in open or reverse in open
				var steps := maxi(1, ceili((hi-lo)/0.08))
				for step in steps:
					var v := lerpf(lo,hi,(step+0.5)/steps)
					var cover := 0
					for wall in compiled.walls:
						if wall[0] == vertical and is_equal_approx(wall[1],line) and v > wall[2] and v < wall[3]:
							cover += 1
					if not is_open:
						for portal in compiled.portals:
							if [portal[0],portal[1]] not in [pair,reverse]:
								continue
							var point: Vector2 = portal[2]
							if absf(point[axis]-v) < float(portal[4]):
								cover += 1
					check(cover == (0 if is_open else 1), label + " seam")
	check(is_equal_approx(area,bounds.get_area()), label + " area")
	check(_reachable(compiled.portals,compiled.plan.entry).size()==floors.size(), label + " connected")
	if compiled.plan.id == "book":
		check("bed" not in _reachable(compiled.portals,compiled.plan.entry,"living"), label + " book bedroom via living")
	var walls: Array = compiled.walls
	for i in walls.size():
		var a: Array = walls[i]
		check(float(a[3])-float(a[2]) > 0.001, label + " empty wall")
		for j in range(i+1,walls.size()):
			var b: Array = walls[j]
			if a[0]==b[0] and is_equal_approx(a[1],b[1]):
				check(minf(a[3],b[3])-maxf(a[2],b[2]) < 0.001,label + " duplicate wall")

func _point(cell: Vector2i, entry: float) -> Vector2:
	return Vector2(entry + cell.x*STEP, 0.65 + cell.y*STEP)

func _query(at: Vector2) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.transform = Transform3D(Basis.IDENTITY, Vector3(at.x,0.94,at.y))
	q.collision_mask = PhysicsManager.WORLD_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
	q.collide_with_areas = false
	return q

func _physical(room: ModularRoom, compiled: Dictionary, width: float, label: String) -> void:
	var space := room.get_world_3d().direct_space_state
	var entry: float = compiled.entry
	var valid := {}
	var min_x := ceili((0.35-entry)/STEP)
	var max_x := floori((width-0.35-entry)/STEP)
	for x in range(min_x,max_x+1):
		for z in range(21):
			var cell := Vector2i(x,z)
			if space.intersect_shape(_query(_point(cell,entry)),1).is_empty():
				valid[cell] = true
	var start := Vector2i.ZERO
	check(valid.has(start),label + " entrance clear")
	if not valid.has(start):
		return
	var prev := {start:start}
	var pending: Array[Vector2i] = [start]
	var farthest := start
	var i := 0
	while i < pending.size():
		var cell := pending[i]
		farthest = cell
		for dir in [Vector2i.RIGHT,Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN]:
			var next: Vector2i = cell+dir
			if not valid.has(next) or prev.has(next):
				continue
			var at := _point(cell,entry)
			var to := _point(next,entry)
			var q := _query(at)
			q.motion = Vector3(to.x-at.x,0,to.y-at.y)
			if space.cast_motion(q)[0] < 0.999:
				continue
			prev[next] = cell
			pending.append(next)
		i += 1
	for key in compiled.floors:
		var rect: Rect2 = compiled.floors[key]
		var reached := false
		for cell in pending:
			if rect.grow(-0.35).has_point(_point(cell,entry)):
				reached = true
				break
		check(reached,label + " inaccessible " + str(key))
	var path: Array[Vector2] = []
	var at := farthest
	while at != start:
		path.push_front(_point(at,entry))
		at = prev[at]
	path.push_front(_point(start,entry))
	if path.size() < 7:
		check(false,label + " squad path too short")
		return
	var actors: Array[CharacterBody3D] = []
	for j in 3:
		var actor := CharacterBody3D.new()
		actor.collision_layer = PhysicsManager.CHARACTER_LAYER
		actor.collision_mask = PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
		var shape := CollisionShape3D.new()
		shape.shape = capsule
		shape.position.y = 0.9
		actor.add_child(shape)
		room.add_child(actor)
		actor.position = Vector3(entry,0.04,-0.8-j*0.9)
		actors.append(actor)
	await get_tree().physics_frame
	var targets: Array[Vector2] = []
	var index := path.size()-1
	for actor in actors:
		while index > 0 and targets.any(func(p: Vector2): return p.distance_to(path[index]) < 1.05):
			index -= 1
		if index <= 0:
			check(false,label + " no squad spacing")
			break
		for k in range(index+1):
			var point := path[k]
			var delta := Vector3(point.x-actor.position.x,0,point.y-actor.position.z)
			var hit := actor.move_and_collide(delta)
			if hit != null:
				check(false,label + " squad collision at " + str(k))
				print("SQUAD HIT ",label," member=",actors.find(actor)," collider=",hit.get_collider()," normal=",hit.get_normal()," position=",actor.position)
				break
		targets.append(path[index])
		index -= 1
		await get_tree().physics_frame
		await get_tree().physics_frame
	for actor in actors:
		actor.queue_free()

func _distribution() -> void:
	var found := {}
	var changed := 0
	var total := 0
	for width in [8.64,17.8]:
		for value in 12000:
			var memory := {}
			var result := PLAN.choose(width,value,"flat",memory)
			if result.is_empty():
				check(false,"empty choice %s/%s" % [width,value])
				continue
			var id: String = result.plan.id
			if not found.has(id):
				found[id] = {"count":0,"first_seed":value}
			found[id].count += 1
			changed += int(result.altered)
			total += 1
			if value < 10:
				var again := PLAN.choose(width,value+99999,"flat",memory)
				check(again == result,"revisit plan %s/%s" % [width,value])
				var first := FURNISH.arrange(result,width,"flat",value,memory)
				var revisit := FURNISH.arrange(again,width,"flat",value+99999,memory)
				check(first == revisit,"revisit furniture %s/%s" % [width,value])
	check(found.size()==CATALOG.PLANS.size(),"all IDs sampled")
	check(total==24000 and float(changed)/maxi(1,total)<=0.10,"alterations <= 10%")
	print("DISTRIBUTION ",found," altered=",changed,"/",total)

func _invalid() -> void:
	var base: Dictionary = CATALOG.PLANS[0]
	var bad := base.duplicate(true)
	bad.rooms.hall[2] = 0
	check(PLAN.compile_plan(bad,8.64,false,false).is_empty(),"reject overlap")
	bad = base.duplicate(true)
	bad.rooms.living[5] = 99
	check(PLAN.compile_plan(bad,8.64,false,false).is_empty(),"reject gap")
	bad = base.duplicate(true)
	bad.rooms.bath[2] = -1
	check(PLAN.compile_plan(bad,8.64,false,false).is_empty(),"reject outside")
	bad = base.duplicate(true)
	bad.doors.remove_at(0)
	check(PLAN.compile_plan(bad,8.64,false,false).is_empty(),"reject disconnected")
	bad = base.duplicate(true)
	bad.doors.append(["missing","hall",50])
	check(PLAN.compile_plan(bad,8.64,false,false).is_empty(),"reject orphan door")

func _run() -> void:
	_invalid()
	for plan: Dictionary in CATALOG.PLANS:
		var before := failures
		var widths: Array = [8.64,9.16] if plan["size"]=="compact" else [17.8]
		var cases := 0
		for width: float in widths:
			for flip in [false,true]:
				for altered in [false,true]:
					var label := "%s/%s/flip=%s/altered=%s" % [plan.id,width,flip,altered]
					var compiled := PLAN.compile_plan(plan,width,flip,altered)
					check(not compiled.is_empty(),label+" compile")
					if compiled.is_empty():
						continue
					check(bool(compiled.altered)==altered,label+" actual widening")
					_geometry(compiled,width,label)
					var memory := {}
					var props := FURNISH.arrange(compiled,width,"test",41,memory)
					check(props.size()>=plan.props.size(),label+" all furniture")
					if props.size()<plan.props.size():
						print("FURNISH ",label," placed=",props," expected=",plan.props)
					var keys := {}
					for prop in props:
						if not ITEMS.SIZES.has(prop[0]):
							continue
						var key: String = prop[4]
						check(not key.is_empty() and not keys.has(key),label+" unique item "+key)
						keys[key] = true
						var history := {"furniture":{"test/"+key:{"taken":true}}}
						check(ITEMS.make(null,prop[0],Vector3.ZERO,"test/"+key,history,1)==null,label+" taken item stays gone")
					var room := stage(self,compiled,width)
					await get_tree().physics_frame
					await get_tree().physics_frame
					await _physical(room,compiled,width,label)
					room.free()
					await get_tree().physics_frame
					cases += 1
		print(("PASS " if failures==before else "FAIL ")+str(plan.id)," cases=",cases," errors=",failures-before)
	_distribution()
	print("APARTMENT CATALOG failures=",failures)
	get_tree().quit(1 if failures else 0)
