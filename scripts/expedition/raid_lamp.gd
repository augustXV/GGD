extends InteractableBase

const P := preload("res://scripts/expedition/interior_parts.gd")
const TITLES := {"chandelier":"Люстра","floor":"Торшер","desk":"Настольная лампа","cage":"Защитный плафон","tube":"Светильник ЛБ","pendant":"Цеховой светильник","alarm":"Аварийная лампа"}
const CONDITION := {"normal":"исправна","dim":"тусклая","blink":"мерцает","burnt":"перегорела","broken":"разбита","empty":"патрон пуст"}
const METAL := Color("494c43")
var kind: String
var state: String:
	set(value):
		if state == value: return
		state = value
		if is_instance_valid(grid): grid.invalidate_lamp_schedule()
var key: String
var grid: Node
var room: ModularRoom
var phase: float
var tint: Color
var reach: float
var fed := true:
	set(value):
		if fed == value: return
		fed = value
		if is_instance_valid(grid): grid.invalidate_lamp_schedule()
var start_at := 0.0:
	set(value):
		if start_at == value: return
		start_at = value
		if is_instance_valid(grid): grid.invalidate_lamp_schedule()
var glow := 0.0
var visual: Node3D
var glass: MeshInstance3D
var on_material: StandardMaterial3D
var dim_material: StandardMaterial3D
var phyto_material: StandardMaterial3D
static var trigger: BoxShape3D

func setup(owner_room: ModularRoom, at: Vector3, model: String, id: String, network: Node, rng: RandomNumberGenerator) -> void:
	room = owner_room
	kind = model
	key = id
	grid = network
	phase = rng.randf_range(0,500)
	var roll := rng.randf()
	state = "normal" if roll<0.52 else ("dim" if roll<0.65 else ("blink" if roll<0.73 else ("burnt" if roll<0.91 else "broken")))
	if kind=="alarm": state = "normal"
	elif kind=="tube" and room.has_meta("gallery_axis") and rng.randf()<0.57: state = "burnt"
	state = grid.changes.get(key,state)
	tint = Color("ffd299")
	reach = 5.1
	match kind:
		"tube":
			tint = Color("c3ddd1")
			reach = 7.1
		"alarm":
			tint = Color("ff4821") if rng.randf()<0.5 else Color("ff9b23")
			reach = 4.6
		"pendant":
			reach = 8.5
			tint = Color("ffe1ad")
		"desk","floor": reach = 3.6
		"cage": reach = 4.4
	display_name = TITLES[kind]
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	# Keep nonblocking interaction triggers out of the navigation bake.
	grid.add_child(self)
	global_position = at
	add_to_group("raid_lamps")
	if not trigger:
		trigger = BoxShape3D.new()
		trigger.size = Vector3(0.42,1.35,0.42)
	var shape := CollisionShape3D.new()
	shape.shape = trigger
	shape.position.y = -0.3 if kind=="desk" else (-0.6 if kind=="floor" else -1.5)
	add_child(shape)

func working() -> bool:
	return state in ["normal","dim","blink"]

func get_prompt_text() -> String:
	var power := "" if fed or kind=="alarm" else " · нет тока"
	var task := "Выкрутить" if working() else "Вставить лампочку"
	if state=="broken": task = "Починить · 1 дет."
	return "[SPACE] %s · %s (%s)%s" % [task,display_name,CONDITION[state],power]

func interact(actor: Node3D) -> void:
	if not is_instance_valid(actor) or global_position.distance_to(actor.global_position)>4.0:
		return
	if working():
		if not BaseEventManager.collect_item("light_bulb"):
			EconomyManager.status_message.emit("В рюкзаке нет места для лампочки.")
			return
		change("empty")
	elif state=="broken":
		if not ExpeditionManager.spend_field_resources({"parts":1}):
			EconomyManager.status_message.emit("Для ремонта патрона нужна одна деталь.")
			return
		change("empty")
	else:
		var bag := BaseEventManager.carried_items
		var n := int(bag.get("light_bulb",0))
		if n<1:
			EconomyManager.status_message.emit("Нужна лампочка. Выкрутите её из другого светильника.")
			return
		if n==1: bag.erase("light_bulb")
		else: bag.light_bulb = n-1
		change("normal")
		ExpeditionManager.cargo_changed.emit()
	AudioManager.play_at("repair",global_position,-13,7)

func change(value: String) -> void:
	state = value
	grid.changes[key] = value
	refresh(grid.clock,grid.surge)
	_notify_prompt_updated()

func shatter() -> void:
	if state=="broken": return
	change("broken")
	AudioManager.play_at("metal_prop",global_position,-5,15)
	PhysicsManager.spawn_debris(room,global_position,4,0.12,1.4)

