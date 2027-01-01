extends Node

const HISTORY := preload("res://scripts/expedition/interior_history.gd")
const D := preload("res://scripts/building/room_dressing.gd")
const P := preload("res://scripts/expedition/interior_parts.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ",label)

# Snapshot of the pre-variant dressing, used only to measure the same workload.
func legacy(parent: Node3D, origin: Vector3, incident: String, wear: int, seed_value: int) -> void:
	var rng := D.rng_for(seed_value,incident+str(origin))
	var root := Node3D.new()
	parent.add_child(root)
	root.position = origin
	P.scuff(root,Vector3.ZERO,rng,wear)
	match incident:
		"flight","ransacked":
			for i in (2 if incident=="ransacked" else 1):
				D.prop(root,"bunker_papers",Vector3(0.48-i*0.9,0.045,i*0.55),Vector3(0.48,0.06,0.35),rng.randf_range(-1,1))
		"attack","defence","leak":
			var tint_color := Color("435758") if incident=="leak" else Color("542e27")
			for i in 5:
				var radius := (0.41 if incident=="leak" else 0.24)*(1.0-i*0.16)
				var mark := P.part(root,Vector3(rng.randf_range(-0.17,0.17),0.005+i*0.002,0.85-i*0.32),Vector3(radius,0.003,radius*1.7),tint_color)
				mark.rotation.y = rng.randf_range(-0.6,0.6)
		"rest":
			P.part(root,Vector3(0.54,0.012,0.1),Vector3(0.68,0.015,1.32),Color("6b6251")).rotation.y = 0.12
			D.prop(root,"retro_pillow",Vector3(0.6,0.08,0.56),Vector3(0.49,0.12,0.28),0.13)

func fingerprint(root: Node) -> String:
	var parts: Array[String] = []
	for child: Node in root.find_children("*","",true,false):
		if child is Node3D:
			var n := child as Node3D
			parts.append(n.get_class()+str(n.position.snapped(Vector3.ONE*0.001))+str(n.rotation.snapped(Vector3.ONE*0.001))+str(n.scale.snapped(Vector3.ONE*0.001)))
			if n.has_meta("decor_key"):
				parts.append(str(n.get_meta("decor_key")))
	return str(parts)

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	var old_nodes := 0
	var new_nodes := 0
	var old_us := 0
	var new_us := 0
	var cases := 0
	for key: String in HISTORY.TRACE_PROPS:
		check(ResourceLoader.exists(preload("res://scripts/visual/prop_visual.gd").model_path(key)),"missing existing model "+key)
	var origin := Vector3(2,0.04,1)
	for incident: String in HISTORY.EVENTS:
		for purpose: String in HISTORY.ACCENTS:
			var variants := {}
			for seed_value in 32:
				var rng := D.rng_for(seed_value,"traces/"+purpose+"/"+incident+"/"+str(origin))
				var variant := rng.randi_range(0,2)
				if variants.has(variant):
					continue
				variants[variant] = true
				var wear := 1+seed_value%4
				var old_root := Node3D.new()
				add_child(old_root)
				var t := Time.get_ticks_usec()
				legacy(old_root,origin,incident,wear,seed_value)
				old_us += Time.get_ticks_usec()-t
				old_nodes += 1+old_root.find_children("*","",true,false).size()
				old_root.free()
				var root := Node3D.new()
				add_child(root)
				t = Time.get_ticks_usec()
				HISTORY.traces(root,origin,1,incident,wear,seed_value,purpose)
				new_us += Time.get_ticks_usec()-t
				var count := 1+root.find_children("*","",true,false).size()
				new_nodes += count
				check(root.find_children("*","CollisionObject3D",true,false).is_empty(),incident+" collision")
				check(root.find_children("*","CollisionShape3D",true,false).is_empty(),incident+" shape")
				check(root.find_children("*","Light3D",true,false).is_empty(),incident+" light")
				check(root.find_children("*","Area3D",true,false).is_empty(),incident+" loot")
				check(root.get_child(0).get_meta("incident")==incident and root.get_child(0).get_meta("trace_variant")==variant,incident+" id")
				var signature := fingerprint(root)
				root.free()
				root = Node3D.new()
				add_child(root)
				HISTORY.traces(root,origin,1,incident,wear,seed_value,purpose)
				check(fingerprint(root)==signature,incident+" deterministic")
				root.free()
				cases += 1
				if variants.size()==3:
					break
			check(variants.size()==3,incident+"/"+purpose+" variants")
	check(HISTORY.EVENTS==["shift","flight","ransacked","defence","leak","rest","attack"],"event IDs changed")
	check(new_nodes<=old_nodes*1.15,"excess trace nodes")
	print("TRACE COST cases=",cases," old_nodes=",old_nodes," new_nodes=",new_nodes," old_us=",old_us," new_us=",new_us," failures=",failures)
	get_tree().quit(1 if failures else 0)
