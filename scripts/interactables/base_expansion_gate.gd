extends InteractableBase

var side: int = 1
var stage: int = 1
var target_floor: BuildingFloor
var discovered := false
var pending: bool = false
var corridor_width: float = 2.6

func _ready() -> void:
	display_name = "Старая кладка"
	add_to_group("base_expansion_gates")
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.35, 2.5, corridor_width)
	collision.shape = box
	collision.position.y = 1.25
	add_child(collision)
	var mesh_node := preload("res://scripts/building/base_surface.gd").wall_visual(box.size, "wall_shared_concrete_panel")
	mesh_node.position.y += 1.25
	add_child(mesh_node)
	GameManager.day_started.connect(_on_new_day)

func reveal() -> void:
	if discovered:
		return
	discovered = true
	_notify_prompt_updated()
	var location := "в торце коридора" if stage == 1 else "в прихожей квартиры"
	EconomyManager.status_message.emit.call_deferred("При ремонте обнаружили пустоту %s (%s). Кладку можно вскрыть." % [location, "справа" if side > 0 else "слева"])

func cost() -> Dictionary:
	return {"parts": 3 + stage, "fuel": 2}

func get_prompt_text() -> String:
	if not discovered:
		return ""
	if pending:
		return "Вскрытие прохода: следующий цикл"
	return "[SPACE] Расширить крыло: %s%s" % [EconomyManager.format_bundle(cost()), " + Монтажный комплект" if stage > 1 else ""]

func interact(_actor: Node3D) -> void:
	begin_expansion()

func begin_expansion() -> bool:
	if not discovered or is_queued_for_deletion() or pending or not target_floor.can_expand_wing(side, stage):
		return false
	if GameManager.current_phase != GameManager.Phase.DAY or ExpeditionManager.is_expedition_active:
		EconomyManager.status_message.emit("Закажите вскрытие днём после возвращения отряда.")
		return false
	if not EconomyManager.has_resources(cost()) or (stage > 1 and not EconomyManager.has_module("mounting_kit")):
		EconomyManager.status_message.emit("Недостаточно материалов для вскрытия крыла.")
		return false
	EconomyManager.try_spend(cost())
	if stage > 1:
		EconomyManager.spend_module("mounting_kit")
	pending = true
	_notify_prompt_updated()
	EconomyManager.status_message.emit("Бригада вскроет проход к следующему циклу.")
	return true

func _on_new_day(_day: int) -> void:
	if not pending or is_queued_for_deletion():
		return
	pending = false
	if is_instance_valid(target_floor):
		target_floor.expand_rogue_wing(side, stage)
	queue_free()
