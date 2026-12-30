extends Node
func _ready() -> void:
	call_deferred("_run")
func _run() -> void:
	var start := Time.get_ticks_msec()
	GameManager.current_floor_id = "54321"
	add_child(preload("res://scenes/main_test.tscn").instantiate())
	for i in range(20):
		await get_tree().physics_frame
	var roster: Array[ResidentData] = []
	for person in BaseEventManager.residents():
		if person.data != null and person.can_join_expedition() and person.data.roster_category == "base":
			roster.append(person.data)
			break
	for key in EconomyManager.RESOURCE_NAMES:
		EconomyManager.add_resource(key,20-EconomyManager.get_amount(key))
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",roster,true,"54320","",false):
		get_tree().quit(1)
		return
	var sector := ExpeditionManager.active_sector
	while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count() == 0:
		await get_tree().process_frame
	print("NORMAL_MS ", Time.get_ticks_msec()-start, " process_ms=", Time.get_ticks_msec())
	get_tree().quit(0)
