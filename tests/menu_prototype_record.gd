extends SceneTree

const MENU = preload("res://scripts/ui/menu_prototype/menu_controller.gd")

func _initialize() -> void:
	call_deferred("record")

func record() -> void:
	var menu = MENU.new()
	root.add_child(menu)
	current_scene = menu
	await create_timer(1.0).timeout
	menu._action(&"new")
	await create_timer(menu.transition_seconds + 0.3).timeout
	menu.hovered_folder = 0
	await create_timer(0.7).timeout
	menu._open_role(0)
	await create_timer(menu.folder_seconds + 0.6).timeout
	menu.confirm_after = 0
	menu._action(&"stamp")
	await create_timer(menu.stamp_seconds + 1.0).timeout
	quit()