# A false result means refresh() would be idempotent until state/power/phase
# changes. Future starts and their final startup tick stay scheduled.
func needs_clock_refresh(now: float, alarm: bool) -> bool:
	if not working(): return false
	if kind=="alarm": return alarm
	if not fed: return false
	return now<start_at or state=="blink" or alarm or (kind=="tube" and start_at>0 and now-start_at<0.65)

func refresh(now: float, alarm: bool) -> void:
	var old := glow
	glow = 0.0
	if working() and (kind=="alarm" or (fed and now>=start_at)):
		glow = 0.44 if state=="dim" else 1.0
		if kind=="alarm":
			glow = (1.4 if fmod(now,1.3)<0.76 else 0.26) if alarm else (0.15 if fed else 0.78)
		elif (state=="blink" or alarm or (start_at>0 and now-start_at<0.65 and kind=="tube")):
			var t := now+phase
			if (alarm and sin(t*4.2)>0.06) or (state=="blink" and sin(t*2.7)>0.35) or now-start_at<0.65:
				glow = 0.07 if sin(t*21.0)>-0.45 else 0.9
	if old<0.2 and glow>0.5 and kind=="tube" and now>0.7:
		grid.click(global_position)
	if glass:
		var show_glass := state not in ["broken","empty"]
		if glass.visible != show_glass:
			glass.visible = show_glass
		if phyto_material:
			if phyto_material.emission_energy_multiplier != glow:
				phyto_material.emission_energy_multiplier = glow
			return
		var material: Material = on_material if glow>0.6 else (dim_material if glow>0.12 else grid.dark_glass)
		if glass.material_override != material:
			glass.material_override = material

func build_visual(phyto := false) -> void:
	visual = Node3D.new()
	add_child(visual)
	var size := Vector3(0.32,0.23,0.32)
	match kind:
		"tube":
			P.part(visual,Vector3.UP*0.09,Vector3(1.55,0.11,0.33),METAL)
			if room.grid_size==Vector2i.ONE and room.has_meta("greenhouse_circuit"):
				for end in [-1,1]:
					P.part(visual,Vector3(end*0.61,0.36,0),Vector3(0.024,0.44,0.024),METAL)
					P.part(visual,Vector3(end*0.62,0.11,0),Vector3(0.085,0.13,0.36),P.STEEL)
			if phyto:
				var model := preload("res://scripts/visual/prop_visual.gd").mount(visual,"greenhouse/42_phytolamp",Vector3.ZERO,Vector3(1.296,0.621,0.24))
				if model:
					model.rotate_x(PI/2)
					model.position = model.position.rotated(Vector3.RIGHT,PI/2) + Vector3.DOWN*0.09
					glass = model.find_children("*","MeshInstance3D",true,false)[0]
					phyto_material = glass.get_active_material(0).duplicate()
					glass.material_override = phyto_material
					tint = Color("e6a3ff")
					display_name = "Фитолампа"
					refresh(grid.clock,grid.surge)
					return
			size = Vector3(1.4,0.085,0.22)
		"desk","floor":
			var h := 1.48 if kind=="floor" else 0.38
			P.part(visual,Vector3.DOWN*h,Vector3(0.34,0.05,0.34),METAL)
			P.part(visual,Vector3.DOWN*h/2,Vector3(0.044,h,0.044),METAL)
			P.part(visual,Vector3.UP*0.09,Vector3(0.41,0.16,0.41),Color("58634b"))
		"chandelier":
			P.part(visual,Vector3.UP*0.23,Vector3(0.05,0.42,0.05),METAL)
			P.part(visual,Vector3.UP*0.1,Vector3(0.24,0.13,0.24),Color("997e4e"))
			size = Vector3(0.68,0.21,0.68)
		"pendant":
			P.part(visual,Vector3.UP*0.38,Vector3(0.045,0.7,0.045),METAL)
			P.part(visual,Vector3.UP*0.18,Vector3(0.44,0.25,0.44),METAL)
			P.part(visual,Vector3.UP*0.09,Vector3(0.91,0.08,0.91),METAL)
			size = Vector3(0.52,0.21,0.52)
		_:
			P.part(visual,Vector3.UP*0.15,Vector3(0.4,0.08,0.4),METAL)
			for x in [-0.12,0,0.12]:
				P.part(visual,Vector3(x,0,0),Vector3(0.026,0.3,0.36),METAL)
	glass = P.part(visual,Vector3.ZERO,size,Color("676556"))
	if kind in ["chandelier","floor","desk","pendant"]:
		var shade := CylinderMesh.new()
		shade.radial_segments = 12
		shade.rings = 1
		shade.height = size.y
		shade.top_radius = size.x*(0.5 if kind=="chandelier" else 0.38)
		shade.bottom_radius = size.x*(0.31 if kind=="chandelier" else 0.58)
		glass.mesh = shade
	on_material = grid.material_for(tint)
	dim_material = grid.material_for(tint.darkened(0.4))
	refresh(grid.clock,grid.surge)

