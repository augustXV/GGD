class_name LootGenerator
extends RefCounted

var rng := RandomNumberGenerator.new()

func _init() -> void:
	rng.randomize()

func spawn_physical_loot(parent: Node, position: Vector3, rare: bool = false) -> RigidBody3D:
	var loot: RigidBody3D = PhysicsManager.spawn_loot(parent, position, rng.randf_range(0.35, 0.75))
	var loot_name: String = "Редкий лут" if rare else "Лут"
	loot.name = loot_name
	if rare:
		loot.linear_velocity += Vector3(rng.randf_range(-2.0, 2.0), rng.randf_range(2.0, 4.0), rng.randf_range(-2.0, 2.0))
	return loot

func spawn_room_loot(parent: Node, position: Vector3, chance: float = 0.45) -> RigidBody3D:
	if rng.randf() > chance:
		return null
	return spawn_physical_loot(parent, position, rng.randf() < 0.18)
