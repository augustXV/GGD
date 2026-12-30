extends Node3D

const Fighter := preload("res://scripts/expedition/bath_fighter.gd")
const M := preload("res://scripts/visual/marochny_mesh.gd")
var inside := false
var hostile := false
var panic: Fighter
var mercy := false
var failures := 0

func verify(ok: bool, title: String) -> void:
	if not ok:
		failures += 1
	print("PASS: " if ok else "FAIL: ",title)

func capture(title: String) -> void:
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/"+title+".png"))

func _ready() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(0,1.42,5.28)
	camera.look_at(Vector3(0,1.23,0))
	camera.fov = 32
	camera.make_current()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2a3136")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ccd5e6")
	env.ambient_light_energy = 0.48
	camera.environment = env
	M.box(self,Vector3(0,-0.055,0),Vector3(20,0.1,15),Color("444343"))
	for i in 2:
		var light := DirectionalLight3D.new()
		add_child(light)
		light.rotation_degrees = Vector3(-44,32,0) if not i else Vector3(-26,-134,0)
		light.light_color = Color("ffdfbc") if not i else Color("aec4ce")
		light.light_energy = 1.42 if not i else 1.13
		light.shadow_enabled = i==0
	var v := Fighter.new()
	var t := Fighter.new()
	v.setup(self,"vasek",Vector3(-0.96,0,0))
	t.setup(self,"tolik",Vector3(1.05,0,0))
	v.rotation.y += 0.36
	t.rotation.y -= 0.55
	v.caption.hide()
	t.caption.hide()
	await capture("marochnye")
	var rest := v.rig.weapon.position
	v.windup = 0.22
	v.shield = false
	t.windup = 0.04
	for j in 15:
		v.rig.pose(0.016)
		t.rig.pose(0.016)
	verify(v.rig.weapon.position.y>rest.y+0.5,"Raised sledge")
	verify(t.rig.hands[1].position.distance_to(t.rig.weapon.position)<0.05,"Trigger hand attached")
	await capture("marochnye_attack")
	v.windup = 0
	t.windup = 0
	v.rig.impact = 1
	v.rig.pose(0)
	t.shells = 0
	t.delay = 2
	t.rig.pose(0)
	verify(v.rig.weapon.position.z<rest.z-0.2,"Hammer follows through")
	verify(t.rig.hinge.rotation.x< -0.8,"Barrels open to reload")
	await capture("marochnye_reload")
	t.shells = 2
	t.velocity = Vector3.FORWARD*3
	for i in 20:
		t.rig.pose(0.016)
	verify(t.rig.hinge.rotation.x==0 and t.rig.boots[0].position.y+t.rig.boots[1].position.y>0.01,"Closed breech and animated stride")
	print("MODELS RESULT: ",failures)
	get_tree().quit(failures)

