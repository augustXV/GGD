extends Node

const MAIN_SCENE_PATH := "res://scenes/main_test.tscn"
var frame: int = 0
var starts: Dictionary = {}
var moved: Dictionary = {}
var reached_hall: Dictionary = {}
var returned_home: Dictionary = {}

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		GameManager.current_floor_id = args[0]
	var main: Node = load(MAIN_SCENE_PATH).instantiate()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred("current_scene", main)

func _physics_process(_delta: float) -> void:
	frame += 1
	if frame < 30:
		return
	for r: ResidentController in get_tree().get_nodes_in_group("residents"):
		var id: int = r.get_instance_id()
		if frame == 30 and r._has_home and r.sanity >= 50:
			starts[id] = r.home_position
		if not starts.has(id):
			continue
		if r.global_position.distance_to(starts[id]) > 2.0:
			moved[id] = true
		if absf(r.global_position.x) < 5.7 and absf(r.global_position.z) < 7.5:
			reached_hall[id] = true
		elif reached_hall.has(id) and r.global_position.distance_to(r.home_position) < 1.6:
			returned_home[id] = true
	if frame >= 2400:
		var ok: bool = starts.size() >= 6 and moved.size() == starts.size() and reached_hall.size() == starts.size() and returned_home.size() >= ceili(starts.size() * 0.5)
		print("BASE MOVEMENT: ", "OK" if ok else "FAIL", " | moved ",moved.size(),"/",starts.size()," | hall ",reached_hall.size()," | returned ",returned_home.size())
		if not ok:
			for r: ResidentController in get_tree().get_nodes_in_group("residents"):
				var id := r.get_instance_id()
				if starts.has(id) and not reached_hall.has(id):
					print("STUCK ",r.data.default_dialogue_id," pos=",r.global_position," home=",r.home_position," target=",r._idle_destination)
		get_tree().quit(0 if ok else 1)
