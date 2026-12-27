class_name PneumaticTube
extends InteractableBase

func get_prompt_text() -> String:
	if not GameManager.district.home_system_available("mail"):
		return "[SPACE] Пневмопочта не работает: проверка районного узла"
	if EconomyManager.quota_progress >= EconomyManager.quota_target:
		return "Квота выполнена"
	return "[SPACE] Сдать 2 Детали в Квоту (+4 очка)"

func interact(_actor: Node3D) -> void:
	if not GameManager.district.home_system_available("mail"):
		EconomyManager.status_message.emit(GameManager.district.diagnose_home("mail"))
		return
	if EconomyManager.quota_progress >= EconomyManager.quota_target:
		EconomyManager.status_message.emit("Квота этого периода уже выполнена.")
		return
	if GameManager.current_phase != GameManager.Phase.DAY:
		return
	if not EconomyManager.try_spend({"parts": 2}):
		EconomyManager.status_message.emit("Для сдачи нужны 2 Детали.")
		return
	var resident: ResidentController = _nearest_resident(_actor)
	var submitter: ResidentData = resident.data if resident != null else null
	EconomyManager.submit_quota_item(4, submitter)
	_notify_prompt_updated()

func _nearest_resident(actor: Node3D) -> ResidentController:
	var best: ResidentController = null
	var best_dist: float = INF
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident == null:
			continue
		var dist: float = resident.global_position.distance_to(actor.global_position)
		if dist < best_dist:
			best_dist = dist
			best = resident
	return best
