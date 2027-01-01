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
	for i: int in range(n): await get_tree().physics_frame

func _event(action: String, pressed := true) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	return event

func _dispatch(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _key(code: Key, pressed := true, echo := false) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	event.echo = echo
	return event

func _shots() -> int:
	var n := 0
	for gun: Dictionary in Armory.guns.values(): n += int(gun.shots)
	return n

func _aim(actor: PlayerController, at: Vector3) -> void:
	var direction := at - actor.global_position
	actor.visual_pivot.rotation.y = atan2(-direction.x,-direction.z)

func _frozen(preset: Dictionary) -> void:
	await lab.rebuild(preset)
	# Match the real Create / reset button: its DEV panel is closed before play.
	lab.panel.hide()
	for actor: PlayerController in lab.squad.members:
		actor.set_physics_process(false)
		(actor.get_node("SquadMateAI") as SquadMateAI).set_physics_process(false)
	for enemy: Node3D in lab.foes:
		if is_instance_valid(enemy): enemy.set_physics_process(false)

func _set_target(actor: PlayerController, enemy: Node3D) -> void:
	actor.position = Vector3(-3,0.05,0)
	enemy.position = Vector3(0,0.05,0)
	_aim(actor,enemy.global_position)

# The frozen fixture does not tick the AI's recognition or turning state.
func _wait_ai_action(ai: SquadMateAI, actor: PlayerController, enemy: Node3D, initial: int, gun: Dictionary) -> void:
	for i in 120:
		ai.awareness.track(actor,enemy,1.0/Engine.physics_ticks_per_second)
		ai._process_tactical_aim_and_combat(enemy,null)
		if int(gun.shots)>initial: return
		await frames(1)

func _run() -> void:
	lab = LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test:
		await get_tree().process_frame
	# Allow the real HUD viewports to finish their first GPU frames before reset.
	if DisplayServer.get_name()!="headless":
		for i: int in range(5): await RenderingServer.frame_post_draw
	await _frozen({"squad":2,"enemies":1,"ammo":24})
	var mgr: SquadManager = lab.squad
	var actor: PlayerController = mgr.members[0]
	var enemy: PossessedEnemy = lab.foes[0]
	var ai := actor.get_node("SquadMateAI") as SquadMateAI
	_set_target(actor,enemy)
	await frames(2)
	var first_before := _shots()
	actor._unhandled_input(_event("attack"))
	var before := _shots()
	check(before==first_before+1,"Initial player action executed")
	mgr.select_leader(1)
	ai._process_tactical_aim_and_combat(enemy,null)
	check(_shots()==before,"Player to AI switch cannot bypass attack interval")
	await _frozen({"squad":2,"enemies":1,"ammo":24})
	mgr = lab.squad
	actor = mgr.members[1]
	enemy = lab.foes[0]
	ai = actor.get_node("SquadMateAI") as SquadMateAI
	_set_target(actor,enemy)
	await frames(2)
	actor._physics_process(actor._attack_cooldown+0.001)
	first_before = _shots()
	var ai_gun := Armory.weapon(actor)
	var ai_shots: int = ai_gun.shots
	await _wait_ai_action(ai,actor,enemy,ai_shots,ai_gun)
	before = _shots()
	check(before==first_before+1,"Initial AI action executed")
	mgr.select_leader(1)
	actor._unhandled_input(_event("attack"))
	check(_shots()==before,"AI to player switch cannot bypass attack interval")

	await _frozen({"squad":2,"enemies":1,"kind":1,"ammo":24,"meds":3})
	mgr = lab.squad
	actor = mgr.members[0]
	var mate: PlayerController = mgr.members[1]
	var slime: SlimeneekEnemy = lab.foes[0]
	actor.position = Vector3(-3,0.05,0)
	slime.position = Vector3(-0.5,0.05,0)
	var crate := LootContainer.new()
	lab.arena.add_child(crate)
	crate.position = Vector3(-3,0,2)
	await frames(2)
	_dispatch(_key(KEY_G))
	var mate_ai := mate.get_node("SquadMateAI") as SquadMateAI
	check(EconomyManager.get_amount("meds")==2 and slime.is_queued_for_deletion(),"G uses existing chemistry once near eligible slime")
	check(mate_ai.interact_target!=crate,"G chemistry does not ALSO dispatch a search")
	_dispatch(_key(KEY_G,false))
	await frames(2)
	_dispatch(_key(KEY_G))
	check(mate_ai.interact_target==crate,"G search remains available without eligible slime")
	_dispatch(_key(KEY_G,false))
	await _frozen({"squad":2,"enemies":1,"kind":1,"ammo":24,"meds":0})
	mgr = lab.squad
	actor = mgr.members[0]
	mate = mgr.members[1]
	slime = lab.foes[0]
	actor.position = Vector3(-3,0.05,0)
	slime.position = Vector3(-0.5,0.05,0)
	crate = LootContainer.new()
	lab.arena.add_child(crate)
	crate.position = Vector3(-3,0,2)
	await frames(2)
	_dispatch(_key(KEY_G))
	check(not slime.is_queued_for_deletion() and (mate.get_node("SquadMateAI") as SquadMateAI).interact_target!=crate,"Eligible chemistry with empty resource does not fall through to search")
	_dispatch(_key(KEY_G,false))

	await _frozen({"squad":2,"enemies":0,"ammo":24})
	mgr = lab.squad
	actor = mgr.members[0]
	mate = mgr.members[1]
	# Active cooldown is frozen by this controlled fixture. Press/release events are real input.
	await get_tree().process_frame
	await get_tree().process_frame
	var card: Control = lab.hud._squad_widget._card_nodes[1].card
	var ui_crate := LootContainer.new()
	ui_crate.loot_items = {"ammo":1}
	lab.arena.add_child(ui_crate)
	ui_crate.position = mate.position + Vector3(1,0,0)
	mate._set_current_interactable(ui_crate)
	before = _shots()
	for i: int in range(25):
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.pressed = true
		mouse.position = card.get_global_rect().get_center()
		mouse.global_position = mouse.position
		get_viewport().push_input(mouse,true)
		var up := InputEventMouseButton.new()
		up.button_index = MOUSE_BUTTON_LEFT
		up.position = mouse.position
		up.global_position = mouse.position
		get_viewport().push_input(up,true)
	print("UI observed card=",card.get_global_rect()," viewport=",get_viewport().get_visible_rect()," shots=",_shots()-before," leader=",mgr.leader_index)
	check(_shots()==before and mgr.get_active_leader()==mate and not ui_crate.is_looted,"25 real HUD clicks select leader without attacks or interactions")
	lab.hud._bind_player(mate)
	await get_tree().process_frame
	var action_button: Button = lab.hud._action
	var ui_mouse := InputEventMouseButton.new()
	ui_mouse.button_index = MOUSE_BUTTON_LEFT
	ui_mouse.pressed = true
	ui_mouse.position = action_button.get_global_rect().get_center()
	ui_mouse.global_position = ui_mouse.position
	var ammo_before := EconomyManager.get_amount("ammo")
	get_viewport().push_input(ui_mouse,true)
	var ui_release := InputEventMouseButton.new()
	ui_release.button_index = MOUSE_BUTTON_LEFT
	ui_release.position = ui_mouse.position
	ui_release.global_position = ui_release.position
	get_viewport().push_input(ui_release,true)
	check(ui_crate.is_looted and EconomyManager.get_amount("ammo")==ammo_before+1 and _shots()==before,"Actual HUD interaction resolves once without attack")
	before = _shots()
	# No world click may leak through when paused, dialog-blocked, or released.
	for i: int in range(25):
		DialogueManager.is_dialogue_active = true
		_dispatch(_event("attack"))
		_dispatch(_event("attack",false))
	DialogueManager.is_dialogue_active = false
	check(_shots()==before,"25 dialogue-blocked input attempts do nothing")
	before = _shots()
	get_tree().paused = true
	for i: int in range(25):
		_dispatch(_event("attack"))
		_dispatch(_event("attack",false))
	get_tree().paused = false
	check(_shots()==before,"25 paused input attempts do nothing")
	before = _shots()
	for i: int in range(25):
		_dispatch(_event("attack",false))
	check(_shots()==before,"25 release-only inputs do nothing")
	_dispatch(_event("attack"))
	await get_tree().process_frame
	var held_shots := _shots()
	check(held_shots==before+1,"One held press executes one action")
	mate.set_physics_process(true)
	await frames(ceili(mate._attack_cooldown*Engine.physics_ticks_per_second)+5)
	mate.set_physics_process(false)
	check(_shots()==held_shots and mate._attack_cooldown<=0.0,"Held press does not repeat after interval expires")
	_dispatch(_event("attack",false))

	await _frozen({"squad":2,"enemies":1,"ammo":24})
	mgr = lab.squad
	actor = mgr.members[0]
	mate = mgr.members[1]
	enemy = lab.foes[0]
	_set_target(actor,enemy)
	await frames(2)
	var initial := _shots()
	actor.is_input_locked = true
	actor._unhandled_input(_event("attack"))
	check(_shots()==initial,"Locked actor refuses player input")
	actor.is_input_locked = false
	actor.set_meta("monster_stunned",true)
	actor._unhandled_input(_event("attack"))
	check(_shots()==initial,"Stunned actor refuses player input")
	actor.remove_meta("monster_stunned")
	actor.is_carrying_heavy = true
	actor._unhandled_input(_event("attack"))
	check(_shots()==initial,"Carrier refuses attack")
	actor.is_carrying_heavy = false
	actor._unhandled_input(_event("attack"))
	check(_shots()==initial+1,"One valid input accepted")
	for i: int in range(100):
		mgr.select_leader(1)
		(actor.get_node("SquadMateAI") as SquadMateAI)._process_tactical_aim_and_combat(enemy,null)
		mgr.select_leader(0)
		actor._unhandled_input(_event("attack"))
	check(_shots()==initial+1,"100 rapid switches cannot create extra actions")
	# Explicit typed rejection and the same actor-owned interval survive equipment swaps.
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.COOLDOWN,"Typed cooldown refusal")
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,enemy.position)==PlayerController.AttackResult.NOT_OWNER,"Leader denies AI ownership")
	var cooldown: float = actor._attack_cooldown
	check(is_equal_approx(cooldown,actor.weapon_config.fire_cooldown),"Player cadence unchanged")
	var other_gun := Armory.weapon(mate)
	check(Armory.assign(other_gun.id,Armory.owner_name(actor)),"Existing equipment assignment")
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.COOLDOWN and _shots()==initial+1,"Equipment swap does not reset actor interval")
	# Controlled single physics tick, not wall-clock sleep; both controllers share it.
	actor.is_input_locked = true
	actor._physics_process(cooldown+0.001)
	actor.is_input_locked = false
	check(actor.attack_block_reason(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.READY,"One actor tick releases old cooldown")
	check(_shots()==initial+1,"Rejected input was not queued")
	var recursive_results: Array[int] = []
	var reenter := func(_r: Dictionary):
		recursive_results.append(actor.request_attack(PlayerController.AttackSource.PLAYER))
	EconomyManager.resources_changed.connect(reenter)
	var accepted := actor.request_attack(PlayerController.AttackSource.PLAYER)
	EconomyManager.resources_changed.disconnect(reenter)
	check(accepted==PlayerController.AttackResult.RANGED and recursive_results.size()==1 and recursive_results[0]==PlayerController.AttackResult.BUSY and _shots()==initial+2,"Reentrant resource notification cannot double commit")
	# Reload and interruption stay in Armory; the actor does not queue a retry.
	var gun := Armory.weapon(actor)
	actor._unhandled_input(_key(KEY_R))
	check(gun.wait>0.0,"Real reload input retains Armory service")
	actor.is_input_locked = true
	actor._physics_process(actor._attack_cooldown+0.001)
	actor.is_input_locked = false
	if gun.wait<=0:
		# Use a controlled service-in-progress fixture only if the existing
		# reload is shorter than the interval and no longer overlaps.
		gun.wait = 0.5
	before = _shots()
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.UNAVAILABLE and _shots()==before,"Service-in-progress rejects without spending")
	actor.is_input_locked = true
	actor._physics_process(gun.wait+0.001)
	actor.is_input_locked = false
	check(_shots()==before,"Service completion does not execute rejected input")
	actor.set_meta("fused_grabbed_by",7)
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.BLOCKED,"Grab interrupts new intent")
	actor.remove_meta("fused_grabbed_by")
	DialogueManager.is_dialogue_active = true
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.BLOCKED and mate.request_attack(PlayerController.AttackSource.SQUAD_AI,enemy.position)==PlayerController.AttackResult.BLOCKED,"Dialogue blocks both controllers")
	DialogueManager.is_dialogue_active = false
	get_tree().paused = true
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.BLOCKED,"Paused direct request blocked")
	get_tree().paused = false
	await _frozen({"squad":2,"enemies":1,"ammo":24})
	mgr = lab.squad
	actor = mgr.members[1]
	enemy = lab.foes[0]
	_set_target(actor,enemy)
	await frames(2)
	actor._physics_process(actor._attack_cooldown+0.001)
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,enemy.position+Vector3.UP*0.9)==PlayerController.AttackResult.RANGED,"AI accepted intent")
	check(is_equal_approx(actor._attack_cooldown,actor.weapon_config.fire_cooldown*1.45),"AI cadence multiplier unchanged")
	actor.take_damage(999)
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,enemy.position)==PlayerController.AttackResult.BLOCKED,"Downed actor refuses new intent")
	ExpeditionManager.squad_manager = null
	ExpeditionManager.is_expedition_active = false
	lab.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	print("Fight action-state: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
