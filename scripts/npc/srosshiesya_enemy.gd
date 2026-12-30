class_name SrosshiesyaEnemy
extends CharacterBody3D

const SENSE := preload("res://scripts/npc/monster_senses.gd")
var grabbed: bool = false
var grab_target: PlayerController
var _sense_left := 0.0
var _damage_left := 0.0
var _sound_left := 2.0
var _recovery := 0.0
var _solo_grab_left := 8.0
var _dead := false

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("fused_mines")
	SENSE.mount(self,"fused_lore","fused",Color("#a99691"),1.5,0.38,true)
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, "Сросшийся", 1.5)

func _physics_process(delta: float) -> void:
	if _dead or GameManager.is_game_over or DialogueManager.is_dialogue_active: return
	_recovery = maxf(0.0,_recovery-delta)
	_sense_left -= delta
	_damage_left -= delta
	_sound_left -= delta
	if _sound_left <= 0.0:
		_sound_left = 6.0+float(get_instance_id()%3)
		AudioManager.play_at("fused_scrape",global_position,-15.0,17.0)
	if grabbed:
		if not is_instance_valid(grab_target) or grab_target.current_hp <= 0 or global_position.distance_to(grab_target.global_position)>2.7:
			release()
		elif _damage_left <= 0.0:
			_damage_left = 1.0
			var victim := grab_target
			victim.add_contamination(2)
			victim.take_damage(3)
			# Damage may synchronously release the grab when the victim goes DOWNED.
			if is_instance_valid(victim) and not victim.is_queued_for_deletion():
				SENSE.fear(victim,3)
		if grabbed and SENSE.players(self,10000.0).size() < 2:
			_solo_grab_left -= delta
			if _solo_grab_left <= 0.0:
				EconomyManager.status_message.emit("Боец вырвался из рук Сросшегося, получив травмы.")
				release()
	if _sense_left > 0.0: return
	_sense_left = 0.15
	for actor in SENSE.players(self,13.0):
		if SENSE.beam_hits(self,actor,global_position+Vector3.UP*0.9):
			if grabbed:
				release()
				_recovery = 3.5
				AudioManager.play_at("fused_scrape",global_position,-6.0,18.0)
			return
	if not grabbed and _recovery <= 0.0:
		for actor in SENSE.players(self,1.65):
			if try_grab(actor): break

func try_grab(actor: PlayerController) -> bool:
	if not is_instance_valid(actor) or not actor.is_combat_available() or grabbed or _dead or _recovery > 0.0 or actor.flashlight.visible or actor.has_meta("fused_grabbed_by") or global_position.distance_to(actor.global_position)>1.75:
		return false
	if actor.resident_data != null and actor.resident_data.ignore_fused_mines:
		return false
	if not SENSE.clear(self,global_position+Vector3.UP*0.9,actor.global_position+Vector3.UP*0.9):
		return false
	grabbed = true
	grab_target = actor
	actor.set_meta("fused_grabbed_by",get_instance_id())
	actor.velocity = Vector3.ZERO
	_damage_left = 0.8
	_solo_grab_left = 8.0
	SENSE.attack(self,"fused_grab")
	EconomyManager.status_message.emit("Сросшийся схватил бойца. Напарник может ударить или направить луч в барельеф.")
	return true

func release() -> void:
	if is_instance_valid(grab_target) and grab_target.has_meta("fused_grabbed_by") and int(grab_target.get_meta("fused_grabbed_by")) == get_instance_id():
		grab_target.remove_meta("fused_grabbed_by")
	grab_target = null
	grabbed = false
	_recovery = 3.0

func take_damage(amount: int) -> void:
	if amount <= 0 or _dead: return
	_dead = true
	release()
	GameManager.register_kill()
	SENSE.attack(self,"fused_scrape",-7.0)
	queue_free()

func _exit_tree() -> void:
	release()
