class_name BlastDoor
extends InteractableBase

@export var max_hp: int = 100
@export var repair_cost_parts: int = 2
@export var repair_amount_hp: int = 35
@export var open_offset_y: float = 2.4

var current_hp: int = 100
var is_open: bool = false
var is_welded: bool = false
var seal_worn: bool = false
var seal_cost_meds: int = 1
var seal_cost_parts: int = 1
var _saw_samosbor: bool = false
var _door_tween: Tween
var _audio_ready := false

@onready var door_mesh: Node3D = $DoorMesh
@onready var door_collider: CollisionShape3D = $CollisionShape3D

func _ready() -> void:
	current_hp = max_hp
	add_to_group("blast_doors")
	WallMaterialLibrary.paint(self, "wall_shared_bulkhead_steel")
	GameManager.phase_changed.connect(_on_phase_changed)
	_on_phase_changed(GameManager.current_phase, GameManager.current_day)
	_audio_ready=true

func get_prompt_text() -> String:
	if is_welded:
		return "%s [ЗАВАРЕНА | %d/%d HP]" % [display_name, current_hp, max_hp]
	if current_hp < max_hp:
		return "[SPACE] Починить %s (%d/%d HP) за %d Дет." % [display_name, current_hp, max_hp, repair_cost_parts]
	var state_str: String = "Закрыть" if is_open else "Открыть"
	return "[SPACE] %s %s (%d/%d HP)" % [state_str, display_name, current_hp, max_hp]

func interact(_actor: Node3D) -> void:
	if seal_worn:
		repair_seal()
		return
	if is_welded:
		EconomyManager.status_message.emit("Гермодверь заварена наглухо!")
		return
	if current_hp < max_hp:
		if EconomyManager.try_spend({"parts": repair_cost_parts}):
			current_hp = mini(max_hp, current_hp + repair_amount_hp)
			EconomyManager.status_message.emit("Дверь отремонтирована (%d/%d HP)" % [current_hp, max_hp])
			_notify_prompt_updated()
		else:
			EconomyManager.status_message.emit("Нужно %d Деталей для ремонта!" % repair_cost_parts)
		return
	toggle_open()

func _on_phase_changed(phase: int, _day: int) -> void:
	if phase == GameManager.Phase.SAMOSBOR:
		_saw_samosbor = true
		close()
	elif phase == GameManager.Phase.SIREN:
		# Сирена предупреждает; дверь закрывается только при Самосборе или вручную.
		pass
	elif phase == GameManager.Phase.DAY:
		if _saw_samosbor:
			seal_worn = true
			_saw_samosbor = false
		open()

func _sync_collision() -> void:
	# An open doorway is an interaction trigger, not a wall. The player can still close it.
	collision_layer = PhysicsManager.TRIGGER_LAYER if is_open else PhysicsManager.WORLD_LAYER
	collision_mask = 0

func _set_open(value: bool) -> void:
	if is_open == value:
		_sync_collision()
		return
	is_open = value
	if _audio_ready:
		AudioManager.play_at("door_open" if value else "door_close",global_position,-4.0,28.0)
	_sync_collision()
	if _door_tween != null and _door_tween.is_valid():
		_door_tween.kill()
	door_mesh.show()
	_door_tween = create_tween()
	_door_tween.tween_property(door_mesh, "position:y", open_offset_y if is_open else 0.0, 0.25)
	_door_tween.finished.connect(func() -> void:
		if is_open:
			door_mesh.hide())
	_notify_prompt_updated()

func sync_after_floor_activation() -> void:
	_sync_collision()
	if _door_tween != null and _door_tween.is_valid():
		_door_tween.kill()
	door_mesh.position.y = open_offset_y if is_open else 0.0
	door_mesh.visible = not is_open
	door_collider.set_deferred("disabled", false)

func close() -> void:
	_set_open(false)

func open() -> void:
	_set_open(true)

func repair_seal() -> bool:
	if not seal_worn:
		return true
	var cost: Dictionary = {"meds": seal_cost_meds, "parts": seal_cost_parts}
	if not EconomyManager.try_spend(cost):
		EconomyManager.status_message.emit("Для восстановления герметичности нужны 1 Химия и 1 Деталь.")
		return false
	seal_worn = false
	AudioManager.play_at("repair",global_position,-8.0,18.0)
	current_hp = max_hp
	EconomyManager.status_message.emit("Уплотнители гермодвери восстановлены: 1 Химия + 1 Деталь.")
	_notify_prompt_updated()
	return true

func toggle_open() -> void:
	_set_open(not is_open)

func take_damage(amount: int) -> void:
	if is_open:
		return
	current_hp = maxi(0, current_hp - amount)
	_notify_prompt_updated()
	if current_hp == 0:
		toggle_open()
		EconomyManager.status_message.emit("ВНИМАНИЕ: %s выбита!" % display_name)
