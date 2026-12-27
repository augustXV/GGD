extends Node3D

const M := preload("res://scripts/visual/marochny_mesh.gd")
var actor
var big: bool
var chest: Node3D
var head: Node3D
var weapon: Node3D
var shield: Node3D
var hinge: Node3D
var muzzle: Node3D
var arms: Array[Node3D] = []
var legs: Array[Node3D] = []
var hands: Array[Node3D] = []
var boots: Array[Node3D] = []
var clock := 0.0
var stride := 0.0
var effort := 0.0
var impact := 0.0
var flinch := 0.0
var death := 0.0
var finisher := false
var block := 1.0
var shove := 0.0

func build(owner_body: CharacterBody3D, heavy: bool) -> void:
	actor = owner_body
	big = heavy
	name = "MarkRig"
	actor.add_child(self)
	chest = M.joint(self,"Spine")
	M.coat(chest,big)
	var neck := Vector3(0,0.817,-0.102) if big else Vector3(0,0.66,-0.084)
	M.oval(chest,neck,Vector3(0.369,0.282,0.341) if big else Vector3(0.139,0.204,0.14),M.SKIN.darkened(0.15))
	head = M.face(chest,big)
	head.position = neck+Vector3(0,0.147,-0.057)
	for s in [-1,1]:
		var leg := M.joint(self,"Leg")
		legs.append(leg)
		var boot := M.joint(self,"Boot")
		boots.append(boot)
		var width := 0.21 if big else 0.15
		M.box(boot,Vector3(0,0.026,-0.057),Vector3(width,0.055,0.36),M.TAR)
		M.oval(boot,Vector3(0,0.084,-0.064),Vector3(width,0.133,0.355),M.LEATHER.darkened(0.33))
		M.rod(boot,Vector3.UP*0.072,Vector3.UP*0.21,width*0.47,M.LEATHER.darkened(0.26))
		var arm := M.joint(self,"Arm")
		arms.append(arm)
		var hand := M.joint(self,"Glove")
		hands.append(hand)
		M.oval(hand,Vector3.ZERO,Vector3(0.147,0.17,0.142) if big else Vector3(0.105,0.104,0.118),M.LEATHER)
		for finger in 3:
			M.oval(hand,Vector3(s*0.03,0.039-finger*0.038,-0.052),Vector3(0.081,0.036,0.061),M.CANVAS)
		var pants := Color("494945") if big else Color("3d4240")
		_segment(leg,0.156 if big else 0.103,0.121 if big else 0.078,pants)
		_segment(leg,0.126 if big else 0.081,0.09 if big else 0.06,pants.lightened(0.07))
		_segment(arm,0.161 if big else 0.096,0.111 if big else 0.074,Color("575447") if big else Color("4f584e"))
		_segment(arm,0.107 if big else 0.069,0.071 if big else 0.047,M.SKIN if big else M.CANVAS)
		M.box(leg.get_child(1),Vector3(0,0.19,-0.084 if big else -0.054),Vector3(width*0.8,0.36,0.069),M.LEATHER)
		M.rod(arm.get_child(1),Vector3.DOWN*0.73,Vector3.DOWN*0.91,0.086 if big else 0.058,M.LEATHER)
		M.rod(arm.get_child(0),Vector3.DOWN*0.56,Vector3.DOWN*0.77,0.138 if big else 0.09,M.RED if s<0 else M.CEMENT)
	if big:
		shield = M.shield(self)
		weapon = M.hammer(self)
	else:
		weapon = M.shotgun(self)
		hinge = weapon.get_node("Hinge")
		muzzle = M.joint(hinge,"Muzzle",Vector3(0,0,-0.5))
	pose(0)

func _segment(parent: Node3D, radius: float, end_radius: float, cloth: Color) -> void:
	var bone := M.joint(parent,"Bone")
	M.rod(bone,Vector3.ZERO,Vector3.DOWN,radius,cloth,end_radius)
	M.oval(bone,Vector3.ZERO,Vector3(2*radius,0.46,2*radius),cloth)

func _align(bone: Node3D, a: Vector3, b: Vector3) -> void:
	bone.position = a
	bone.quaternion = Quaternion(Vector3.DOWN,a.direction_to(b))
	bone.scale = Vector3(1,maxf(0.001,a.distance_to(b)),1)

# Equal two-link chain; project the bend pole onto the plane perpendicular to the limb.
func _solve(limb: Node3D, start: Vector3, end: Vector3, pole: Vector3, length: float) -> void:
	var axis := start.direction_to(end)
	var bend := (pole-axis*axis.dot(pole)).normalized()
	var mid := (start+end)*0.5 + bend*sqrt(maxf(0.0004,length*length-start.distance_squared_to(end)*0.25))
	_align(limb.get_child(0),start,mid)
	_align(limb.get_child(1),mid,end)

func _physics_process(dt: float) -> void:
	if actor.hall.inside and actor.visible and not DialogueManager.is_dialogue_active and not GameManager.is_game_over:
		pose(dt)

