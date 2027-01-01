extends Node

const INNER := preload("res://scripts/expedition/inner_rooms.gd")
const WORK := preload("res://scripts/expedition/worksite_layout.gd")
const GREENHOUSE := preload("res://scripts/expedition/greenhouse_layout.gd")
const PLAN := preload("res://scripts/expedition/worksite_plan.gd")
const LIB := preload("res://scripts/expedition/worksite_variants.gd")
const ROOM := preload("res://scenes/expedition/rooms/room_template_1x1.tscn")
const CONTEXT := {
	"sort":["storage","LIFT_SHAFT_BIOME"],"dispatch":["gallery","SANTEKH_BIOME"],
	"clinic":["ruins","CONTAMINATED"],"repair":["workshop","BETONVOROT_BIOME"],
	"beds":["ruins","QUIET_DEN"],"sew":["workshop","SANTEKH_BIOME"],
	"canteen":["gallery","QUIET_DEN"],"valves":["service","SANTEKH_BIOME"],
	"guard":["ruins","BETONVOROT_BIOME"],"filter":["mold","GREENHOUSE"],
	"cast":["service","BETONVOROT_BIOME"],"freeze":["cold","FROST_CONDENSER_BIOME"],
	"seed":["gallery","GREENHOUSE"],
}
var failures := 0
var capsule := CapsuleShape3D.new()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ",label)

func _ready() -> void:
	capsule.radius = 0.31
	capsule.height = 1.8
	call_deferred("_run")

static func stage(parent: Node, activity: String, seed_value: int, turn := 0, memory: Dictionary = {}, context_override: Array = []) -> Dictionary:
	var ctx: Array = CONTEXT[activity] if context_override.is_empty() else context_override
	var room: ModularRoom = ROOM.instantiate()
	parent.add_child(room)
	room.rotation.y = turn*PI/2
	room.set_meta("floor_biome",ctx[1])
	room.set_meta("room_style",ctx[0])
	room.set_meta("sight_rooms",[])
	room.set_meta("lamp_anchors",[])
	var interior := Node3D.new()
	interior.name = "FunctionalInterior"
	room.add_child(interior)
	var random := RandomNumberGenerator.new()
	random.seed = seed_value
	var work = GREENHOUSE.new(room) if ctx[1]=="GREENHOUSE" else WORK.new()
	var inner := INNER.new()
	if ctx[1]=="GREENHOUSE":
		inner.wet_tile = work.wing_tile()
	inner.build(room,interior,random,ctx[0],"wall_shared_concrete_panel",[activity])
	work.populate(room,interior,ctx[0],seed_value,activity+"/test",memory,false)
	return {"room":room,"work":work,"memory":memory}

func query(room: ModularRoom, point: Vector2) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.transform = Transform3D(Basis.IDENTITY,room.to_global(Vector3(point.x,0.94,point.y)))
	q.collision_mask = PhysicsManager.WORLD_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
	q.collide_with_areas = false
	return q

func can_walk(room: ModularRoom, a: Vector2, b: Vector2) -> bool:
	var q := query(room,a)
	q.motion = room.global_basis*Vector3(b.x-a.x,0,b.y-a.y)
	return room.get_world_3d().direct_space_state.cast_motion(q)[0]>=0.999

