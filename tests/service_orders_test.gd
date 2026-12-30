extends Node

var failed:=0
var post
var jobs
var c: Dictionary
var number: String

func check(value: bool,label: String) -> void:
	if not value:
		print("FAIL: ",label)
		failed+=1

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	call_deferred("run")

func take(kind: String) -> void:
	jobs.refresh(post)
	for o in jobs.offers:
		if o.kind==kind and o.number==number:
			jobs.choose(post,o)
			return
	check(false,"нет заявки "+kind)

func run() -> void:
	var menu=load("res://scenes/role_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene=menu
	menu.start(true)
	for i in 8: await get_tree().process_frame
	post=GameManager.service_post
	post.board.close()
	jobs=post.orders
	post.alarm_in=100
	for x in ExpeditionManager.communities.values():
		if x.profile=="workshop" and x.status=="active": c=x
	number=c.floor_number
	c.route_open=false
	c.cut_since=GameManager.current_day
	c.systems=50
	take("route")
	post.cycle()
	post.cycle()
	check(c.has("missing") and c.missing.away,"missing after delay")
	check(not ExpeditionManager.community_world.admit(c),"pass closed")
	check(ExpeditionManager.start_destination(number,[],true,false),"launch")
	for i in 10: await get_tree().physics_frame
	var sector=ExpeditionManager.active_sector
	var leader=ExpeditionManager.squad_manager.get_active_leader()
	var field=jobs.field
	check(field.controls.size()==2,"two solutions")
	field.controls[0].interact(leader)
	check(field.action=="repair","repair")
	ExpeditionManager.evacuate()
	for i in 8: await get_tree().process_frame
	check(c.route_open and c.passage and jobs.grade==2,"route restored")
	post.report()
	var credit=post.credit
	post.report()
	check(credit==post.credit,"no repeat pay")
	take("search")
	check(ExpeditionManager.start_destination(number,[],true,false),"rescue")
	for i in 10: await get_tree().physics_frame
	sector=ExpeditionManager.active_sector
	leader=ExpeditionManager.squad_manager.get_active_leader()
	field=jobs.field
	field.controls[0].interact(leader)
	check(field.resolve(post).grade==1,"partial")
	var before=post.credit
	jobs.finish(post)
	check(jobs.grade==1,"partial accepted")
	# Keep the same live sector to replay identical evidence and test idempotence.
	jobs.report(post)
	check(post.credit==before and jobs.active.kind=="search","partial keeps order")
	jobs.field=field
	jobs.finish(post)
	check(jobs.grade==0,"duplicate evidence")
	jobs.field=field
	c.wounded=true
	var stretcher=load("res://scripts/expedition/service_field.gd").new()
	stretcher.install(field.order,sector)
	check(stretcher.cargo.pickup_solo(leader),"carry wounded")
	stretcher.cargo.drop_cargo()
	stretcher.cargo.queue_free()
	c.wounded=false
	field.escort.interactable.interact(leader)
	field.escort.global_position=sector.get_exit_position()
	ExpeditionManager.evacuate()
	for i in 8: await get_tree().process_frame
	check(not c.has("missing") and jobs.grade==3 and post.guests.is_empty(),"specialist returns")
	post.report()
	c.breach=true
	c.route_open=false
	take("clear")
	check(ExpeditionManager.start_destination(number,[],true,false),"clear")
	for i in 10: await get_tree().physics_frame
	sector=ExpeditionManager.active_sector
	field=jobs.field
	leader=ExpeditionManager.squad_manager.get_active_leader()
	check(not field.cleared(),"live enemies")
	for enemy in field.threats: enemy.take_damage(10000)
	check(field.cleared(),"cleared")
	for kind in ["cargo","escort","isolate","seal","signal","team","draft","boss","network"]:
		var f=load("res://scripts/expedition/service_field.gd").new()
		var candidate=jobs.first_present(c)
		f.install({"kind":kind,"block":c.id,"number":number,"site":"vent" if kind=="network" else candidate.id},sector)
		match kind:
			"cargo","team":
				check(f.resolve(post).grade==0,"no instant delivery")
				f.cargo.global_position=sector.get_exit_position()
				if kind=="team": f.use("trace",leader)
			"escort","draft":
				f.escort.interactable.interact(leader)
				f.escort.global_position=sector.get_exit_position()
				if kind=="escort":
					f.escort.global_position=leader.global_position
					f.use("master",leader)
			"isolate": f.use("cut",leader)
			"seal": f.use("seal",leader)
			"signal": f.use("signal",leader)
			"boss": f.memory.archive_end="file"
			"network": GameManager.district._finish_repair("vent")
		check(f.resolve(post).grade>=2,kind)
		if kind=="cargo": check(c.blackout,"blackout")
		if kind=="escort": check(not c.blackout,"power restored")
		if kind=="isolate": check(not GameManager.district.site_live("vent"),"shared vent")
		if kind=="seal":
			check(c.status=="abandoned","seal")
			c.status="active"
			for p in c.people: p.away=false
	ExpeditionManager.evacuate()
	for i in 6: await get_tree().process_frame
	check(not c.breach and jobs.grade==2,"cleanup ordered")
	post.report()
	post.board.open("radio")
	post.board.close()
	c.breach=false
	c.route_open=false
	c.cut_since=GameManager.current_day-4
	c.systems=95
	c.stock.parts=12
	post.cycle()
	check(c.route_open,"self repair")
	print("ORDERS RESULT: ",failed)
	get_tree().quit(failed)
