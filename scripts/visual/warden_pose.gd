extends SkeletonModifier3D
## UpravdomRig uses +Z forward, +X towards the character's left, in metres.
## Right grip from shoulder centre, left contact on the prop, pitch, cant and yaw in degrees.
const GRIPS := {
	"powder": [Vector3(-0.104, -0.170, 0.235), Vector3(0, 0.004, -0.150), -5.0, 0.0, 14.0],
	"air": [Vector3(-0.100, -0.130, 0.246), Vector3(0, -0.018, -0.119), 1.0, -6.0, 11.0],
	"industrial": [Vector3(-0.109, -0.250, 0.215), Vector3(0, 0.000, -0.181), -10.0, 8.0, 24.0],
	"fire": [Vector3(-0.122, -0.228, 0.223), Vector3(0, 0.002, -0.167), -3.0, 12.0, 19.0],
	"gauss": [Vector3(-0.129, -0.116, 0.201), Vector3(0, 0.008, -0.208), 2.0, -2.0, 18.0],
	"lab": [Vector3(-0.075, -0.195, 0.242), Vector3(0, -0.021, -0.128), 6.0, -15.0, 23.0],
	"anomaly": [Vector3(-0.065, -0.145, 0.257), Vector3(0, 0.001, -0.157), 9.0, 19.0, 27.0],
}
const STRIDE := 3.20 # distance between two consecutive right foot contacts
const STANCE := 0.18 # fraction of a cycle in contact
const REACH := STRIDE * STANCE * 0.5

class Limb:
	var upper: int
	var lower: int
	var tip: int
	var first: float
	var second: float
	var plant := Vector3.INF
	var facing := Basis.IDENTITY
	var planted := false

	func _init(rig: Skeleton3D, end: String) -> void:
		tip = rig.find_bone(end)
		lower = rig.get_bone_parent(tip)
		upper = rig.get_bone_parent(lower)
		first = rig.get_bone_rest(lower).origin.length()
		second = rig.get_bone_rest(tip).origin.length()

var rig: Skeleton3D
var actor: PlayerController
var weapon: Node3D
var player: AnimationPlayer
var arms: Array[Limb]
var legs: Array[Limb]
var previous: Vector3
var travel := Vector3.ZERO
var running := false

func setup(body: PlayerController, held: Node3D, animator: AnimationPlayer) -> void:
	rig = get_skeleton()
	actor = body
	weapon = held
	player = animator
	previous = actor.global_position
	for side in [".R", ".L"]:
		arms.append(Limb.new(rig, "Palm" + side))
		legs.append(Limb.new(rig, "Foot" + side))
	weapon.two_hand_pose = true

func sync_stride(delta: float) -> void:
	var step := actor.global_position - previous
	previous = actor.global_position
	step.y = 0.0
	var distance := step.length()
	if player.current_animation != "Run" or distance > 1.0 or delta <= 0.0:
		running = false
		player.speed_scale = 1.0
		return
	if distance > 0.00001:
		travel = step / distance
		running = true
	# Match the clip's actual imported duration, including its initial sample.
	player.speed_scale = distance * player.current_animation_length / (STRIDE * delta)

func _process_modification_with_delta(_delta: float) -> void:
	if not is_instance_valid(actor):
		return
	if running and player.current_animation == "Run":
		var phase := player.current_animation_position / player.current_animation_length
		for i in 2:
			_run_leg(legs[i], float(2 * i - 1), fposmod(phase + 0.5 * i, 1.0))
	else:
		for leg in legs:
			leg.planted = false
			leg.plant = Vector3.INF
			leg.facing = rig.global_basis.orthonormalized()
	if not weapon.visible or weapon.support == null:
		return
	if player.current_animation in ["Attack", "Death"] or not GRIPS.has(weapon.grip_family):
		weapon.follow_palm()
		return
	_hold(GRIPS[weapon.grip_family])

