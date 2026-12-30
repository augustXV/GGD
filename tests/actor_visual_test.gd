extends Node

const VISUAL := preload("res://scripts/visual/actor_visual.gd")
var failed := 0
func _ready() -> void:
	call_deferred("_run")
func check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok:
		failed += 1
func wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame

func check_run(player: PlayerController, rig: Skeleton3D) -> void:
	var start := player.global_position
	player.set_physics_process(false)
	var feet := [Vector3.ZERO, Vector3.ZERO]
	var right := rig.find_bone("Foot.R")
	var left := rig.find_bone("Foot.L")
	var record := func():
		feet[0] = rig.to_global(rig.get_bone_global_pose(right).origin)
		feet[1] = rig.to_global(rig.get_bone_global_pose(left).origin)
	rig.skeleton_updated.connect(record)
	for speed: float in [5.0, 8.25]:
		player.velocity = -player.visual_pivot.global_basis.z * speed
		var previous := feet.duplicate()
		var samples := [0, 0]
		var slip := 0.0
		for frame in 64:
			# Replay 60 Hz travel independently of the test machine's render rate.
			player.global_position += player.velocity / 60.0
			await get_tree().process_frame
			for i in 2:
				if frame > 15 and maxf(feet[i].y, previous[i].y) - start.y < 0.133:
					var drift: Vector3 = feet[i] - previous[i]
					slip = maxf(slip, Vector2(drift.x, drift.z).length())
					samples[i] += 1
				previous[i] = feet[i]
		check(samples.min() >= 3 and slip < 0.003, "Run %.2f m/s: contacts %s, max drift %.3f mm" % [speed, samples, slip * 1000])
	rig.skeleton_updated.disconnect(record)
	player.global_position = start
	player.velocity = Vector3.ZERO
	player.set_physics_process(true)

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await wait_frames(30)
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var player_skin := player.get_node_or_null("VisualPivot/ActorVisual") as ActorVisual
	check(player_skin != null and player_skin.model_key == "upravdom" and player_skin.is_textured, "Main player uses the painted Superintendent")
	if player_skin != null:
		for role in ["idle", "walk", "run", "attack", "down", "crouch", "crouch_walk"]:
			check(not str(player_skin._clips.get(role, "")).is_empty(), "Superintendent animation: " + role)
		var weapon := player_skin.get_node_or_null("HeldWeaponVisual")
		check(weapon != null and weapon.hand >= 0 and weapon.palm_tip >= 0, "Weapon tracks the right palm and knuckle")
		player.set_crouching(true)
		await wait_frames(5)
		check(player_skin._last_clip == "Crouch" and is_equal_approx(player_skin.scale.y, 1.0), "Crouch bends the rig without scaling")
		Input.action_press("move_forward")
		await wait_frames(10)
		Input.action_release("move_forward")
		check(player_skin._last_clip == "CrouchWalk", "Movement in crouch uses the low gait")
		player.set_crouching(false)
		await check_run(player, weapon.skeleton)
	check(player_skin != null and not player.get_node("MeshInstance3D").visible, "Imported uniform and no old capsule")
	var residents := get_tree().get_nodes_in_group("residents")
	var good := 0
	for resident: ResidentController in residents:
		var skin := resident.get_node_or_null("ActorVisual") as ActorVisual
		if skin != null and skin.model_key == VISUAL.person(resident.data)[0] and not resident.get_node("MeshInstance3D").visible:
			good += 1
	check(good == residents.size(), "All base residents have role-matched models (%d/%d)" % [good, residents.size()])
	check(VISUAL.PERSONS.size() == 26, "All 26 named roles have individual skin profiles")
	var sample := Node3D.new()
	main.add_child(sample)
	var keys := ["warden", "scavenger", "guard", "woman_survivor", "male_a", "male_b", "male_c", "male_d", "female_a", "female_b", "female_c", "female_d", "worker", "hoodie", "possessed", "mutant", "fused", "infected", "slime", "mushroom", "lamp", "swat", "hazmat", "human_possessed"]
	var valid := 0
	var animations := 0
	var textured := 0
	for key: String in keys:
		var skin := VISUAL.mount(sample, sample, [key, Color.WHITE, 1.75])
		if skin != null and skin._normalizer != null:
			valid += 1
			if not str(skin._clips.get("idle", "")).is_empty():
				animations += 1
			if skin.is_textured:
				textured += 1
			skin.queue_free()
			await get_tree().process_frame
	check(valid == keys.size(), "All downloaded GLBs instantiate (%d/%d)" % [valid, keys.size()])
	check(animations == keys.size(), "All models have detected idle animation (%d/%d)" % [animations, keys.size()])
	check(textured >= 5, "Textured atlases present")
	sample.queue_free()
	# Test actual animated walking, not just asset import.
	player.global_position = Vector3(0, 0.4, 0)
	Input.action_press("move_forward")
	await wait_frames(25)
	Input.action_release("move_forward")
	check(player_skin != null and player_skin._last_clip == player_skin._clips.get("walk", "") or player_skin._last_clip == player_skin._clips.get("run", ""), "Player movement plays walk or run animation")
	if DisplayServer.get_name() != "headless":
		player.global_position = Vector3(0, 0.4, 0)
		var i := 0
		for resident: ResidentController in residents:
			if i >= 6:
				break
			resident.global_position = Vector3(-3.5 + float(i % 3) * 3.0, 0.4, -2.5 + float(i / 3) * 3.0)
			resident.set_physics_process(false)
			i += 1
		await wait_frames(50)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/characters_base_preview.png"))
	var base_map := player.get_parent()
	var enemy := load("res://scenes/enemy_possessed.tscn").instantiate() as PossessedEnemy
	base_map.add_child(enemy)
	enemy.global_position = Vector3(2,0.4,1)
	var enemy_skin := enemy.get_node_or_null("ActorVisual") as ActorVisual
	var possessed_name := enemy.find_child("EnemyName",true,false) as Label3D
	check(possessed_name!=null and possessed_name.text=="Одержимый" and not possessed_name.no_depth_test,"Possessed nameplate")
	check(enemy_skin != null and enemy_skin.model_key in ["possessed_lore", "human_possessed", "infected"], "Actual possessed enemy uses original textured model")
	enemy.set_physics_process(false)
	var enemies: Array[Node3D] = [enemy]
	for type in range(3):
		var physical := load("res://scenes/enemy_physics.tscn").instantiate() as PhysicalEnemy
		physical.enemy_type = type
		base_map.add_child(physical)
		physical.global_position = Vector3(float(type) * 2 - 3, 0.4, 3.5)
		physical.set_physics_process(false)
		enemies.append(physical)
		var enemy_name := physical.find_child("EnemyName",true,false) as Label3D
		check(enemy_name!=null and enemy_name.text==["Мутант","Шатун","Ликвидатор"][type] and not enemy_name.no_depth_test,"Physical enemy name "+str(type))
		check(physical.get_node_or_null("ActorVisual") != null and not physical.get_node("MeshInstance3D").visible, "Physical enemy type %d visual" % type)
	var dormant := ["lampovik_enemy", "mushroom_matriarch_enemy", "slimeneek_enemy", "srosshiesya_enemy"]
	for type: String in dormant:
		var npc := CharacterBody3D.new()
		npc.set_script(load("res://scripts/npc/" + type + ".gd"))
		base_map.add_child(npc)
		check(npc.get_node_or_null("ActorVisual") != null, type + " visual")
		npc.queue_free()
	if DisplayServer.get_name() != "headless":
		await wait_frames(15)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/characters_enemies_preview.png"))
	for npc in enemies:
		npc.queue_free()
	EconomyManager.add_resource("fuel", 30)
	var d: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	check(ExpeditionManager.start_destination(str(d.floor_number)), "Raid enters with real character visuals")
	await wait_frames(20)
	var squad := ExpeditionManager.squad_manager
	var good_squad := 0
	check(player in squad.members and player.get_node_or_null("VisualPivot/ActorVisual") == player_skin, "The Superintendent keeps his model on expedition")
	for member: PlayerController in squad.members:
		var skin := member.get_node_or_null("VisualPivot/ActorVisual") as ActorVisual
		if skin != null and skin.model_key == VISUAL.person(member.resident_data, member.resident_data == null)[0]:
			good_squad += 1
	check(good_squad == squad.members.size(), "All squad members retain their character identity")
	while ExpeditionManager.active_sector.nav_region.is_baking():
		await get_tree().process_frame
	var active := ExpeditionManager.active_sector
	var trades := 0
	for marker in active.find_children("*","ActorVisual",true,false):
		if marker.actor.is_in_group("field_encounters"):
			trades += 1
	check(ExpeditionManager.is_expedition_active, "Raid remains playable with new visuals")
	if DisplayServer.get_name() != "headless":
		await wait_frames(40)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/characters_raid_preview.png"))
	ExpeditionManager.evacuate()
	await wait_frames(2)
	print("ACTOR VISUAL RESULT: ", failed, " failures")
	get_tree().quit(failed)
