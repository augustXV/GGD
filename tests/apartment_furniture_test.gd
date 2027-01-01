extends "res://tests/apartment_catalog_test.gd"

const VARIANTS := preload("res://scripts/expedition/furniture_variants.gd")
const SEEDS := [0,7,41]
var totals := {}
var requested := 0
var placed := 0
var skipped := 0

func _library() -> void:
	var titles := {}
	for plan: Dictionary in CATALOG.PLANS:
		for room in plan.rooms.values():
			titles[room[0]] = true
	for title in VARIANTS.SETS:
		check(titles.has(title),"unused room title "+str(title))
		var sets: Array = VARIANTS.SETS[title]
		if title in ["Гостиная","Спальня"]:
			check(sets.size()>=3,"too few sets "+str(title))
		var signatures := {}
		for group in sets:
			var keys := {}
			var kinds := {}
			for prop in group:
				check(prop.size()==5 and ITEMS.SIZES.has(prop[0]),"unknown item "+str(prop))
				check(prop[3] in FURNISH.FRONT and prop[1] in range(101) and prop[2] in range(101),"bad pose "+str(prop))
				check(not keys.has(prop[4]) and not kinds.has(prop[0]),"duplicate "+str(prop))
				check(prop[0] not in ["fridge","sofa"],"duplicate large appliance "+str(prop))
				keys[prop[4]] = true
				kinds[prop[0]] = true
			signatures[hash(group)] = true
		check(signatures.size()==sets.size(),"duplicate sets "+str(title))

func _room_at(floors: Dictionary, point: Vector2) -> String:
	for key in floors:
		var rect: Rect2 = floors[key]
		if rect.has_point(point):
			return str(key)
	return ""

func _inspect(compiled: Dictionary, width: float, props: Array, label: String) -> Dictionary:
	var floors: Dictionary = compiled.floors
	var expected := {}
	var actual := {}
	var boxes := []
	var item_boxes := {}
	var keys := {}
	for source in compiled.plan.props:
		var x: float = width*source[1]/100.0
		var point := Vector2(width-x if compiled.flip else x,source[2]*0.1)
		var key := _room_at(floors,point)+"/"+str(source[0])
		expected[key] = int(expected.get(key,0))+1
	for prop in props:
		var kind: String = prop[0]
		var point := Vector2(prop[1],prop[2])
		var key := _room_at(floors,point)
		check(not key.is_empty(),label+" item outside "+kind)
		if key.is_empty():
			continue
		var rect: Rect2 = floors[key]
		var size := FURNISH._size(kind)
		var front: Vector2 = FURNISH.FRONT[prop[3]]
		var extent := size if front.x == 0 else Vector2(size.y,size.x)
		var box := Rect2(point-extent*0.5,extent)
		var access := Rect2(point+front*(size.y*0.5+0.4)-Vector2.ONE*0.36,Vector2.ONE*0.72)
		check(rect.grow(-0.075).encloses(box) and rect.grow(-0.075).encloses(access),label+" bounds/access "+kind)
		var paths := FURNISH._paths(compiled.portals,key,rect,key in ["bath","wc","kitchen","niche","store"])
		check(not FURNISH._blocked(box,paths),label+" blocked path "+kind)
		for other in boxes:
			check(not box.grow(0.025).intersects(other.box) and not access.intersects(other.box) and not box.intersects(other.access),label+" overlap "+kind)
		boxes.append({"box":box,"access":access})
		var pair := key+"/"+kind
		actual[pair] = int(actual.get(pair,0))+1
		if ITEMS.SIZES.has(kind):
			var suffix: String = prop[4]
			check(not suffix.is_empty() and not keys.has(suffix),label+" duplicate key "+suffix)
			keys[suffix] = true
			item_boxes["test/"+suffix] = box
			if suffix.begins_with("extra-"):
				totals[kind] = int(totals.get(kind,0))+1
	for pair in expected:
		check(int(actual.get(pair,0))>=expected[pair],label+" missing primary "+str(pair))
	return item_boxes

func _colliders(room: ModularRoom, expected: Dictionary, label: String) -> void:
	var seen := {}
	for item: Node3D in get_tree().get_nodes_in_group("household_items"):
		if not room.is_ancestor_of(item):
			continue
		var key: String = item.get("item_key")
		check(expected.has(key) and not seen.has(key),label+" live key "+key)
		if not expected.has(key):
			continue
		seen[key] = true
		var collider := item.get_child(0) as CollisionShape3D
		check(collider != null and collider.shape is BoxShape3D,label+" collider "+key)
		if collider == null or not collider.shape is BoxShape3D:
			continue
		var size: Vector3 = (collider.shape as BoxShape3D).size
		var bounds: AABB = collider.global_transform*AABB(-size*0.5,size)
		var footprint := Rect2(Vector2(bounds.position.x,bounds.position.z),Vector2(bounds.size.x,bounds.size.z))
		var target: Rect2 = expected[key]
		check(footprint.position.distance_to(target.position)<0.02 and footprint.size.distance_to(target.size)<0.02,label+" rotated footprint "+key)
	check(seen.size()==expected.size(),label+" live item count")

