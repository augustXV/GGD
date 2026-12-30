extends "res://scripts/dev_sandbox.gd"

func _initialize() -> void:
	await super._initialize()
	for i in biome.item_count:
		if biome.get_item_text(i) == "GREENHOUSE":
			biome.select(i)
			break
	profile.select(1)
	seed_number.value = 78533
	floor_number.value = 78533
	status.text = "GREENHOUSE • Deep • Seed 78533. Create / reset to play."

func rebuild() -> bool:
	var started := await super.rebuild()
	if started:
		var metrics := ExpeditionManager.active_sector.generator.build_metrics
		status.text = "%s | seed %d | %s planner" % [ExpeditionManager.current_biome, int(seed_number.value), metrics.get("planner", "unknown")]
		print("DEV ", status.text)
	return started
