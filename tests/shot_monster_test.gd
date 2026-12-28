extends Node3D

const SHOT := preload("res://scripts/combat/shot_effects.gd")
const VISUAL := preload("res://scripts/visual/actor_visual.gd")
var failures := 0

class Dummy extends StaticBody3D:
	var hp := 100
	func take_damage(amount: int) -> void:
		hp -= amount

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok: failures += 1

func _target(at: Vector3, size: Vector3, layer: int = 4) -> Dummy:
	var body := Dummy.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)
	body.position = at
	if DisplayServer.get_name() != "headless":
		var visual := MeshInstance3D.new()
		var cube := BoxMesh.new()
		cube.size = size
		visual.mesh = cube
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#4b4a40")
		visual.material_override = material
		body.add_child(visual)
	return body

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	if DisplayServer.get_name() != "headless":
		var camera := Camera3D.new()
		add_child(camera)
		camera.position = Vector3(5,4,4)
		camera.look_at(Vector3(0,.9,-.8))
		camera.current = true
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = 5.0
		var light := DirectionalLight3D.new()
		add_child(light)
		light.rotation_degrees = Vector3(-40,-35,0)
		light.light_energy = 0.8
		var world := WorldEnvironment.new()
		world.environment = Environment.new()
		world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		world.environment.ambient_light_color = Color("#56544e")
		world.environment.ambient_light_energy = 0.6
		add_child(world)
		var floor_mesh := MeshInstance3D.new()
		var slab := BoxMesh.new()
		slab.size = Vector3(12,.1,16)
		floor_mesh.mesh = slab
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#454139")
		floor_mesh.material_override = material
		add_child(floor_mesh)
		floor_mesh.position = Vector3(0,-.08,-6)
	var actor := load("res://scenes/player.tscn").instantiate() as PlayerController
	add_child(actor)
	actor.set_physics_process(false)
	actor.visual_pivot.rotation.y = 0
	var wide := _target(Vector3(0,0.9,-2.0),Vector3(2,2,0.3))
	await frames(5)
	EconomyManager.add_resource("ammo",10)
	await frames(2)
	var before := EconomyManager.get_amount("ammo")
	actor._try_attack()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/shot_effects_preview.png"))
	check(EconomyManager.get_amount("ammo")==before-1,"One ammo unit per pellet volley")
	check(wide.hp==100-actor.weapon_config.shot_damage,"All pellets on close target retain configured total damage")
	check(get_children().any(func(n): return str(n.name).begins_with("ShotEffects")), "Temporary visible flash and impact effects spawned")
	wide.queue_free()
	await frames(3)
	var left := _target(Vector3(-0.50,0.9,-12),Vector3(0.32,1.8,.25))
	var right := _target(Vector3(0.50,0.9,-12),Vector3(0.32,1.8,.25))
	var center := _target(Vector3(0,0.9,-12),Vector3(.25,1.8,.25))
	await frames(3)
	var result := SHOT.fire(actor, Vector3(0,.9,-20))
	check(result.size() >= 2 and center.hp < 100 and (left.hp<100 or right.hp<100),"Spread hits different targets in the same volley")
	var blocker := _target(Vector3(0,.9,-5),Vector3(4,2,.4),1)
	await frames(3)
	var sum_before := left.hp+right.hp+center.hp
	SHOT.fire(actor, Vector3(0,.9,-20))
	check(left.hp+right.hp+center.hp==sum_before and blocker.hp<100,"World geometry stops every pellet")
	await get_tree().create_timer(.65).timeout
	check(not get_children().any(func(n): return str(n.name).begins_with("ShotEffects")), "Shot particles and lights are freed")
	for key: String in ["lamp_lore","slime_lore","fused_lore","mushroom_lore","possessed_lore","mutant_lore"]:
		var sample := Node3D.new()
		add_child(sample)
		var skin := VISUAL.mount(sample,sample,[key,Color.WHITE,1.5])
		var good := skin!=null and skin._normalizer!=null
		if good:
			for role in ["idle","walk","run","attack","down"]:
				good=good and not str(skin._clips.get(role,"")).is_empty()
			skin.perform_attack()
			good=good and skin._animator.is_playing()
		check(good,"Animated Blender creature: "+key)
		if key == "slime_lore" and skin != null:
			var purple := false
			for mesh: MeshInstance3D in skin.find_children("*","MeshInstance3D",true,false):
				for i in mesh.mesh.get_surface_count():
					var mat := mesh.get_active_material(i) as StandardMaterial3D
					if mat != null and mat.resource_name.contains("viscous_purple"):
						purple = mat.albedo_color.b > mat.albedo_color.g and mat.albedo_color.r < 0.5
			check(purple,"Authored dark violet slime material retained")
		sample.queue_free()
		await get_tree().process_frame
	print("RESULT: ",failures," failures")
	get_tree().quit(failures)