# Flood the real collider space with the standing player capsule, not a drawn grid.
func physical(room: ModularRoom, label: String) -> Dictionary:
	var space := room.get_world_3d().direct_space_state
	var valid := {}
	for x in range(-20,21):
		for z in range(-20,21):
			var cell := Vector2i(x,z)
			if space.intersect_shape(query(room,Vector2(cell)),1).is_empty():
				valid[cell] = true
	var origin := Vector2i.ZERO
	check(valid.has(origin),label+" center blocked")
	if not valid.has(origin):
		return {}
	var queue: Array[Vector2i] = [origin]
	var reached := {origin:true}
	var previous := {origin:origin}
	var farthest := origin
	var cursor := 0
	while cursor<queue.size():
		var cell := queue[cursor]
		cursor += 1
		for direction: Vector2i in [Vector2i.RIGHT,Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN]:
			var next := cell+direction
			if valid.has(next) and not reached.has(next) and can_walk(room,Vector2(cell),Vector2(next)):
				reached[next] = true
				previous[next] = cell
				if Vector2(next).length_squared()>Vector2(farthest).length_squared():
					farthest = next
				queue.append(next)
	await squad(room,previous,farthest,label)
	for target: Vector3 in room.get_meta("inner_targets",[]):
		var point := Vector2(target.x,target.z)
		var found := false
		for cell in queue:
			var at := Vector2(cell)
			if at.distance_to(point)<=1.5 and space.intersect_shape(query(room,point),1).is_empty() and can_walk(room,at,point):
				found = true
				break
		check(found,label+" door approach "+str(point))
	var interactions := {}
	for group: String in ["shift_logs","field_supplies"]:
		for item: Node3D in get_tree().get_nodes_in_group(group):
			if not room.is_ancestor_of(item):
				continue
			var local := room.to_local(item.global_position)
			var point := Vector2(local.x,local.z)
			var found := false
			for cell in queue:
				if Vector2(cell).distance_to(point)>1.45:
					continue
				var sight_origin := room.to_global(Vector3(cell.x,0.9,cell.y))
				var ray := PhysicsRayQueryParameters3D.create(sight_origin,item.global_position+Vector3.UP*0.25,PhysicsManager.WORLD_LAYER)
				if space.intersect_ray(ray).is_empty():
					found = true
					if not interactions.has(group):
						interactions[group] = {"item":item,"at":room.to_global(Vector3(cell.x,0.04,cell.y))}
					break
			check(found,label+" inaccessible "+group+" "+str(point))
	return interactions

func use_interactions(room: ModularRoom, choices: Dictionary, memory: Dictionary, label: String) -> Array:
	check(choices.has("shift_logs") and choices.has("field_supplies"),label+" missing interactions")
	if not choices.has("shift_logs") or not choices.has("field_supplies"):
		return ["",""]
	var log: Node3D = choices.shift_logs.item
	var supply: Node3D = choices.field_supplies.item
	var keys: Array = [log.get("key"),supply.get("key")]
	var actor := Node3D.new()
	room.add_child(actor)
	var active := ExpeditionManager.is_expedition_active
	var cargo := ExpeditionManager.carried_supplies.duplicate()
	var resources := EconomyManager._resources.duplicate()
	ExpeditionManager.is_expedition_active = true
	actor.global_position = choices.shift_logs.at
	log.call("interact",actor)
	actor.global_position = choices.field_supplies.at
	supply.call("interact",actor)
	check(memory.shift_logs.has(keys[0]) and memory.small_finds.has(keys[1]),label+" interaction did not persist")
	check(supply.is_queued_for_deletion(),label+" supply not collected")
	ExpeditionManager.is_expedition_active = active
	ExpeditionManager.carried_supplies = cargo
	EconomyManager._resources = resources
	actor.free()
	return keys

func overlaps(room: ModularRoom, label: String) -> void:
	var interior := room.get_node("FunctionalInterior")
	var walls: Array[AABB] = []
	var sites: Array[Dictionary] = []
	var inv := room.global_transform.affine_inverse()
	for node: Node3D in interior.get_children():
		var is_site := node.is_in_group("room_equipment") or node.is_in_group("raid_worksites")
		for shape: CollisionShape3D in node.find_children("*","CollisionShape3D",true,false):
			if shape.disabled or not shape.shape is BoxShape3D or not shape.get_parent() is StaticBody3D:
				continue
			var size: Vector3 = (shape.shape as BoxShape3D).size
			var box: AABB = (inv*shape.global_transform)*AABB(-size/2,size)
			if is_site:
				for other: Dictionary in sites:
					if other.site!=node:
						check(box.grow(-0.035).intersection(other.box.grow(-0.035)).get_volume()<0.001,label+" overlapping equipment")
				sites.append({"site":node,"box":box})
			elif is_equal_approx(size.y,2.5):
				walls.append(box)
	for entry: Dictionary in sites:
		for wall: AABB in walls:
			check(entry.box.grow(-0.035).intersection(wall.grow(-0.035)).get_volume()<0.001,label+" equipment inside wall")