func _hold(profile: Array) -> void:
	var centre := (rig.get_bone_global_pose(arms[0].upper).origin + rig.get_bone_global_pose(arms[1].upper).origin) * 0.5
	var mount: Vector3 = profile[0]
	var aim := Basis(Vector3.UP, PI + deg_to_rad(profile[4])) * Basis(Vector3.RIGHT, deg_to_rad(profile[2])) * Basis(Vector3.FORWARD, deg_to_rad(profile[3]))
	var grip: Transform3D = Transform3D(aim, centre + mount) * weapon.handling
	weapon.support.position = profile[1]
	var forward := grip.basis * Basis(Vector3.UP, PI)
	var left := forward * Basis(Vector3.BACK, -PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5)
	var offset: Vector3 = grip.basis * (weapon.display.position + weapon.support.position) / rig.global_basis.x.length()
	# Bring the entire prop closer when the left arm reaches its limit during recoil or turns.
	var reach := grip.origin + offset - left * Vector3(-0.033, -0.061, 0.0) - rig.get_bone_global_pose(arms[1].upper).origin
	grip.origin += reach.limit_length(arms[1].first + arms[1].second - 0.012) - reach
	weapon.global_transform = (rig.global_transform * grip).orthonormalized()
	for i in 2:
		var side := float(2 * i - 1)
		var target := grip.origin if i == 0 else grip.origin + offset
		# Map the open palm's downward axis to the barrel and roll the supporting palm upwards.
		var turn := left if i else forward * Basis(Vector3.RIGHT, -PI * 0.5)
		var wrist := target - turn * Vector3(-side * 0.033, -0.061, 0.0)
		var pole := Vector3(side * 0.66, -1.0, -0.46)
		_solve(arms[i], wrist, pole, turn)
		var suffix := ".L" if i else ".R"
		var curl := -side * (1.09 if i else 1.23)
		var bent := turn * Basis(Vector3.BACK, curl)
		_orient(rig.find_bone("Fingers" + suffix), bent)
		_orient(rig.find_bone("Tips" + suffix), bent * Basis(Vector3.BACK, -side * 0.94))

func _run_leg(leg: Limb, side: float, phase: float) -> void:
	var base := rig.to_global(Vector3(side * 0.135, 0.130, 0))
	var target: Vector3
	var pitch := 0.0
	var facing := rig.global_basis.orthonormalized()
	if phase < STANCE:
		if not leg.planted:
			leg.plant = base + travel * (REACH - STRIDE * phase)
			leg.facing = facing
			leg.planted = true
		target = leg.plant
		target.y = base.y
	else:
		leg.planted = false
		var t := (phase - STANCE) / (1.0 - STANCE)
		var lift := sin(PI * t)
		# Match ground velocity at lift-off and landing, including partial frames.
		var edge := minf(t, 1.0 - t)
		var tangent := (REACH + STRIDE * (1.0 - STANCE) * edge) * signf(0.5 - t)
		var swing := REACH * cos(PI * t) + 0.10 * sin(TAU * t)
		target = base - travel * lerpf(tangent, swing, smoothstep(0.02, 0.11, edge))
		if leg.plant.is_finite() and t < 0.14:
			var release := Vector3(leg.plant.x, base.y, leg.plant.z)
			target = release.lerp(target, smoothstep(0.01, 0.14, t))
		target.y += lift * (0.25 + 0.075 * cos(PI * t))
		pitch = lift * 0.72 * (1.0 + cos(PI * t))
		leg.facing = leg.facing.slerp(facing, smoothstep(0.0, 0.55, t))
	# Keep the entire sole in place when VisualPivot turns to aim over a planted foot.
	var sole := facing.transposed() * leg.facing * Basis(Vector3.RIGHT, pitch)
	_solve(leg, rig.to_local(target), Vector3(side * 0.10, 0, 1), sole)

# Two-bone IK. Clamp the extremity to the reach of the actual rig, never stretch it.
func _solve(chain: Limb, target: Vector3, pole: Vector3, rotation: Basis) -> void:
	var root := rig.get_bone_global_pose(chain.upper).origin
	var axis := (target - root).normalized()
	var length := clampf(root.distance_to(target), absf(chain.first - chain.second) + 0.0001, chain.first + chain.second - 0.0001)
	var along := (length * length + chain.first ** 2 - chain.second ** 2) / (2.0 * length)
	var joint := root + axis * along + pole.slide(axis).normalized() * sqrt(maxf(0, chain.first ** 2 - along ** 2))
	_aim(chain.upper, chain.lower, joint - root)
	_aim(chain.lower, chain.tip, root + axis * length - joint)
	_orient(chain.tip, rotation)

func _aim(bone: int, child: int, direction: Vector3) -> void:
	var rest := rig.get_bone_global_rest(child).origin - rig.get_bone_global_rest(bone).origin
	_orient(bone, Basis(Quaternion(rest.normalized(), direction.normalized())))

func _orient(bone: int, rotation: Basis) -> void:
	var pose := rig.get_bone_global_pose(bone)
	pose.basis = rotation * rig.get_bone_global_rest(bone).basis
	rig.set_bone_global_pose(bone, pose)