func _doors(room: ModularRoom, compiled: Dictionary, label: String) -> void:
	var space := room.get_world_3d().direct_space_state
	for portal in compiled.portals:
		var point: Vector2 = portal[2]
		var axis: int = portal[3]
		var a := point
		var b := point
		a[axis] -= 0.75
		b[axis] += 0.75
		var q := _query(a)
		check(space.intersect_shape(q,1).is_empty(),label+" blocked door approach "+str(portal[0]))
		q.motion = Vector3(b.x-a.x,0,b.y-a.y)
		check(space.cast_motion(q)[0]>=0.999,label+" blocked door "+str(portal[0])+"/"+str(portal[1]))
	for key in compiled.floors:
		if key in ["bath","wc","kitchen","niche","store"]:
			continue
		var rect: Rect2 = compiled.floors[key]
		check(space.intersect_shape(_query(rect.get_center()),1).is_empty(),label+" blocked center "+str(key))

func _sweep() -> void:
	var wanted := 0
	var done := 0
	var missed := 0
	for plan: Dictionary in CATALOG.PLANS:
		for seed_value in 64:
			var width: float = (8.64 if seed_value%2==0 else 9.16) if plan["size"]=="compact" else 17.8
			var compiled := PLAN.compile_plan(plan,width,seed_value%4<2,seed_value%14==0)
			if compiled.is_empty():
				check(false,"sweep compile "+str(plan.id))
				continue
			var audit := {}
			var memory := {}
			var props := FURNISH.arrange(compiled,width,"sweep",seed_value,memory,audit)
			check(props==FURNISH.arrange(compiled,width,"sweep",seed_value+1,memory),"sweep revisit "+str(plan.id))
			var keys := {}
			for prop in props:
				if not ITEMS.SIZES.has(prop[0]):
					continue
				check(not keys.has(prop[4]),"sweep duplicate "+str(plan.id)+"/"+str(seed_value))
				keys[prop[4]] = true
			wanted += int(audit.get("requested",0))
			done += int(audit.get("placed",0))
			missed += int(audit.get("skipped",0))
			if int(audit.get("skipped",0))>0:
				print("SWEEP SKIP ",plan.id," seed=",seed_value," ",audit)
	check(done+missed==wanted,"sweep audit")
	print("FURNITURE SWEEP cases=512 requested=",wanted," placed=",done," skipped=",missed)

func _run() -> void:
	_library()
	var cases := 0
	for plan: Dictionary in CATALOG.PLANS:
		var plan_cases := 0
		var plan_extra := 0
		var widths: Array = [8.64,9.16] if plan["size"]=="compact" else [17.8]
		for width: float in widths:
			for flip in [false,true]:
				for altered in [false,true]:
					var compiled := PLAN.compile_plan(plan,width,flip,altered)
					check(not compiled.is_empty(),str(plan.id)+" compile")
					if compiled.is_empty():
						continue
					for seed_value: int in SEEDS:
						var label := "%s/%s/%s/%s/seed=%d" % [plan.id,width,flip,altered,seed_value]
						var memory := {}
						var audit := {}
						var props := FURNISH.arrange(compiled,width,"test",seed_value,memory,audit)
						check(props==FURNISH.arrange(compiled,width,"test",seed_value,{}),label+" deterministic")
						check(props==FURNISH.arrange(compiled,width,"test",seed_value+1000,memory),label+" revisit")
						requested += int(audit.get("requested",0))
						placed += int(audit.get("placed",0))
						skipped += int(audit.get("skipped",0))
						if int(audit.get("skipped",0))>0:
							print("FURNITURE SKIP ",label," ",audit)
						plan_extra += int(audit.get("placed",0))
						var expected := _inspect(compiled,width,props,label)
						var room := stage(self,compiled,width,seed_value)
						await get_tree().physics_frame
						await get_tree().physics_frame
						_colliders(room,expected,label)
						_doors(room,compiled,label)
						await _physical(room,compiled,width,label)
						room.free()
						await get_tree().physics_frame
						plan_cases += 1
						cases += 1
		print("FURNITURE PLAN ",plan.id," cases=",plan_cases," extras=",plan_extra," density=",float(plan_extra)/maxi(1,plan_cases))
	_sweep()
	check(cases==168,"case count")
	check(placed+skipped==requested,"audit count")
	check(placed>0 and totals.size()>=4,"insufficient variety")
	print("FURNITURE SUMMARY cases=",cases," requested=",requested," placed=",placed," skipped=",skipped," kinds=",totals," failures=",failures)
	get_tree().quit(1 if failures else 0)
