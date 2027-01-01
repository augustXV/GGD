extends RefCounted

# Input is already shuffled by floor seed. Cycle through districts, preferring
# furnished rooms within each district and a different block for each group.
static func distribute(sites: Array[ModularRoom], budget: int) -> Array:
	var districts := {}
	for room in sites:
		var district: int = room.get_meta("district",0)
		var queue: Array = districts.get_or_add(district,[])
		queue.append(room)
	for queue in districts.values():
		queue.sort_custom(func(a,b): return a.get_meta("patrol_sites",[]).size()>b.get_meta("patrol_sites",[]).size())
	var result := []
	while budget>0 and not districts.is_empty():
		for district in districts.keys():
			if budget<=0:
				break
			var queue: Array = districts[district]
			var room: ModularRoom = queue.pop_front()
			if queue.is_empty():
				districts.erase(district)
			var capacity: int = room.get_meta("patrol_sites",[]).size()
			if capacity<2:
				capacity = 3
			var size := mini(budget,mini(capacity,3))
			if budget==4 and capacity>=4:
				size = 4
			elif budget-size==1 and size==3 and not districts.is_empty():
				size = 2
			result.append({"room":room,"size":size})
			budget -= size
	# Spend any remainder in large blocks with spare distinct spawn points.
	for group in result:
		if budget<=0:
			break
		var capacity: int = group.room.get_meta("patrol_sites",[]).size()
		var extra := clampi(capacity-int(group.size),0,budget)
		group.size += extra
		budget -= extra
	return result

static func posture(point: Dictionary, index: int, rng: RandomNumberGenerator) -> String:
	if index==0:
		return "patrol"
	match point.get("incident",""):
		"attack": return "feed" if index>1 else "agitated"
		"defence","flight": return "agitated"
		"rest": return "rest"
		"ransacked": return "hide"
	return "patrol" if index==1 else ["agitated","patrol","hide"][rng.randi_range(0,2)]
