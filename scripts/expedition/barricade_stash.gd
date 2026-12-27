class_name BarricadeStash
extends InteractableBase

var is_breached: bool = false
var _breach_progress: float = 0.0
var _breaching: bool = false

func _process(delta: float) -> void:
	if not _breaching or is_breached:
		return
	_breach_progress += delta
	if _breach_progress >= ExpeditionManager.config.barricade_breach_time:
		_finish_breach()

func get_prompt_text() -> String:
	if is_breached:
		return "%s (Вскрыт)" % display_name
	if _breaching:
		return "Взлом... %.0f%%" % (100.0 * _breach_progress / ExpeditionManager.config.barricade_breach_time)
	return "[SPACE] Вскрыть тайник (%d Дет. мгновенно или %d с вручную — будет шум!)" % [
		ExpeditionManager.config.barricade_parts_cost,
		roundi(ExpeditionManager.config.barricade_breach_time)
	]

func interact(_actor: Node3D) -> void:
	if is_breached:
		EconomyManager.status_message.emit("Тайник уже вскрыт.")
		return
	if _breaching:
		return
	var cost: Dictionary = {"parts": ExpeditionManager.config.barricade_parts_cost}
	if EconomyManager.try_spend(cost):
		_finish_breach()
		return
	_breaching = true
	_breach_progress = 0.0
	EconomyManager.status_message.emit("Выламываем доски вручную... Это займёт время и поднимет шум.")
	_notify_prompt_updated()

func _finish_breach() -> void:
	_breaching = false
	is_breached = true
	GameManager.emit_noise(global_position, ExpeditionManager.config.barricade_noise_radius)
	ExpeditionManager.collect_supplies(ExpeditionManager.config.barricade_loot)
	EconomyManager.status_message.emit("Тайник вскрыт! Грохот разнёсся по сектору... Получено: %s" % EconomyManager.format_bundle(ExpeditionManager.config.barricade_loot))
	var boards: Node3D = get_node_or_null("Boards") as Node3D
	if boards != null:
		boards.visible = false
	_notify_prompt_updated()
