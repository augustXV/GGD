extends Node

var failures := 0
func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok: failures+=1

func _ready() -> void:
	call_deferred("_run")

func wait(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _run() -> void:
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await wait(20)
	EconomyManager.add_resource("fuel",60)
	for row in [["INDUSTRIAL","lampoviki","78531"],["CONTAMINATED","slimeneeks","78532"],["GREENHOUSE","mushroom_matriarchs","78533"],["ABANDONED","fused_mines","78534"]]:
		check(ExpeditionManager.start_expedition("deep",row[0],[],true,row[2],"",false), str(row[0])+" floor entry")
		await wait(30)
		var sector := ExpeditionManager.active_sector
		if not is_instance_valid(sector): break
		var mobs := get_tree().get_nodes_in_group(row[1])
		check(not mobs.is_empty() and int(sector.generation_stats.get("lore_monsters",0))>0, str(row[0])+" native lore creature")
		var actor := ExpeditionManager.squad_manager.get_active_leader()
		if not mobs.is_empty():
			var enemy := mobs[0] as CharacterBody3D
			var visual := enemy.get_node_or_null("ActorVisual") as ActorVisual
			var label := enemy.find_child("EnemyName",true,false) as Label3D
			var expected: String = {"lampoviki":"Ламповик","slimeneeks":"Слизневик","mushroom_matriarchs":"Грибница-Матка","fused_mines":"Сросшийся"}[row[1]]
			check(label != null and label.text == expected and not label.no_depth_test and label.global_position.y > enemy.global_position.y,"Correct lore name and depth test: "+expected)
			check(is_instance_valid(visual) and visual.model_key.ends_with("_lore"),str(row[1])+" authored model")
			check(enemy.collision_layer==4 and is_instance_valid(enemy.get_node_or_null("CollisionShape3D")),str(row[1])+" hit geometry")
			if DisplayServer.get_name()!="headless":
				enemy.set_physics_process(false)
				if not enemy is SrosshiesyaEnemy:
					enemy.rotation.y = -PI*0.75
				actor.set_physics_process(false)
				var rig := get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
				actor.global_position=enemy.global_position+Vector3(0,0,2.8)
				actor.visual_pivot.rotation.y=0
				actor.set_flashlight_enabled(true)
				for i in 5: rig.adjust_zoom(-1.5)
				await wait(90)
				await RenderingServer.frame_post_draw
				var path := "res://.godot/monster_" + str(row[1]) + ".png"
				get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path(path))
				actor.set_physics_process(true)
		ExpeditionManager.evacuate()
		await wait(10)
		if OS.get_cmdline_user_args().has("lamp_only"): break
	print("MONSTER FLOOR RESULT: ",failures," failures")
	get_tree().quit(failures)
