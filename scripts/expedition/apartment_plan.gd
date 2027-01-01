extends RefCounted

const CATALOG := preload("res://scripts/expedition/apartment_catalog.gd")

static func choose(width: float, seed_value: int, address: String, memory: Dictionary) -> Dictionary:
	var random := RandomNumberGenerator.new()
	random.seed = hash([seed_value,address,"apartment"])
	var size := "compact" if width < 10 else "wide"
	var saved: Dictionary = memory.get_or_add("apartment_plans",{})
	if not saved.has(address):
		var total := 0
		for plan in CATALOG.PLANS:
			if plan["size"] == size:
				total += int(plan.weight)
		var id := "legacy"
		if total > 0:
			var roll := random.randi_range(1,total)
			for plan in CATALOG.PLANS:
				if plan["size"] == size:
					roll -= int(plan.weight)
					if roll <= 0:
						id = plan.id
						break
		saved[address] = [id,random.randf()<0.5,random.randf()<0.07]
	var choice: Array = saved[address]
	for plan in CATALOG.PLANS:
		if plan.id == choice[0] and plan["size"] == size:
			var result := compile_plan(plan,width,choice[1],choice[2])
			if result.is_empty():
				push_error("Invalid apartment plan: %s, width %s" % [plan.id,width])
			return result
	if choice[0] != "legacy":
		push_error("Unknown or incompatible apartment plan: %s, width %s" % [choice[0],width])
	return {}

static func compile_plan(plan: Dictionary, width: float, flip: bool, altered: bool) -> Dictionary:
	var rects := {}
	var area := 0
	for key in plan.rooms:
		var r: Array = plan.rooms[key]
		var box := Rect2i(r[2],r[3],r[4]-r[2],r[5]-r[3])
		if not box.has_area() or not Rect2i(0,0,100,100).encloses(box):
			return {}
		for other in rects.values():
			if box.intersects(other):
				return {}
		rects[key] = box
		area += box.get_area()
	if area != 10000 or not rects.has(plan.entry) or not rects.has(plan.patrol):
		return {}
	var scale := Vector2(width/100.0,0.1)
	var entry: Rect2i = rects[plan.entry]
	var span := entry.size.x * scale.x
	if entry.position.y != 0 or span < 2.5:
		return {}
	var x := entry.position.x * scale.x + clampf(span*plan.offset/100.0,1.24,span-1.24)
	var walls := []
	# Each portal records the two rooms, midpoint, normal axis and half-width.
	var portals := [[plan.entry,"",Vector2(x,0),1,1.14]]
	var floors := {}
	var links := {}
	var openings := 0
	var arches := 0
	var changed := false
	for a in rects:
		var box: Rect2i = rects[a]
		var floor_rect := Rect2(Vector2(box.position)*scale,Vector2(box.size)*scale)
		if flip:
			floor_rect.position.x = width - floor_rect.end.x
		floors[a] = floor_rect
		links[a] = []
		# Each room owns its right and far seams, including partial overlaps.
		for b in rects:
			var next: Rect2i = rects[b]
			var vertical := box.end.x == next.position.x
			if not vertical and box.end.y != next.position.y:
				continue
			var axis := 1 if vertical else 0
			var start := maxi(box.position[axis],next.position[axis])*scale[axis]
			var end := mini(box.end[axis],next.end[axis])*scale[axis]
			if end <= start:
				continue
			var line := box.end[1-axis]*scale[1-axis]
			var midpoint := Vector2.ZERO
			var open_pairs: Array = plan.get("open",[])
			if [a,b] in open_pairs or [b,a] in open_pairs:
				if end-start < 1.7:
					return {}
				midpoint = Vector2(line,(start+end)*0.5) if vertical else Vector2((start+end)*0.5,line)
				links[a].append(b)
				arches += 1
				portals.append([a,b,midpoint,1-axis,minf(1.6,(end-start)*0.5-0.12)])
				continue
			var ratio := -1.0
			for door in plan.doors:
				if [door[0],door[1]] in [[a,b],[b,a]]:
					ratio = float(door[2])/100.0
					break
			if ratio < 0:
				walls.append([vertical,line,start,end])
				continue
			if end-start < 1.7 or ratio > 1:
				return {}
			links[a].append(b)
			openings += 1
			var widen: bool = altered and plan.get("widen",[]) in [[a,b],[b,a]]
			var half := minf(1.6 if widen else 1.06,(end-start)*0.5-0.12)
			changed = changed or (widen and half > 1.06)
			var center := clampf(lerpf(start,end,ratio),start+half+0.12,end-half-0.12)
			midpoint = Vector2(line,center) if vertical else Vector2(center,line)
			portals.append([a,b,midpoint,1-axis,half])
			walls.append([vertical,line,start,center-half])
			walls.append([vertical,line,center+half,end])
	if openings != plan.doors.size() or arches != plan.get("open",[]).size():
		return {}
	var seen := [plan.entry]
	var i := 0
	while i < seen.size():
		for key in links:
			if key not in seen and (key in links[seen[i]] or seen[i] in links[key]):
				seen.append(key)
		i += 1
	if seen.size() != rects.size():
		return {}
	if flip:
		x = width-x
		for portal in portals:
			var point: Vector2 = portal[2]
			portal[2] = Vector2(width-point.x,point.y)
		for wall in walls:
			if wall[0]:
				wall[1] = width-wall[1]
			else:
				var left: float = width-wall[3]
				wall[3] = width-wall[2]
				wall[2] = left
	return {"portals":portals,"plan":plan,"walls":walls,"floors":floors,"entry":x,"flip":flip,"altered":changed}