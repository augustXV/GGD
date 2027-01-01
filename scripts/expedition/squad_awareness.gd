extends RefCounted

const Senses=preload("res://scripts/npc/monster_senses.gd")
var focus: Node3D
var recognition:=0.0
var heard:=Vector3.INF
var listen:=0.0
var reaction:=0.6
var attention:=0.5
var handling:=0.5
var nerve:=0.5
var discipline:=0.5
var burst:=0

func setup(actor: PlayerController) -> void:
	var data:=actor.resident_data
	var rng:=RandomNumberGenerator.new()
	rng.seed=hash(data.resident_name if data else str(actor.name))
	var practice:=minf(0.3,float(data.get_meta("combat_runs",0))*0.035) if data else 0.0
	reaction=rng.randf_range(0.48,0.95)-practice
	attention=rng.randf_range(0.15,0.7)+practice
	handling=rng.randf_range(0.15,0.7)+practice
	nerve=rng.randf_range(0.15,0.7)+practice
	discipline=rng.randf_range(0.15,0.7)+practice

func noise(at: Vector3, radius: float, actor: PlayerController) -> void:
	if not is_instance_valid(actor) or is_instance_valid(focus): return
	var dist:=actor.global_position.distance_to(at)
	if dist<2.5 or dist>minf(radius,15.0) or absf(actor.global_position.y-at.y)>2: return
	if dist>5 and not Senses.clear(actor,actor.global_position+Vector3.UP,at+Vector3.UP): return
	heard=at
	listen=0.85

func detect(actor: PlayerController, target: Node3D, distance: float) -> bool:
	if distance<2.3: return true
	if target is PossessedEnemy and target.resting and distance>3.5: return false
	var direction:=actor.global_position.direction_to(target.global_position)
	var dot:=(-actor.visual_pivot.global_basis.z).dot(direction)
	if dot < (0.05 if target==focus else 0.48-attention*0.32): return false
	if distance<4.0+attention*2.5: return true
	var sector:=ExpeditionManager.active_sector
	if not sector or sector.is_position_in_lit_room(target.global_position): return true
	for member in actor.get_tree().get_nodes_in_group("squad_members"):
		if member is PlayerController and Senses.beam_hits(actor,member,target.global_position+Vector3.UP):
			return true
	return false

func track(actor: PlayerController, target: Node3D, dt: float) -> void:
	listen=maxf(0,listen-dt)
	if target!=focus or not is_instance_valid(target):
		focus=target
		recognition=reaction
		burst=0
	recognition=maxf(0,recognition-dt)
	if target: listen=0
	elif listen>0:
		var dir:=heard-actor.global_position
		actor.visual_pivot.rotation.y=lerp_angle(actor.visual_pivot.rotation.y,atan2(-dir.x,-dir.z),minf(1,dt*5))

func delay(base: float, distance: float) -> float:
	burst+=1
	var pause:=0.0
	if burst>=2+int((1-discipline)*3):
		pause=0.35+discipline*0.4
		burst=0
	return base*(1.85-handling*0.5)+pause+(0.24*(1-nerve) if distance<3 else 0.0)