func inspect(stage_data: Dictionary, label: String, baseline: bool) -> Dictionary:
	var room: ModularRoom = stage_data.room
	var work = stage_data.work
	var counts := {"bays":0,"fixtures":0,"zones":0,"patterns":{},"layouts":{}}
	check(room.get_meta("sight_rooms").size()>=room.get_meta("inner_zones").size(),label+" missing wall visibility bounds")
	for shape: CollisionShape3D in room.get_node("FunctionalInterior").find_children("*","CollisionShape3D",true,false):
		if shape.shape is BoxShape3D and is_equal_approx((shape.shape as BoxShape3D).size.y,2.5):
			check(not shape.get_parent().find_children("*","MeshInstance3D",true,false).is_empty(),label+" invisible wall")
	for zone: Dictionary in room.get_meta("inner_zones",[]):
		counts.zones += 1
		var profile: Dictionary = zone.profile
		counts.patterns[profile.pattern] = true
		counts.layouts[profile.layout] = true
	for node: Node3D in room.get_node("FunctionalInterior").get_children():
		if node.is_in_group("passage_furniture"):
			continue
		if node.is_in_group("raid_worksites"):
			counts.bays += 1
		elif node.is_in_group("room_equipment"):
			counts.fixtures += 1
		else:
			continue
		var anchor = node.get_meta("wall_anchor") if node.has_meta("wall_anchor") else null
		if anchor is Vector2:
			var pos := Vector2(node.position.x,node.position.z)
			var forward := Vector2(node.basis.z.x,node.basis.z.z)
			check((pos-anchor).dot(forward)>0,label+" reversed wall unit")
		var area: Dictionary = work._area_at(Vector2(node.position.x,node.position.z))
		if not area.is_empty():
			check(node.get_meta("activity")==area.kind,label+" mixed equipment")
			if node.name.begins_with("Row_"):
				var span: Vector2 = area.end-area.start
				var normal := Vector2.DOWN if span.x>=span.y else Vector2.RIGHT
				var local: Vector2 = Vector2(node.position.x,node.position.z)*area.side
				var front: Vector2 = Vector2(node.basis.z.x,node.basis.z.z)*area.side
				var sign_front := 1.0 if area.pattern=="rows" or (local-(area.start+area.end)*0.5).dot(normal)<=0 else -1.0
				check(front.dot(normal)*sign_front>0.98,label+" reversed equipment")
		elif not baseline:
			check(false,label+" equipment outside worksite")
	return counts

func signature(room: ModularRoom) -> String:
	var parts: Array[String] = []
	for node: Node3D in room.get_node("FunctionalInterior").get_children():
		if node.is_in_group("room_equipment") or node.is_in_group("raid_worksites"):
			parts.append(str(node.position.snapped(Vector3.ONE*0.01))+str(node.rotation.y)+str(node.get_meta("activity","")))
	parts.sort()
	return str(parts)

