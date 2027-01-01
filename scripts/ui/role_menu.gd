extends "res://scripts/ui/menu_prototype/menu_controller.gd"

const MAIN_PATH := "res://scenes/main_test.tscn"
const POST_PATH := "res://scripts/building/liquidator_post.gd"
var pending_loads := {}

func _ready() -> void:
	super._ready()
	role_confirmed.connect(_on_role_confirmed)
	for path in [MAIN_PATH, POST_PATH]:
		if ResourceLoader.load_threaded_request(path) == OK:
			pending_loads[path] = true

func _take_resource(path: String) -> Resource:
	if pending_loads.erase(path):
		return ResourceLoader.load_threaded_get(path)
	return load(path)

func _exit_tree() -> void:
	for path in pending_loads.keys():
		_take_resource(path)
	super._exit_tree()

func _on_role_confirmed(role_id: String) -> void:
	match role_id:
		"warden": start(false)
		"liquidator": start(true)
		_: push_error("Unknown role: " + role_id)

func start(service: bool) -> void:
	if not visible: return
	hide()
	GameManager.liquidator = service
	Armory.reset()
	var main: Node = (_take_resource(MAIN_PATH) as PackedScene).instantiate()
	if service:
		var manager := main.get_node("BuildingManager")
		var old := manager.get_node("Floor_Base")
		var post = (_take_resource(POST_PATH) as GDScript).new()
		post.building_config = old.building_config
		old.free()
		manager.add_child(post)
		main.get_node("WardenOverlay").free()
		var player := main.get_node("Player") as PlayerController
		player.resident_data = ResidentData.new()
		player.resident_data.is_warden = true
		player.resident_data.resident_name = "Командир"
		player.resident_data.role_title = "Участковый ликвидатор"
		player.position = Vector3(-2,0.4,0)
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	queue_free()
