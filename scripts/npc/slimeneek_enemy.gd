class_name SlimeneekEnemy
extends CharacterBody3D

const SENSE := preload("res://scripts/npc/monster_senses.gd")
var contamination_damage: int = 8
var target: PlayerController
var _sense_left := 0.0
var _contact_left := 0.0
var _sound_left := 0.7

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("slimeneeks")
	SENSE.mount(self,"slime_lore","slime",Color("#788057"),0.65,0.36)
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, "Слизневик", 0.65)
	# Ordinary swing doors are props, not hermetic world geometry. Slime moves beneath them.
	for door in get_tree().get_nodes_in_group("hinge_doors"):
		if door is PhysicsBody3D:
			add_collision_exception_with(door)

func _physics_process(delta: float) -> void:
	if GameManager.is_game_over or DialogueManager.is_dialogue_active: return
	_sense_left -= delta
	_contact_left = maxf(0.0,_contact_left-delta)
	if _sense_left <= 0.0:
		_sense_left = 0.25
		target = null
		var best := INF
		for actor in SENSE.players(self,14.0):
			var distance := global_position.distance_to(actor.global_position)
			if distance < best and SENSE.clear(self,global_position+Vector3.UP*0.35,actor.global_position+Vector3.UP*0.35):
				target = actor
				best = distance
		if target != null and not target.has_meta("slime_advice"):
			target.set_meta("slime_advice",true)
			EconomyManager.status_message.emit("Слизневик неуязвим для пуль. [G] — применить химию вблизи.")
	if is_instance_valid(target):
		if global_position.distance_to(target.global_position) > 1.2:
			SENSE.walk(self,target.global_position,1.15,delta)
		else:
			SENSE.stop(self)
			if _contact_left <= 0.0 and SENSE.clear(self,global_position+Vector3.UP*0.35,target.global_position+Vector3.UP*0.35):
				_contact_left = 1.2
				target.add_contamination(contamination_damage)
				SENSE.attack(self,"slime_touch",-8.0)
	else: SENSE.stop(self)
	_sound_left -= delta
	if _sound_left <= 0.0:
		_sound_left = 4.0 if target == null else 1.6
		AudioManager.play_at("slime_crawl",global_position,-16.0,17.0)
	if not is_on_floor(): velocity.y -= 18.0*delta
	move_and_slide()

func take_damage(_amount: int) -> void:
	if _contact_left <= 0.0:
		AudioManager.play_at("slime_touch",global_position,-18.0,15.0)

func apply_fire_damage(amount: int) -> void:
	if amount <= 0 or is_queued_for_deletion(): return
	GameManager.register_kill()
	AudioManager.play_at("slime_dissolve",global_position,-5.0,20.0)
	queue_free()

func apply_chemical_damage(amount: int) -> void:
	apply_fire_damage(amount)
