class_name MushroomMatriarchEnemy
extends CharacterBody3D

const SENSE := preload("res://scripts/npc/monster_senses.gd")
var current_hp := 70
var _spore_left := 0.0
var _sound_left := 1.0
var _dead := false

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("mushroom_matriarchs")
	SENSE.mount(self,"mushroom_lore","mushroom",Color("#8a686f"),2.6,0.7,true)
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, "Грибница-Матка", 2.6)

func _physics_process(delta: float) -> void:
	if _dead or GameManager.is_game_over or DialogueManager.is_dialogue_active: return
	_spore_left = maxf(0.0,_spore_left-delta)
	_sound_left -= delta
	if _sound_left <= 0.0:
		_sound_left = 5.0+float(get_instance_id()%4)
		AudioManager.play_at("spore_breathe",global_position,-16.0,22.0)

func take_damage(amount: int) -> void:
	if _dead or amount <= 0: return
	current_hp -= amount
	if _spore_left <= 0.0 or current_hp <= 0:
		_spore_burst(20 if current_hp <= 0 else 10)
		_spore_left = 2.0
	if current_hp <= 0:
		_dead = true
		GameManager.register_kill()
		queue_free()

func _spore_burst(amount: int = 20) -> void:
	SENSE.attack(self,"spore_burst",-5.0)
	for actor in SENSE.players(self,8.0):
		if SENSE.clear(self,global_position+Vector3.UP,actor.global_position+Vector3.UP):
			actor.add_contamination(amount)
	# Local, temporary cloud; no persistent particles or expensive fluid simulation.
	var cloud := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 12
	mesh.rings = 6
	cloud.mesh = mesh
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.48,0.38,0.23,0.15)
	cloud.material_override = material
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_parent().add_child(cloud)
	cloud.global_position = global_position+Vector3.UP*1.15
	var tween := cloud.create_tween().set_parallel()
	tween.tween_property(cloud,"scale",Vector3(15.0,3.0,15.0),1.5)
	tween.tween_property(material,"albedo_color:a",0.0,1.8)
	tween.chain().tween_callback(cloud.queue_free)
