extends RefCounted

const ITEMS := preload("res://scripts/expedition/household_item.gd")
const VARIANTS := preload("res://scripts/expedition/furniture_variants.gd")
# Width across the front and depth in metres, before turning.
const FIXED := {"bed":Vector2(1.18,2.32),"closet":Vector2(0.98,0.78),
	"tub":Vector2(0.83,1.77),"toilet":Vector2(0.56,0.81),
	"counter":Vector2(2.53,0.81),"tv":Vector2(1.32,0.72)}
const FRONT := {"N":Vector2.UP,"S":Vector2.DOWN,"E":Vector2.RIGHT,"W":Vector2.LEFT}
const HALF_PATH := 0.55

static func arrange(layout: Dictionary, width: float, address: String, world_seed: int, memory: Dictionary, audit: Variant = null) -> Array:
	var saved: Dictionary = memory.get_or_add("apartment_furniture",{})
	var plan: Dictionary = layout.plan
	var stamp := [plan.id,width,layout.flip,layout.altered]
	if saved.has(address) and saved[address].stamp == stamp:
		return saved[address].props
	var result := []
	for key in layout.floors:
		var rect: Rect2 = layout.floors[key]
		var random := RandomNumberGenerator.new()
		random.seed = hash([world_seed,address,plan.id,key,"furniture"])
		var paths := _paths(layout.portals,key,rect,key in ["bath","wc","kitchen","niche","store"])
		var occupied := []
		var required := []
		for prop in plan.props:
			var x: float = width*prop[1]/100.0
			var pos := Vector2(width-x if layout.flip else x,prop[2]*0.1)
			if rect.has_point(pos):
				required.append(_request(prop,pos,layout.flip))
		# Try the bulkiest pieces first. Retry with the first failed item
		# promoted, keeping the most complete arrangement.
		required.sort_custom(func(a,b): return _size(a[0]).dot(Vector2.ONE) > _size(b[0]).dot(Vector2.ONE))
		var best := []
		var routes := paths.duplicate()
		for attempt in range(4):
			var trial := []
			var solids := []
			var clear := routes.duplicate()
			var failed := []
			for request in required:
				if not _place(request,rect,clear,solids,trial,random):
					failed.append(request)
			if trial.size() > best.size():
				best = trial
				occupied = solids
				paths = clear
			if failed.is_empty():
				break
			required.erase(failed[0])
			required.push_front(failed[0])
		if best.size() < required.size():
			push_warning("No safe slot in %s/%s: placed %d of %d" % [plan.id,key,best.size(),required.size()])
		result.append_array(best)
		var sets: Array = VARIANTS.SETS.get(plan.rooms[key][0],[])
		if sets.is_empty():
			continue
		var used := {}
		for request in required:
			used[request[0]] = true
		var choices := []
		for candidate in sets:
			var eligible := true
			for prop in candidate:
				if used.has(prop[0]):
					eligible = false
			if eligible:
				choices.append(candidate)
		if choices.is_empty():
			continue
		var group: Array = choices[random.randi_range(0,choices.size()-1)]
		for prop in group:
			if not ITEMS.SIZES.has(prop[0]):
				push_warning("Unknown apartment furniture: "+str(prop[0]))
				continue
			var local := Vector2(prop[1],prop[2])/100.0
			if layout.flip:
				local.x = 1.0-local.x
			var req := _request(prop,rect.position+local*rect.size,layout.flip)
			req[4] = "extra-"+str(key)+"-"+str(prop[4])
			var placed := _place(req,rect,paths,occupied,result,random)
			if audit != null:
				audit["requested"] = int(audit.get("requested",0)) + 1
				if placed:
					audit["placed"] = int(audit.get("placed",0)) + 1
				else:
					audit["skipped"] = int(audit.get("skipped",0)) + 1
			if not placed:
				push_warning("No safe slot for optional %s in %s/%s" % [prop[0],plan.id,key])
	saved[address] = {"stamp":stamp,"props":result}
	return result

static func _request(prop: Array, pos: Vector2, flip: bool) -> Array:
	var face: String = prop[3]
	if flip:
		face = {"E":"W","W":"E"}.get(face,face)
	return [prop[0],pos.x,pos.y,face,prop[4] if prop.size()>4 else ""]

static func _size(kind: String) -> Vector2:
	if FIXED.has(kind):
		return FIXED[kind]
	var size: Vector3 = ITEMS.SIZES[kind]
	return Vector2(size.x,size.z)

static func _paths(portals: Array, key: String, rect: Rect2, threshold_only := false) -> Array:
	var center := rect.get_center()
	var paths := [] if threshold_only else [Rect2(center,Vector2.ZERO).grow(HALF_PATH)]
	for portal in portals:
		if key != portal[0] and key != portal[1]:
			continue
		var door: Vector2 = portal[2]
		var axis: int = portal[3]
		if not threshold_only:
			var elbow := door
			elbow[axis] = center[axis]
			paths.append(Rect2(door,elbow-door).abs().grow(HALF_PATH))
			paths.append(Rect2(elbow,center-elbow).abs().grow(HALF_PATH))
		var margin := Vector2(0.48,0.48)
		margin[1-axis] = portal[4]
		paths.append(Rect2(door-margin,margin*2))
	return paths

static func _blocked(box: Rect2, obstacles: Array) -> bool:
	for other in obstacles:
		if box.intersects(other):
			return true
	return false

static func _place(req: Array, rect: Rect2, paths: Array, occupied: Array, result: Array, random: RandomNumberGenerator) -> bool:
	var preferred := Vector2(req[1],req[2])
	var size := _size(req[0])
	var best := []
	var cost := INF
	for face in FRONT:
		var front: Vector2 = FRONT[face]
		var axis := 0 if front.x != 0 else 1
		var along := 1-axis
		var extent := (size if axis == 1 else Vector2(size.y,size.x))*0.5
		var low := rect.position+extent+Vector2.ONE*0.12
		var high := rect.end-extent-Vector2.ONE*0.12
		if low.x > high.x or low.y > high.y:
			continue
		var base := preferred.clamp(low,high)
		base[axis] = low[axis] if front[axis]>0 else high[axis]
		var steps := maxi(1,ceili((high[along]-low[along])/0.45))
		# Tables and stools may also keep a free-standing authored position.
		for i in range(-2,steps+1):
			var point := base
			if i == -2:
				if req[0] not in ["table","stool","radio"]:
					continue
				point = preferred.clamp(low,high)
			elif i >= 0:
				point[along] = lerpf(low[along],high[along],float(i)/steps)
			var score := point.distance_squared_to(preferred) + random.randf()*0.22
			if face != req[3]:
				score += 1.6
			if score >= cost:
				continue
			var box := Rect2(point-extent,extent*2)
			if _blocked(box,paths) or _blocked(box.grow(0.06),occupied):
				continue
			# Access areas may overlap paths and one another but never a solid.
			var approach := point+front*(size.y*0.5+0.4)
			var access := Rect2(approach-Vector2.ONE*0.36,Vector2.ONE*0.72)
			if not rect.grow(-0.075).encloses(access) or _blocked(access,occupied):
				continue
			cost = score
			best = [[req[0],point.x,point.y,face,req[4]],box,access]
	if best.is_empty():
		return false
	result.append(best[0])
	occupied.append(best[1])
	paths.append(best[2])
	return true
