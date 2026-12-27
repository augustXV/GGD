extends BlastDoor

var service: Node

func get_prompt_text() -> String:
	if not is_instance_valid(service):
		return super.get_prompt_text()
	if service.evacuating:
		return "%s · эвакуация" % display_name
	if service.route_closed:
		return "[SPACE] Восстановить безопасный путь" if service.failure else "[SPACE] Открыть контур"
	if service.state == 2:
		return "[SPACE] Проверить герметичность"
	return "[SPACE] Изолировать контур" if service.state == 3 else "Гермошлюз · контур не проверен"

func interact(_actor: Node3D) -> void:
	if not is_instance_valid(service):
		return
	if service.route_closed:
		service.reopen()
	elif service.state == 2:
		service.advance()
	elif service.state == 3:
		service.isolate()

func _on_phase_changed(phase: int, _day: int) -> void:
	if phase == GameManager.Phase.SAMOSBOR:
		close()
	elif phase == GameManager.Phase.DAY and is_instance_valid(service) and not service.route_closed:
		open()