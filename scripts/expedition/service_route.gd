extends RefCounted

static func plan(kind: String, block: Dictionary) -> Dictionary:
	var danger := 4
	var event := "alarm"
	if kind in ["survey","network","boss"]:
		return {"count":0,"event":"","label":"Без дополнительного патруля"}
	if not block.get("route_open",true) or block.get("systems",100)<60 or block.get("blackout",false) or block.get("status","")=="quarantine" or kind=="team":
		danger=6
	if kind=="clear":
		danger=3 # In addition to the two defenders at the objective.
	if kind in ["escort","isolate","seal"] or block.get("blackout",false):
		event="dark"
	elif kind in ["cargo","team"]:
		event="cargo"
	var warning: String={"alarm":"Сигнализация на подходе","dark":"Возможны отключения света","cargo":"Подъём груза слышен издалека"}[event]
	return {"count":danger,"event":event,"label":("Очаг и патруль" if kind=="clear" else ("Усиленный патруль" if danger>4 else "Патруль"))+" · "+warning}

var target: Vector3
var ready := false
var sensor: Node3D
var breaker: TechPanel
var alarm := Vector3.INF
var tries := 0
var next_try := 0
var triggered := false

func tick(field, leader: PlayerController) -> void:
	var plan_data: Dictionary=field.order.get("route_plan",{})
	if plan_data.get("event","")=="": return
	if not ready and Engine.get_physics_frames()>=next_try:
		next_try=Engine.get_physics_frames()+12
		tries+=1
		ready=deploy(field,plan_data) or tries>=40
	if triggered: return
	if plan_data.event=="cargo" and is_instance_valid(field.cargo) and field.cargo.carrier_front:
		triggered=true
		GameManager.emit_noise(field.cargo.global_position,40.0)
		field.say("Скрежет груза слышен в соседних отсеках")
	elif alarm.is_finite() and leader.global_position.distance_to(alarm)<3.0:
		var ray:=PhysicsRayQueryParameters3D.create(alarm+Vector3.UP*0.35,leader.global_position+Vector3.UP*0.65,1,[leader.get_rid()])
		if not leader.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): return
		triggered=true
		sensor.queue_free()
		GameManager.emit_noise(alarm,34.0)
		AudioManager.play_at("machine",alarm,-3,30)
		field.say("Сработала сигнализация. Шум слышен в соседних отсеках")

func deploy(field, data: Dictionary) -> bool:
	var site: ExpeditionSector=field.sector
	if not site.nav_region or site.nav_region.is_baking(): return false
	var map:=site.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map)==0: return false
	var origin:=site.get_entry_position()
	var path:=NavigationServer3D.map_get_path(map,origin,target,true)
	if path.size()<2 or path[0].distance_to(origin)>4 or path[-1].distance_to(target)>4: return false
	var route:=Curve3D.new()
	for point in path: route.add_point(point)
	var length:=route.get_baked_length()
	if length<18: return true
	var key:String=field.order.id
	var history:Dictionary=site.floor_memory.get_or_add("service_routes",{}).get_or_add(key,{})
	if data.event=="alarm":
		alarm=route.sample_baked(maxf(12,length*0.48))
		sensor=Node3D.new()
		site.add_child(sensor)
		sensor.global_position=alarm
		const Parts=preload("res://scripts/expedition/interior_parts.gd")
		Parts.part(sensor,Vector3.ZERO,Vector3(0.42,0.35,0.42),Color("7b3125"))
		Parts.part(sensor,Vector3.UP*0.21,Vector3(0.2,0.1,0.2),Color("ffbb49"))
		Parts.label(sensor,Vector3.UP,"Датчик · обход 3 м",16)
	if data.event=="dark" and site.lighting and not history.has("outage"):
		for fraction in [0.85,0.65,0.95]:
			var room:=site._room_at(route.sample_baked(length*fraction))
			if room and room!=site._entry_room and site.lighting.sectors.has(room):
				var panel:TechPanel=site.lighting.sectors[room]
				if not panel.is_activated or site._entry_room in site.lighting.circuits[panel]: continue
				breaker=panel
				breaker.set_power(false)
				history.outage=true
				break
	var occupied:Array[Vector3]=[]
	for i:int in data.count:
		if history.has(i) or site._count_own_enemies()>=site.expedition_config.max_enemies: continue
		var group_index:=i/2
		var offset:=length*(0.89-0.20*group_index)-float(i%2)*2.2
		var at:=route.sample_baked(offset)
		# On short routes fan out into reachable side rooms instead of occupying the lift.
		if not safe(site,at,origin,occupied):
			offset=length*0.9
			at=route.sample_baked(offset)
		var side:=(route.sample_baked(offset+1)-at).cross(Vector3.UP).normalized()
		var choices:=[4.0,0.0,-4.0,7.0,-7.0] if i%2==1 else [0.0,-4.0,4.0,-7.0,7.0]
		var selected:=Vector3.INF
		for lateral:float in choices:
			var candidate:=at+side*lateral
			var flank:=NavigationServer3D.map_get_closest_point(map,candidate)
			if flank.distance_to(candidate)>1.3 or not safe(site,flank,origin,occupied): continue
			var branch:=NavigationServer3D.map_get_path(map,at,flank,true)
			if branch.size()<1 or branch[-1].distance_to(flank)>0.8 or branch.size()>6: continue
			selected=flank
			break
		if not selected.is_finite(): continue
		at=selected
		occupied.append(at)
		var enemy:=preload("res://scenes/enemy_possessed.tscn").instantiate() as PossessedEnemy
		enemy.patrol.append(route.sample_baked(maxf(15,offset-5)))
		enemy.patrol.append(route.sample_baked(minf(length-2,offset+3)))
		site._add_field_enemy(enemy)
		enemy.global_position=at+Vector3.UP*0.1
		enemy.start_behavior(["agitated","hide","patrol","rest","patrol","feed"][i%6])
		site.generation_stats["route_patrols"]=int(site.generation_stats.get("route_patrols",0))+1
		enemy.tree_exiting.connect(func():
			if enemy._is_dead: history[i]=true)
	return true

func safe(site: ExpeditionSector, point: Vector3, origin: Vector3, occupied: Array[Vector3]) -> bool:
	if point.distance_to(origin)<15 or point.distance_to(site.get_exit_position())<15: return false
	var room:=site._room_at(point)
	if room==site._entry_room: return false
	if room and room.has_meta("community_id"):
		var gate:=room.find_child("HermeticGate",true,false) as Node3D
		if gate:
			var local:=gate.get_parent_node_3d().to_local(point)
			if absf(local.x)<7.5 and absf(local.z)<7.5: return false
	for other in occupied:
		if point.distance_to(other)<1.8: return false
	return true
