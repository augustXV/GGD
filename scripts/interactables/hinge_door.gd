class_name HingeDoor
extends RigidBody3D

@export var hinge_joint_path: NodePath
@export var open_impulse: float = 8.0

var is_peeking: bool = false
var _hinge: HingeJoint3D

func _ready() -> void:
	add_to_group("hinge_doors")
	mass = 45.0
	linear_damp = 2.0
	angular_damp = 4.0
	can_sleep = true
	PhysicsManager.configure_rigid_body(self, PhysicsManager.PROP_LAYER, PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER)
	_hinge = get_node_or_null(hinge_joint_path) as HingeJoint3D
	if _hinge != null:
		_hinge.set("angular_limit/enable", true)
		_hinge.set("angular_limit/upper_angle", deg_to_rad(110.0))
		_hinge.set("angular_limit/lower_angle", deg_to_rad(0.0))

func interact(_actor: Node3D) -> void:
	AudioManager.play_at("hinge_creak",global_position,-7.0,20.0)
	if is_peeking:
		is_peeking = false
		apply_torque_impulse(Vector3.UP * open_impulse)
	else:
		apply_torque_impulse(Vector3.UP * open_impulse)

func peek(actor: PlayerController) -> void:
	is_peeking = true
	AudioManager.play_at("hinge_creak",global_position,-16.0,12.0)
	apply_torque_impulse(actor.visual_pivot.global_transform.basis.z * 1.5)

func bash_open(actor: PlayerController) -> void:
	var forward: Vector3 = actor.visual_pivot.global_transform.basis.z * -1.0
	forward.y = 0.0
	apply_impulse(forward.normalized() * open_impulse * 2.0, Vector3(0.0, 0.0, 0.8))
	GameManager.emit_noise(global_position, 30.0)
	AudioManager.play_at("door_hit",global_position,-2.0,32.0)
