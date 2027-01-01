extends Node

# A fresh district per incident. Only the initial problem is seeded.
const CASES := ["route","cargo","network","escort","seal","search","draft","clear","isolate","signal","team","boss","survey"]
var failed:=0
var isolate_combat:=false
var post
var jobs
var task
var block:Dictionary
var sector:ExpeditionSector
var leader:PlayerController
var origin:Vector3
var kind:String
var missing_id:String

func check(ok:bool,msg:String)->bool:
	if not ok:
		failed+=1
		print("FAIL: ",kind," ",msg)
	return ok

func _ready()->void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_freeze_unrelated_combat)
	call_deferred("run")

# Freeze unrelated combat at spawn in these order-lifecycle fixtures.
func _freeze_unrelated_combat(node:Node)->void:
	if isolate_combat and (node is PossessedEnemy or node is PhysicalEnemy or node is SquadMateAI):
		node.process_mode=Node.PROCESS_MODE_DISABLED
func frames(n:int)->void:
	for i in n: await get_tree().physics_frame

func run()->void:
	var menu=load("res://scenes/role_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene=menu
	var args:=OS.get_cmdline_user_args()
	for k in CASES:
		if not args.is_empty() and k not in args: continue
		kind=k
		isolate_combat=k in ["escort","search","draft","seal"]
		var before:=failed
		print("BEGIN ",k)
		GameManager.current_floor_id="54321"
		get_tree().current_scene.start(true)
		await frames(5)
		post=GameManager.service_post
		post.alarm_in=100
		post.board.close()
		jobs=post.orders
		for c in ExpeditionManager.communities.values():
			if c.profile=="workshop" and c.attitude=="friendly": block=c
		await play()
		print("END ",kind," errors=",failed-before)
		GameManager.restart_game()
		await frames(7)
	print("PATROL RESULT ",failed)
	get_tree().quit(failed)

func focus(obj:Node3D)->bool:
	var at:=obj.global_position
	var map:=sector.nav_region.get_navigation_map()
	var start:=origin
	if kind=="boss" and obj.name!="enter" and sector.nav_region.get_node("BetonBath").inside: start=leader.global_position
	var path:=NavigationServer3D.map_get_path(map,start,at,true)
	check(not path.is_empty() and path[-1].distance_to(at)<2.8,"route to "+obj.name+" "+str(at)+" end "+str(path.slice(-1)))
	if obj is HeavyCargo:
		leader.global_position=at+Vector3.RIGHT*0.95
		await frames(3)
		return true
	for dir in [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]:
		leader.global_position=Vector3(at.x,origin.y,at.z)+dir*1.17
		leader.visual_pivot.look_at(leader.visual_pivot.global_position-dir)
		await frames(3)
		leader._refresh_interaction()
		if leader._current_target==obj: return true
	return check(false,"no focus "+obj.name+" "+str(at))

func use(obj:Node3D)->void:
	if not await focus(obj): return
	var e:=InputEventAction.new()
	e.action="interact"
	e.pressed=true
	leader._unhandled_input(e)
	await frames(2)

func play()->void:
	var n:String=block.floor_number
	var mem:=ExpeditionManager.get_floor_state(n)
	match kind:
		"route","clear":
			block.route_open=false
			block.cut_since=1
			block.breach=kind=="clear"
		"search":
			block.route_open=false
			block.cut_since=-2
			post.cycle()
			missing_id=block.missing.id
		"escort": block.systems=41
		"isolate": block.status="quarantine"
		"seal": block.status="ruined"
		"signal":
			block.status="abandoned"
			block.sealed_day=-4
			block.route_open=false
			post.cycle()
		"team": mem.lost_team="Звено №3"
		"draft":
			post.dispatch.clear()
			post.crew()[1].queue_free()
			await frames(3)
		"network": GameManager.district.trigger_fault("pump",ExpeditionManager.communities)
		"boss": GameManager.current_day=4
	post.board.open("radio")
	var choices=jobs.offers.filter(func(o): return o.kind==kind and (o.number==n or kind=="network" or (kind=="boss" and "Купальня" in o.title)))
	if not check(not choices.is_empty(),"generated"): return
	post.board._select(choices[0])
	n=post.target
	var trust:int=block.trust
	EconomyManager.add_resource("fuel",30)
	post.board.open("lift")
	post.board._launch()
	get_tree().get_first_node_in_group("expedition_overlay")._launch(n)
	await frames(15)
	task=jobs.field
	if not check(task!=null and task.order.kind==kind,"deployed"):
		print("DEPLOY n=",n," phase=",GameManager.current_phase," fuel=",EconomyManager.get_amount("fuel")," active=",ExpeditionManager.is_expedition_active," destination=",ExpeditionManager.current_destination," dispatch=",post.dispatch_floor," notice=",post.notice)
		return
	sector=ExpeditionManager.active_sector
	leader=ExpeditionManager.squad_manager.get_active_leader()
	leader.set_physics_process(false)
	origin=sector.get_entry_position()
	var nav:=sector.nav_region
	for i in 500:
		if sector.generator.build_metrics.has("nav_bake_usec") and not nav.is_baking() and NavigationServer3D.map_get_iteration_id(nav.get_navigation_map())>0 and NavigationServer3D.map_get_closest_point(nav.get_navigation_map(),origin).distance_to(origin)<4: break
		await frames(1)
	match kind:
		"survey":
			leader.global_position=task.anchor(sector._get_non_entry_rooms()[0])
			await frames(3)
		"network":
			ExpeditionManager.collect_supplies({"parts":2})
			for mode in ["inspect","isolate","repair"]:
				for node in sector._entry_room.get_children():
					if node.get("mode")==mode and node.get("site")=="pump": await use(node)
		"boss":
			var hall=sector.nav_region.get_node("BetonBath")
			for mate in ExpeditionManager.squad_manager.members:
				mate.global_position=hall.posts.enter.global_position+Vector3.RIGHT*2.4
			await use(hall.posts.enter)
			check(hall.inside,"entered")
			hall.vasek.take_damage(2000)
			hall.tolik.take_damage(1000)
			for mate in ExpeditionManager.squad_manager.members:
				mate.global_position=hall.posts.exit.global_position+Vector3.FORWARD*2.4
			await use(hall.posts.exit)
			check(not hall.inside,"left bath")
			check(task.memory.get("bath_end","")=="combat","victory")
		"clear":
			await use(task.controls[0])
			for enemy in task.threats: enemy.take_damage(10000)
		"route","isolate","signal": await use(task.controls[-1] if kind=="isolate" else task.controls[0])
		"cargo","team":
			if kind=="team": await use(task.controls[0])
			await focus(task.cargo)
			var e:=InputEventAction.new()
			e.action="cmd_interact"
			e.pressed=true
			ExpeditionManager.squad_manager._unhandled_input(e)
			check(task.cargo.carrier_front==leader,"pickup via C")
		"search","draft","escort":
			await use(task.escort.interactable)
			check(task.escort.get_meta("recruit_accepted",false),"accepted")
			var dest:Vector3=sector.get_exit_position() if kind!="escort" else task.controls[0].global_position
			await follow(task.escort,dest)
			if kind=="escort": await use(task.controls[0])
		"seal":
			await use(task.controls[0])
			await use(task.controls[1])
			check(task.action=="","gate stays open during evacuation")
			for i in 800:
				if task.waiting_inside()==0: break
				await frames(1)
			check(task.waiting_inside()==0,"all crossed gate")
			await use(task.controls[1])
			for npc in task.evacuees:
				await follow(npc,sector.get_exit_position())
	leader.global_position=sector.get_exit_position()
	await frames(4)
	leader.set_physics_process(true)
	ExpeditionManager.evacuate()
	await frames(10)
	if not check(jobs.grade>=2,"report "+post.notice): return
	post.board.open("radio")
	post.board._report()
	check(post.credit==1 and jobs.grade==0,"reward")
	check(not jobs.offers.any(func(o): return o.id==task.order.id),"closed")
	match kind:
		"route": check(block.route_open and block.passage,"route")
		"survey": check(mem.get("surveyed",false),"survey")
		"network": check(GameManager.district.site_live("pump"),"supply")
		"cargo": check(block.get("blackout",false) and block.trust<trust,"power")
		"search": check(not block.has("missing") and post.guests.is_empty(),"returned")
		"draft": check(post.crew().size()==2 and block.trust<trust,"drafted")
		"escort": check(block.systems>=85,"equipment")
		"clear": check(not block.breach and (post.sludge>3 or not post.pending_cleanup.is_empty()),"sludge")
		"isolate": check(block.status=="active" and GameManager.district.site_live("vent"),"local isolation")
		"seal": check(block.status=="abandoned" and post.guests.size()==task.evacuees.size() and not post.guests.is_empty(),"resettlement")
		"signal": check(block.route_open and block.checked,"signal")
		"team": check(mem.lost_team=="","team")
		"boss": check(task.memory.has("bath_end"),"boss")
	post.board.close()
	if kind in ["cargo","route","seal","search","draft","boss","network"]:
		await revisit(n)

func revisit(n:String)->void:
	if not check(ExpeditionManager.start_destination(n,[],true,false),"return visit"): return
	await frames(15)
	sector=ExpeditionManager.active_sector
	if kind=="boss":
		check(sector.floor_memory.has("bath_end") and not is_instance_valid(sector.nav_region.get_node("BetonBath").vasek),"boss stayed dead")
	elif kind=="network":
		check(block.utilities.water and GameManager.district.site_live("pump"),"water restored")
	else:
		var room:ModularRoom
		for r in sector.room_bounds:
			if r.get_meta("community_id","")==block.id: room=r
		if check(room!=null,"block regenerated"):
			var shelter=room.get_node("Community_"+block.id.replace(":","_"))
			var people:=[]
			for child in shelter.get_children():
				if child.has_meta("community_person_id"): people.append(child.get_meta("community_person_id"))
			for child in sector.get_children():
				if child.has_meta("supply_route") and child.has_meta("community_person_id"):
					people.append(child.get_meta("community_person_id"))
			match kind:
				"cargo":
					check(not room.is_lit and not sector.lighting.fixtures[room].any(func(lamp):return lamp.fed),"lamps off")
				"route":
					check(sector.get_children().any(func(child): return child.has_meta("supply_route")),"courier on route")
				"seal":
					check(people.is_empty() and shelter.get_node("HermeticGate").collision_layer!=0,"empty and sealed")
				"draft": check(task.order.site not in people,"recruit no longer at home")
				"search":
					check(people.count(missing_id)==1,"rescued specialist present exactly once")
					for p in block.people:
						if p.alive and not p.away: check(people.count(p.id)==1,"present "+p.name)
	ExpeditionManager.evacuate()
	await frames(8)

func follow(npc: Variant,goal:Vector3)->void:
	leader.global_position=goal
	if not is_instance_valid(npc):
		check(false,"follower disappeared before departure")
		return
	var last:Vector3=npc.global_position
	for i in 14000:
		if not is_instance_valid(npc):
			check(false,"follower disappeared during route")
			return
		if i%600==599:
			if last.distance_to(npc.global_position)<0.4:
				var map:RID=npc.nav_agent.get_navigation_map()
				var path:=NavigationServer3D.map_get_path(map,npc.global_position,goal,true)
				print("FOLLOW DEBUG accepted=",npc.get_meta("recruit_accepted",false)," game_over=",GameManager.is_game_over," dialogue=",DialogueManager.is_dialogue_active," process=",npc.is_physics_processing()," nav_finished=",npc.nav_agent.is_navigation_finished()," path=",path.size()," last=",path[-1] if not path.is_empty() else Vector3.INF," position=",npc.global_position," goal=",goal," leader=",leader.global_position)
				break
			last=npc.global_position
		if npc.global_position.distance_to(goal)<3.8: return
		await frames(1)
	check(false,"follower stalled "+str(npc.global_position)+" to "+str(goal))
