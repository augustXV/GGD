extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const S := preload("res://scripts/building/base_surface.gd")
const FINISH := ["wall_base_hallway_teal_1","wall_shared_concrete_panel","wall_shared_utility_pipes"]
const NAMES := ["Пешеходная галерея","Деформационный шов","Трубный переход"]
const PAINT := [Color("4c9686"),Color("c69d49"),Color("a44e38")]

# Expand only seams that do not bisect a multi-cell room. Keep the lift at zero.
static func build(site: ExpeditionSector, rooms: Array[ModularRoom], seed_value: int) -> Array[Rect2]:
	var moves := {}
	for room in rooms: moves[room] = Vector3.ZERO
	for axis in 2:
		var seams := {}
		for room in rooms:
			for cell in room.occupied_cells:
				var cut: int = cell[axis]
				var next := cell+Vector2i(1-axis,axis)
				if room.occupied_cells.has(next):
					seams[cut] = 0
				elif not seams.has(cut):
					seams[cut] = [9.0,13.5,18.0][posmod(hash([seed_value,axis,cut]),3)]
		for room in rooms:
			if room.occupied_cells.is_empty(): continue
			var index: int = room.occupied_cells[0][axis]
			var delta := 0.0
			for cut in range(mini(0,index),maxi(0,index)):
				delta += float(seams.get(cut,0))*signi(index)
			moves[room] += (Vector3.RIGHT if axis==0 else Vector3.BACK)*delta
	var links := []
	var seen := {}
	for room in rooms:
		for socket in room.get_sockets():
			var peer := socket.connected_to
			if not peer or seen.has(peer): continue
			seen[socket] = true
			links.append([socket,peer])
			for marker in site.get_children():
				if marker is Marker3D and marker.global_position.distance_to(socket.global_position)<0.1:
					marker.global_position += moves[room]
	for room in rooms: room.position += moves[room]
	var zones: Array[Rect2] = []
	for link in links:
		var a: RoomSocket = link[0]
		var b: RoomSocket = link[1]
		var from := site.nav_region.to_local(a.global_position)
		var to := site.nav_region.to_local(b.global_position)
		if from.distance_to(to)<2: continue
		var mid := (from+to)*0.5
		mid.y = 0
		var length := from.distance_to(to)
		var width: float = [4.6,5.6,3.6,10.4][a.socket_type]
		var part := Node3D.new()
		part.name = "Passage%d"%zones.size()
		part.position = mid
		if absf(from.x-to.x)>absf(from.z-to.z): part.rotation.y = PI/2
		site.nav_region.add_child(part)
		var variant := posmod(hash([seed_value,mid]),3)
		var owner_room := a.get_parent().get_parent() as ModularRoom
		if owner_room:
			var anchors: Array = owner_room.get_meta("passage_lamps",[])
			for offset in ([-length*0.24,length*0.24] if length>=13 else [0.0]):
				anchors.append(part.to_global(Vector3(0,2.8,offset)))
			owner_room.set_meta("passage_lamps",anchors)
		var title := "%s №%02d"%[NAMES[variant],zones.size()+1]
		site.passage_titles.append(title)
		for socket in [a,b]: socket.set_meta("passage",title)
		var size := Vector3(width+0.24,0.5,length)
		P.solid(part,Vector3.DOWN*0.25,size)
		var deck := P.part(part,Vector3.DOWN*0.25,size,P.STEEL)
		deck.material_override = S.floor_material(["hall","storage","workshop"][variant])
		deck.visibility_range_end = 0
		for side in [-1,1]:
			P.wall(part,Vector3(side*(width/2+0.12),1.6,0),Vector3(0.24,3.2,length),FINISH[variant])
			P.part(part,Vector3(side*(width/2-0.25),0.007,0),Vector3(0.12,0.01,length-0.3),PAINT[variant])
			P.label(part,Vector3(0,2,side*(length/2-1.1)),title,12)
		if width>=4.5:
			var at := Vector3(width/2-0.48,0.4,0)
			preload("res://scripts/visual/prop_visual.gd").mount(part,"custom_bench",at,Vector3(0.8,0.8,2.3))
			P.solid(part,at,Vector3(0.8,0.8,2.3))
		var span := part.global_basis*Vector3(width,0,length)
		zones.append(Rect2(Vector2(part.global_position.x,part.global_position.z)-Vector2(span.x,span.z)*0.5,Vector2(span.x,span.z)).abs())
	return zones
