class_name LampovikEnemy
extends CharacterBody3D

const SENSE := preload("res://scripts/npc/monster_senses.gd")
var current_hp := 65
var target: PlayerController
var _sense_left := 0.0
var _sound_left := 0.4
var _attack_left := 0.0
var _charge_target: PlayerController
var _charge_left := 0.0
var _scared: Dictionary = {}

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("lampoviki")
	SENSE.mount(self,"lamp_lore","lamp",Color("#a9ac84"),1.45,0.55)
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, "Ламповик", 1.45)

func sense() -> void:
	target = null
	var best := INF
	for actor in SENSE.players(self,16.0):
		var distance := actor.global_position.distance_to(global_position)
		if actor.resident_data != null and actor.resident_data.default_dialogue_id == "vitya_intro" and distance < 13.0 and not _scared.has(actor.get_instance_id()) and SENSE.clear(self,global_position+Vector3.UP,actor.global_position+Vector3.UP):
			_scared[actor.get_instance_id()] = true
			SENSE.fear(actor,18)
			SENSE.temporary_lock(actor,"monster_stunned",1.5)
			actor.set_flashlight_enabled(false)
			EconomyManager.status_message.emit("Витя: «Тише... стекло звенит. Гасите фонари!»")
		var glow := distance<4.5 and actor.flashlight.is_visible_in_tree() and actor.flashlight.light_energy>0 and SENSE.clear(self,actor.flashlight.global_position,global_position+Vector3.UP*0.95)
		var sector := ExpeditionManager.active_sector
		if not glow and distance<10 and sector and sector.lighting:
			glow = sector.lighting.lit(actor.global_position) and SENSE.clear(self,global_position+Vector3.UP,actor.global_position+Vector3.UP)
		if distance < best and (glow or SENSE.beam_hits(self,actor,global_position+Vector3.UP*0.95)):
			target = actor
			best = distance

func _physics_process(delta: float) -> void:
	if GameManager.is_game_over or DialogueManager.is_dialogue_active: return
	_sense_left -= delta
	_attack_left = maxf(0.0,_attack_left-delta)
	if _sense_left <= 0.0:
		_sense_left = 0.08
		sense()
		if is_instance_valid(target) and target != _charge_target:
			AudioManager.play_at("lamp_charge", global_position,-7.0,25.0)
		if is_instance_valid(target):
			_charge_target = target
			_charge_left = 0.8
	_charge_left -= delta
	_sound_left -= delta
	if _sound_left <= 0.0:
		_sound_left = 4.0+float(get_instance_id()%3)
		AudioManager.play_at("lamp_presence",global_position,-13.0,22.0)
	if _charge_left > 0.0 and is_instance_valid(_charge_target) and _charge_target.current_hp > 0:
		var victim := _charge_target
		var distance := global_position.distance_to(victim.global_position)
		if not SENSE.clear(self,global_position+Vector3.UP,victim.global_position+Vector3.UP):
			_charge_left = 0.0
			SENSE.stop(self)
		elif distance > 1.4:
			SENSE.walk(self,victim.global_position,6.5,delta)
		else:
			SENSE.stop(self)
			if _attack_left <= 0.0:
				_attack_left = 2.0
				SENSE.attack(self,"lamp_shock")
				victim.take_damage(15)
				SENSE.temporary_lock(victim,"monster_stunned",1.2)
				SENSE.temporary_lock(victim,"flashlight_disabled",8.0)
				victim.set_flashlight_enabled(false)
				EconomyManager.status_message.emit("Разряд Ламповика! Фонарь временно не работает.")
	else:
		_charge_target = null
		SENSE.stop(self)
	if not is_on_floor(): velocity.y -= 18.0*delta
	move_and_slide()

func take_damage(amount: int) -> void:
	if is_queued_for_deletion() or amount <= 0: return
	current_hp -= amount
	if current_hp <= 0:
		SENSE.attack(self,"lamp_shock",-10.0)
		GameManager.register_kill()
		queue_free()
	else:
		AudioManager.play_at("enemy_hit",global_position,-10.0,20.0)
		var skin := get_node_or_null("ActorVisual") as ActorVisual
		if skin != null: skin.react_to_hit()

func combat_readability() -> int:
	if DialogueManager.is_dialogue_active or GameManager.is_game_over: return 0
	if _attack_left > 0.0: return 2
	if _charge_left > 0.0 and is_instance_valid(_charge_target): return 1
	return 0
