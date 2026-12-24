class_name PneumaticTube
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Сдать предметы в Пневмопочту"

func interact(_actor: Node3D) -> void:
	if EconomyManager.quota_target <= 0:
		EconomyManager.set_quota_target(120)
	var resident: ResidentController = _nearest_resident(_actor)
	var submitter: ResidentData = resident.data if resident != null else null
	var quota_items: int = EconomyManager.get_amount("parts") / 2
	if quota_items > 0:
		EconomyManager.try_spend({"parts": quota_items * 2})
		EconomyManager.submit_quota_item(quota_items * 4, submitter)
	else:
		EconomyManager.status_message.emit("В Пневмопочту нужна квота: нет подходящих предметов.")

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