func pose(dt: float) -> void:
	clock += dt
	var speed := Vector2(actor.velocity.x,actor.velocity.z).length() if actor.hp>0 else 0.0
	stride += speed*dt*(4.65 if big else 5.75)
	effort = move_toward(effort,minf(1,speed/2.6),dt*8)
	flinch = maxf(0,flinch-dt*5)
	impact = maxf(0,impact-dt*(2.4 if big else 4.4))
	shove = maxf(0,shove-dt*2.8)
	var panic: bool = actor.hall.panic==actor
	var begging: bool = panic and actor.hall.mercy
	var breath := sin(clock*(4.8 if panic else (2.1 if big else 3.6)))
	var twitch := pow(maxf(0,sin(clock*3.7)),16)*sin(clock*37) if not big else 0.0
	var sway := sin(stride)*effort
	var hip := 0.953 if big else 0.895
	var prep := 0.0
	if actor.windup>0:
		prep = clampf(1.0-float(actor.windup)/((0.47 if panic else 0.83) if big else 0.42),0,1)
		finisher = is_instance_valid(actor.executing)
	var release := smoothstep(0.0,0.82,prep)
	if actor.hp<=0:
		death = minf(1,death+dt*1.45)
	var fall := smoothstep(0.12,0.92,death)
	rotation.x = -fall*1.52
	position.y = sin(fall*PI*0.5)*(0.41 if big else 0.24)
	chest.position = Vector3(sway*0.046,hip+absf(sway)*0.048+breath*0.013-0.13*death,0)
	chest.rotation = Vector3(-0.135-effort*0.09+flinch*0.17,0.09*sway,-0.048*sway)
	head.rotation = Vector3(0.113+breath*0.044+flinch*0.34,0.14*sin(clock*1.2)+twitch*0.31,(-0.083 if big else 0.09)+twitch*0.145)
	if begging:
		head.rotation.x -= 0.37
		chest.position.y -= 0.29
	if big:
		_pose_vasek(dt,release,prep,panic,begging)
	else:
		_pose_tolik(release,twitch,panic,begging)
	for j in 2:
		var s := -1 if j==0 else 1
		var phase := stride+j*PI
		var foot := boots[j]
		foot.position = Vector3(s*(0.219 if big else 0.132),maxf(0,sin(phase))*0.143*effort,cos(phase)*0.31*effort+s*0.06)
		foot.rotation.y = -s*0.12
		var pelvis := chest.position+Vector3(s*(0.161 if big else 0.105),0,0)
		_solve(legs[j],pelvis,foot.position+Vector3.UP*0.116,Vector3(s*0.23,0,-1),0.463 if big else 0.43)
		var shoulder := chest.transform*(Vector3(s*0.36,0.68,0) if big else Vector3(s*0.216,0.528,0))
		_solve(arms[j],shoulder,hands[j].position,Vector3(s*0.66,-0.85,0.4),0.399 if big else 0.355)

func _pose_vasek(dt: float, lift: float, prep: float, panic: bool, begging: bool) -> void:
	var strike := smoothstep(0.79,1.0,prep)
	var follow := maxf(impact,strike)
	var raised := lift*(1-strike)
	var guard := 1.0 if actor.hall.hostile else 0.69
	var desired := guard if actor.shield and not panic and actor.hp>0 else 0.0
	block = move_toward(block,desired,dt*5) if dt>0 else desired
	chest.rotation.y += 0.48*raised-0.42*follow
	chest.rotation.x += 0.16*raised-(0.48 if finisher else 0.25)*follow
	var reach := sin(shove*PI)*0.25
	shield.rotation = Vector3(0.08*block,lerpf(1.18,0.12,block),-0.15*(1-block))
	shield.position = chest.position+Vector3(-0.75+0.52*block,-0.035+0.26*block,-0.21-0.441*block-reach)
	hands[0].position = shield.transform*Vector3(0,0,0.205)
	var grip := Vector3(0.53,0.259,-0.391).lerp(Vector3(0.463,0.984,-0.256),raised)
	grip = grip.lerp(Vector3(0.17,0.076 if finisher else 0.37,-0.732),follow)
	if begging:
		grip = Vector3(0.5,-0.04,-0.31)
	weapon.position = chest.position+grip
	weapon.rotation = Vector3(-0.32+raised*1.31-(1.85 if finisher else 1.34)*follow,0.18+0.32*follow,-0.16+0.16*follow)
	if panic:
		weapon.rotation.z += sin(clock*10)*0.27
	hands[1].position = weapon.position

func _pose_tolik(lift: float, twitch: float, panic: bool, begging: bool) -> void:
	var reload_phase := clampf(1.0-float(actor.delay)/3.8,0,1) if actor.shells==0 else 0.0
	var opened := smoothstep(0.07,0.23,reload_phase)*(1-smoothstep(0.81,0.96,reload_phase))
	var aim := maxf(lift,impact)
	chest.rotation.x += impact*0.22-0.15*opened
	head.rotation.x -= opened*0.28
	weapon.position = chest.position+Vector3(0.124,0.275+0.23*aim,-0.448+impact*0.14)
	weapon.rotation = Vector3(-0.41*(1-aim)+impact*0.43+twitch*0.08+0.34*opened,0.18*(1-aim),0.12*opened)
	if panic:
		weapon.rotation.y += sin(clock*9)*0.32
	if begging:
		weapon.rotation.x = -1.25
	hinge.rotation.x = -opened*0.86
	hands[1].position = weapon.transform*Vector3(0,0,0.028)
	var support := weapon.transform*(hinge.transform*Vector3(0,-0.052,-0.102))
	var pouch := chest.transform*Vector3(-0.18,0.113,-0.144)
	var load_round := sin(clampf((reload_phase-0.18)/0.61,0,1)*TAU)
	support = support.lerp(pouch,opened*absf(load_round))
	if opened>0.7 and absf(load_round)<0.36:
		support = weapon.transform*Vector3(-0.05,0.092,-0.11)
	hands[0].position = Vector3(-0.4,1.65,-0.2) if begging else support

