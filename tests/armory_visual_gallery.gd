extends Node3D
const MODEL := preload("res://scripts/visual/armory_weapon_model.gd")
const C := preload("res://scripts/combat/armory_catalog.gd")

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().quit(0)
		return
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("17201d")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e0dfcd")
	env.ambient_light_energy = 0.70
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.5
	cam.position = Vector3(0,0.04,3)
	add_child(cam)
	cam.make_current()
	var key := DirectionalLight3D.new()
	key.light_color = Color("f1deba")
	key.rotation_degrees = Vector3(-26,-32,0)
	key.light_energy = 1.7
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("98bdc9")
	fill.rotation_degrees = Vector3(25,148,0)
	fill.light_energy = 0.70
	add_child(fill)
	var catalog := C.catalog()
	for i in range(C.FAMILIES.size()+1):
		var family: String = C.FAMILIES.keys()[i % C.FAMILIES.size()]
		var gun := {"family":family,"maker":"Gallery artisan","parts":{}}
		for slot: String in C.SLOTS:
			var variant := 1 if (i + C.SLOTS.find(slot)) % 3 == 0 else 0
			gun.parts[slot] = catalog["%s_%s_%d" % [family,slot,variant]].duplicate()
			gun.parts[slot].hp = [100,82,66,38,20][(i+C.SLOTS.find(slot))%5]
		var model := MODEL.new()
		add_child(model)
		model.position = Vector3(-0.92 if i%2==0 else 0.92,0.89-0.57*floori(i/2.0),0)
		model.rotation = Vector3(-0.14,-1.30,-0.08)
		model.set_weapon(gun)
		if i==C.FAMILIES.size():
			model.set_exploded(0.76)
			model.scale=Vector3.ONE*0.72
		else:
			model.scale=Vector3.ONE*1.30
		var label := Label3D.new()
		label.text = C.FAMILIES[family][0] if i<C.FAMILIES.size() else "РАЗНЕСЁННЫЙ ВИД"
		label.font_size = 30
		label.pixel_size = 0.003
		label.modulate = Color("d4c290")
		label.position = model.position + Vector3(0,-0.21,0.4)
		add_child(label)
	for frame in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/armory_visual_gallery.png"))
	print("ARMORY GALLERY: screenshot saved")
	get_tree().quit(0)