func library() -> void:
	var layouts := {}
	var patterns := {}
	var ids := {}
	check(LIB.PROFILES.size()==INNER.PURPOSES.size(),"activity count")
	for activity: String in INNER.PURPOSES:
		var options: Array = LIB.PROFILES.get(activity,[])
		check(options.size()>=2 and options.size()<=4,activity+" option count")
		for option: Dictionary in options:
			var key := activity+"/"+str(option.id)
			check(not ids.has(key),key+" duplicate")
			ids[key] = true
			check(option.weight>0 and option.layout in ["open","through","pair","passage"] and option.shape in ["plain","notch"],key+" layout")
			check(INNER.PURPOSES.has(option.annex) and option.pattern in ["rows","banks","perimeter"] and option.annex_pattern in ["rows","banks","perimeter"],key+" equipment")
			check(option.spacing>=18 and option.spacing<=30,key+" spacing")
			layouts[option.layout] = true
			patterns[option.pattern] = true
	check(layouts.size()==4 and patterns.size()==3,"layout and arrangement coverage")
	for activity: String in INNER.PURPOSES:
		for style: String in ["gallery","atrium","storage","workshop","service","ruins","mold","cold"]:
			for biome: String in ["","BETONVOROT_BIOME","SANTEKH_BIOME","GREENHOUSE","QUIET_DEN","CONTAMINATED","FROST_CONDENSER_BIOME","LIFT_SHAFT_BIOME"]:
				for corner in [0,1,2,3]:
					for seed_value in 12:
						var profile := PLAN.select_profile(seed_value,corner,activity,style,biome,INNER.PURPOSES)
						check(profile.has("id") and INNER.PURPOSES.has(profile.annex),activity+" fallback")
						check(profile.layout!="passage" or corner<2,activity+" illegal passage")
						check(style in profile.get("styles",[style]) and biome in profile.get("biomes",[biome]),activity+" context")
	check(ids.size()>=26,"profile coverage")
	print("WORKSITE LIBRARY profiles=",ids.size()," layouts=",layouts.keys()," patterns=",patterns.keys())

func weights() -> void:
	var fallback := PLAN.select_profile(17,3,"sew","workshop","",{"sew":true})
	check(not fallback.has("id") and fallback.annex=="sew" and fallback.equipment==["sew"] and fallback.layout!="passage","restricted fallback")
	var unknown := PLAN.select_profile(3,0,"custom","", "",{"custom":true})
	check(unknown.annex=="custom" and unknown.equipment==["custom"],"empty catalogue fallback")
	for activity: String in CONTEXT:
		var ctx: Array = CONTEXT[activity]
		for corner in [0,1,2,3]:
			var expected := {}
			var total := 0
			for option: Dictionary in LIB.PROFILES[activity]:
				if option.layout=="passage" and corner>=2:
					continue
				if ctx[0] not in option.get("styles",[ctx[0]]) or ctx[1] not in option.get("biomes",[ctx[1]]):
					continue
				expected[option.id] = option.weight
				total += int(option.weight)
			var observed := {}
			for seed_value in 2048:
				var id: String = PLAN.select_profile(seed_value,corner,activity,ctx[0],ctx[1],INNER.PURPOSES).id
				observed[id] = int(observed.get(id,0))+1
			for id in expected:
				check(absf(float(observed.get(id,0))/2048-float(expected[id])/total)<0.055,activity+"/"+str(id)+" weight")
			check(observed.size()==expected.size(),activity+" weighted coverage")

func sample() -> void:
	var bays := 0
	var fixtures := 0
	var zones := 0
	for activity: String in CONTEXT:
		for seed_value: int in [0,7,41]:
			var data := stage(self,activity,seed_value)
			var counts := inspect(data,activity,true)
			bays += int(counts.bays)
			fixtures += int(counts.fixtures)
			zones += int(counts.zones)
			data.room.free()
	print("WORKSITE MATCHED SAMPLE cases=39 zones=",zones," bays=",bays," fixtures=",fixtures," density=",float(bays+fixtures)/maxi(zones,1))
	get_tree().quit(1 if failures else 0)

func find_seed(activity: String, option: Dictionary, ctx: Array) -> int:
	for seed_value in range(8192):
		var p := PLAN.select_profile(seed_value,0,activity,ctx[0],ctx[1],INNER.PURPOSES)
		if p.get("id","")!=option.id:
			continue
		var r := RandomNumberGenerator.new()
		r.seed = seed_value
		var first := r.randi_range(0,3)
		var count := r.randi_range(3,4) if ctx[0] in ["gallery","ruins"] else 4
		if count==3 and (ctx[0]=="gallery" or first==1):
			continue
		return seed_value
	return -1

