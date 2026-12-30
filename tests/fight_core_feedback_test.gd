extends Node
const LAB := preload("res://scenes/dev_fight.tscn")
var lab: Node
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func frames(n: int) -> void:
	for i in range(n): await get_tree().physics_frame
	await get_tree().process_frame

func _run() -> void:
	lab = LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test: await get_tree().process_frame
	await lab.rebuild({"squad":3,"enemies":1,"ammo":10,"meds":3})
	lab.panel.hide()
	var actor: PlayerController = lab.squad.members[0]
	var mate: PlayerController = lab.squad.members[1]
	var carrier: PlayerController = lab.squad.members[2]
	var enemy: PossessedEnemy = lab.foes[0]
	var hud: HudController = lab.hud
	for member: PlayerController in lab.squad.members:
		member.set_physics_process(false)
		member.get_node("SquadMateAI").set_physics_process(false)
	enemy.set_physics_process(false)
	actor.position = Vector3(-3,0.05,0)
	mate.position = Vector3(-7,0.05,4)
	carrier.position = Vector3(-7,0.05,2)
	enemy.position = Vector3(0,0.05,0)
	actor.visual_pivot.rotation.y = -PI/2
	await frames(3)
	var before := enemy.current_hp
	var ammo := EconomyManager.get_amount("ammo")
	var id := actor.attack_action_id
	var events: Array = []
	actor.attack_feedback.connect(func(result: int, reason: int, contact: bool): events.append([result,reason,contact]))
	# Click before the next rotation tick, while facing 90 degrees away.
	actor.visual_pivot.rotation.y = 0.0
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var at := enemy.global_position
	at.y = actor.visual_pivot.global_position.y
	click.position = actor.camera_rig.get_active_camera().unproject_position(at)
	var motion := InputEventMouseMotion.new()
	motion.position = click.position
	get_viewport().push_input(motion, true)
	actor._unhandled_input(click)
	check(actor.last_attack_result == PlayerController.AttackResult.RANGED and (-actor.visual_pivot.global_basis.z).dot(Vector3.RIGHT) > 0.999, "Immediate cursor aim")
	check(hud._pulse > 0.0 and hud._mark == PlayerController.ShotContact.TARGET, "Contact reticle pulse")
	check(enemy.current_hp < before and EconomyManager.get_amount("ammo")==ammo-1 and actor.attack_action_id==id+1 and events.size()==1 and events[0][2],"Actual hit/resource/ID and one presentation")
	check(hud.ammo_lbl.text.contains("Попадание"),"Visible contact notice")
	var visual := enemy.get_node("ActorVisual") as ActorVisual
	check(visual._hit_left>0.0,"Actual damage triggers local target flinch")
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.COOLDOWN and events.size()==1,"Cooldown cannot duplicate feedback or action")
	hud._update_reticle(0.0)
	check(hud._reticle.is_visible_in_tree() and hud._reticle.position.distance_to(click.position) < 1.0, "Reticle follows the cursor %s / %s visible=%s hover=%s" % [hud._reticle.position, click.position, hud._reticle.visible, get_viewport().gui_get_hovered_control()])
	if DisplayServer.get_name() != "headless" and "--fight-feedback-capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://.godot/aim-contact.png")
	print("RESOLVE_DELTA: ", before-enemy.current_hp, " ammo=", EconomyManager.get_amount("ammo"), " id=", actor.attack_action_id)
	actor._attack_cooldown=0
	actor.visual_pivot.rotation.y=PI/2
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.RANGED and hud.ammo_lbl.text.contains("Препятствие") and not events[-1][2],"Range wall differs from target")
	actor._attack_cooldown=0
	var reach := actor.weapon_config.fire_range
	Armory.weapon(actor).stats.reach = 0.5
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.RANGED and hud.ammo_lbl.text.contains("Мимо цели") and not events[-1][2],"Open miss differs from cover")
	actor.weapon_config.fire_range = reach
	hud._update_reticle(0.3)
	check(hud._pulse == 0.0, "Reticle returns to rest")
	actor._attack_cooldown=0
	var gun := Armory.weapon(actor)
	gun.wait=1.0
	ammo=EconomyManager.get_amount("ammo")
	id=actor.attack_action_id
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.UNAVAILABLE and hud.ammo_lbl.text.contains("Обслуживание") and EconomyManager.get_amount("ammo")==ammo and actor.attack_action_id==id,"Refusal has reason and no spend/commit")
	check(AudioManager._pool.any(func(p): return p.get_meta("cue","")=="ui_cancel"),"Refusal selects existing audio cue")
	gun.wait=0.0
	hud._refresh_weapon()
	check(hud.ammo_lbl.text.contains("Готово"),"Service completion is readable")
	EconomyManager.add_resource("ammo",-EconomyManager.get_amount("ammo"))
	check(hud.ammo_lbl.text.contains("Нет патронов"),"Live empty reserve state")
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.MELEE and hud.ammo_lbl.text.contains("Ближний бой") and hud.ammo_lbl.text.contains("Нет патронов"),"Existing melee fallback identified distinctly")
	enemy.position = actor.position + Vector3.RIGHT * 1.2
	actor.set_flashlight_enabled(false)
	await frames(2)
	enemy._state = PossessedEnemy.State.CHASE_TARGET
	enemy._target_entity = actor
	enemy._look_left = 0.25
	enemy._attack_timer = 0.0
	enemy._physics_process(1.0/60)
	await frames(2)
	var nameplate := enemy.find_child("EnemyName",true,false) as Label3D
	check(nameplate.text.contains("АТАКА") and not nameplate.no_depth_test,"Warning visible with existing depth occlusion")
	for i in range(20): enemy._physics_process(1.0/60)
	await frames(2)
	check(nameplate.text.contains("ПАУЗА"),"Recovery distinct from warning")
	enemy._attack_timer=0.0
	enemy._physics_process(1.0/60)
	enemy._cancel_windup()
	await frames(2)
	check(not nameplate.text.contains("АТАКА"),"Cancelled warning is not stale")
	mate.take_damage(999)
	await frames(2)
	var card: Dictionary = hud._squad_widget._card_nodes[1]
	check(card.status.visible and card.status.text.contains("РАНЕН") and card.status.text.contains("90"),"Downed status and countdown directly visible")
	var ai := mate.get_node("SquadMateAI") as SquadMateAI
	check(ai.try_stabilize(actor),"Existing stabilization")
	await frames(2)
	check(card.status.text.contains("СТАБ.") and card.status.text.contains("150"),"Stabilization updates visible timer")
	check((carrier.get_node("SquadMateAI") as SquadMateAI).pickup_downed_mate(mate),"Existing carry")
	await frames(2)
	check(card.status.text.contains("НЕСУТ"),"Carrying visible")
	lab.squad.select_leader(2)
	await frames(2)
	check(hud.player==carrier and hud._feedback_text.is_empty() and hud._pulse == 0.0,"Leader switch clears stale feedback")
	check(is_equal_approx(Engine.time_scale,1.0),"No global hitstop")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		check(img!=null and not img.is_empty(),"Real GPU frame rendered")
		if "--fight-feedback-capture" in OS.get_cmdline_user_args(): img.save_png("res://.godot/fight-stage6-review.png")
	ExpeditionManager.squad_manager=null
	ExpeditionManager.is_expedition_active=false
	lab.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.7).timeout
	print("Fight feedback: ", failures, " failures")
	get_tree().quit(1 if failures else 0)
