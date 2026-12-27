extends Node
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func wait(frames: int = 2) -> void:
	for i in frames:
		await get_tree().physics_frame

func _run() -> void:
	var floor := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var solid := BoxShape3D.new()
	solid.size = Vector3(80, 1, 80)
	floor_shape.shape = solid
	floor.add_child(floor_shape)
	add_child(floor)
	floor.position.y = -0.5
	var actor := load("res://scenes/player.tscn").instantiate() as PlayerController
	add_child(actor)
	actor.set_physics_process(false)
	actor.position = Vector3.ZERO
	actor.visual_pivot.rotation.y = 0.0
	var lamp := LampovikEnemy.new()
	add_child(lamp)
	lamp.position = Vector3(0, 0, -4)
	lamp.set_physics_process(false)
	actor.set_flashlight_enabled(false)
	await wait()
	if lamp.has_method("sense"):
		lamp.call("sense")
	check(lamp.has_method("sense") and lamp.get("target") == null, "Lamp ignores a dark actor")
	actor.set_flashlight_enabled(true)
	await wait()
	if lamp.has_method("sense"): lamp.call("sense")
	check(lamp.has_method("sense") and lamp.get("target") == actor, "Lamp detects illuminated beam")
	actor.visual_pivot.rotation.y = PI
	lamp.sense()
	check(lamp.target==actor,"Nearby spill attracts Lampovik behind player")
	lamp.position.z = -7
	lamp.sense()
	check(lamp.target==null,"Spill has limited range")
	lamp.position.z = -4
	actor.visual_pivot.rotation.y = 0
	var wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var blocker := BoxShape3D.new()
	blocker.size = Vector3(5,3,0.3)
	wall_shape.shape = blocker
	wall.add_child(wall_shape)
	add_child(wall)
	wall.position = Vector3(0,1.5,-2)
	await wait()
	if lamp.has_method("sense"): lamp.call("sense")
	check(lamp.has_method("sense") and lamp.get("target") == null, "Wall interrupts beam attraction")
	wall.queue_free()
	lamp.queue_free()
	await wait()
	actor.set_flashlight_enabled(false)
	var fused := SrosshiesyaEnemy.new()
	add_child(fused)
	fused.position = Vector3(0,0,-0.75)
	fused.set_physics_process(false)
	check(fused.try_grab(actor), "A dark nearby actor is seized")
	check(actor.has_meta("fused_grabbed_by"), "Grab holds only target, not global input")
	if fused.has_method("take_damage"): fused.call("take_damage",10)
	check(not actor.has_meta("fused_grabbed_by"), "Allied hit releases grabbed target")
	fused.queue_free()
	var slime := SlimeneekEnemy.new()
	add_child(slime)
	slime.set_physics_process(false)
	slime.take_damage(1000)
	check(not slime.is_queued_for_deletion(), "Slime ignores ordinary damage")
	slime.apply_fire_damage(100)
	check(slime.is_queued_for_deletion(), "Fire dissolves slime")
	await wait()
	var matron := MushroomMatriarchEnemy.new()
	add_child(matron)
	matron.position = Vector3(0, 0, -2)
	matron.set_physics_process(false)
	var initial := actor.contamination
	matron.take_damage(1)
	check(actor.contamination > initial, "Close damage releases spores")
	print("MONSTER RESULT: ",failures," failures")
	get_tree().quit(failures)