func squad(room: ModularRoom, previous: Dictionary, last: Vector2i, label: String) -> void:
	var path: Array[Vector2i] = []
	var at := last
	while at!=Vector2i.ZERO:
		path.push_front(at)
		at = previous[at]
	path.push_front(Vector2i.ZERO)
	if path.size()<9:
		check(false,label+" squad route too short")
		return
	var actors: Array[CharacterBody3D] = []
	for member in 3:
		var actor := CharacterBody3D.new()
		actor.collision_layer = PhysicsManager.CHARACTER_LAYER
		actor.collision_mask = PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
		var shape := CollisionShape3D.new()
		shape.shape = capsule
		shape.position.y = 0.9
		actor.add_child(shape)
		room.add_child(actor)
		actor.position = Vector3(0,0.04,0)
		actors.append(actor)
		await get_tree().physics_frame
		var stop := path.size()-1-member*3
		for j in range(1,stop+1):
			var dest := room.to_global(Vector3(path[j].x,0.04,path[j].y))
			var hit := actor.move_and_collide(dest-actor.global_position)
			if hit:
				check(false,label+" squad member="+str(member)+" step="+str(j))
				break
	for actor in actors:
		actor.queue_free()
	await get_tree().physics_frame

func _run() -> void:
	library()
	weights()
	if OS.get_cmdline_user_args().has("--sample"):
		sample()
		return
	var total_bays := 0
	var total_fixtures := 0
	var total_zones := 0
	var cases := 0
	for activity: String in CONTEXT:
		var bays := 0
		var fixtures := 0
		var zones := 0
		for option: Dictionary in LIB.PROFILES[activity]:
			var ctx: Array = [option.get("styles",[CONTEXT[activity][0]])[0],option.get("biomes",[CONTEXT[activity][1]])[0]]
			var seed_value := find_seed(activity,option,ctx)
			var label := activity+"/"+str(option.id)+"/seed="+str(seed_value)
			check(seed_value>=0,label+" unreachable profile")
			if seed_value<0:
				continue
			var turn := cases%4
			var data := stage(self,activity,seed_value,turn,{},ctx)
			var room: ModularRoom = data.room
			await get_tree().physics_frame
			await get_tree().physics_frame
			var selected := false
			for zone: Dictionary in room.get_meta("inner_zones"):
				if zone.profile.get("id","")==option.id:
					selected = true
			check(selected,label+" missing from real room")
			overlaps(room,label)
			var counts := inspect(data,label,false)
			bays += counts.bays
			fixtures += counts.fixtures
			zones += counts.zones
			var sig := signature(room)
			var memory: Dictionary = data.memory
			var choices: Dictionary = await physical(room,label)
			var keys := use_interactions(room,choices,memory,label)
			var taken_key: String = keys[1]
			var log_key: String = keys[0]
			room.free()
			await get_tree().physics_frame
			var again := stage(self,activity,seed_value,turn,memory,ctx)
			var revisited: ModularRoom = again.room
			check(sig==signature(revisited),label+" geometry changed on revisit")
			for item: Node3D in get_tree().get_nodes_in_group("field_supplies"):
				if revisited.is_ancestor_of(item):
					check(item.get("key")!=taken_key,label+" duplicated loot")
			for item: Node3D in get_tree().get_nodes_in_group("shift_logs"):
				if revisited.is_ancestor_of(item) and item.get("key")==log_key:
					check(not item.has_node("Unread"),label+" unread on revisit")
			revisited.free()
			await get_tree().physics_frame
			cases += 1
		total_bays += bays
		total_fixtures += fixtures
		total_zones += zones
		print("WORKSITE ",activity," zones=",zones," bays=",bays," fixtures=",fixtures," density=",float(bays+fixtures)/maxi(zones,1))
	var density := float(total_bays+total_fixtures)/maxi(total_zones,1)
	check(absf(density-1413.0/156.0)<1.8,"density shifted from baseline")
	print("WORKSITE SUMMARY cases=",cases," zones=",total_zones," bays=",total_bays," fixtures=",total_fixtures," density=",density," failures=",failures)
	get_tree().quit(1 if failures else 0)
