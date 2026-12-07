class_name BodyPoseController
extends RefCounted
## Torso lean / side lean / twist, shoulder shrug and posture (crouch, kneel). Posture lowers the hips and solves both
## legs with the two-bone solver so the feet stay where they are (crouch) or fold behind the body (kneel).

const CROUCH_DROP := 0.30
const KNEEL_DROP := 0.46
const SHRUG_DEGREES := 14.0
const SPINE_SPLIT := [0.30, 0.40, 0.30]       # Spine, Chest, UpperChest share of the lean

var skel: Skeleton3D
var base: BoneBase
var valid := false
var _spine: Array[int] = []
var _shoulders: Array[int] = []
var _hips := -1
var _legs: Array = [{}, {}]
var _stand_foot: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]


func _init(skeleton: Skeleton3D, bone_base: BoneBase) -> void:
	skel = skeleton
	base = bone_base
	for n in ["Spine", "Chest", "UpperChest"]:
		_spine.append(skel.find_bone(n))
	_shoulders = [skel.find_bone("LeftShoulder"), skel.find_bone("RightShoulder")]
	_hips = skel.find_bone("Hips")
	var ok := _hips != -1 and not _spine.has(-1) and not _shoulders.has(-1)
	for side in 2:
		var prefix := "Left" if side == 0 else "Right"
		var leg := {"upper": skel.find_bone(prefix + "UpperLeg"), "lower": skel.find_bone(prefix + "LowerLeg"), "foot": skel.find_bone(prefix + "Foot")}
		for key in leg:
			ok = ok and int(leg[key]) != -1
		_legs[side] = leg
		if int(leg["foot"]) != -1:
			_stand_foot[side] = skel.get_bone_global_rest(int(leg["foot"])).origin
	valid = ok


## lean + = bend forward, side + = lean to the left, twist + = turn to the left (degrees).
func apply_torso(lean: float, side: float, twist: float) -> void:
	if not valid or (is_zero_approx(lean) and is_zero_approx(side) and is_zero_approx(twist)):
		return
	for i in _spine.size():
		var f: float = SPINE_SPLIT[i]
		var q := Quaternion(Vector3.RIGHT, deg_to_rad(lean * f)) * Quaternion(Vector3.BACK, deg_to_rad(-side * f)) * Quaternion(Vector3.UP, deg_to_rad(twist * f))
		base.write_rotation(_spine[i], skel.get_bone_pose_rotation(_spine[i]) * q)


## amount 0..1: raises both shoulders (the arms, solved afterwards, follow).
func apply_shrug(amount: float) -> void:
	if not valid or amount <= 0.001:
		return
	var q := Quaternion(Vector3.RIGHT, deg_to_rad(SHRUG_DEGREES * amount))
	for s in _shoulders:
		base.write_rotation(s, skel.get_bone_pose_rotation(s) * q)


## crouch and kneel are 0..1 amounts (kneel wins when both are set: they are blended by their ratio).
func apply_posture(crouch: float, kneel: float) -> void:
	var total := clampf(crouch + kneel, 0.0, 1.0)
	if not valid or total <= 0.001:
		return
	var kneel_frac := kneel / maxf(crouch + kneel, 0.0001)
	var drop := lerpf(CROUCH_DROP, KNEEL_DROP, kneel_frac) * total
	base.write_position(_hips, skel.get_bone_pose_position(_hips) + Vector3(0.0, -drop, 0.0))

	for side in 2:
		var leg: Dictionary = _legs[side]
		var upper: int = leg["upper"]
		var lower: int = leg["lower"]
		var foot: int = leg["foot"]
		var pose_u := skel.get_bone_pose_rotation(upper)
		var pose_l := skel.get_bone_pose_rotation(lower)
		var pose_f := skel.get_bone_pose_rotation(foot)
		var stand: Vector3 = _stand_foot[side]
		var kneel_target := Vector3(stand.x, 0.07, -0.38)
		var target := stand.lerp(kneel_target, kneel_frac)
		var res := TwoBoneSolver.solve(skel, upper, lower, foot, target, Vector3(0, 0, 1), Vector3(0, 0, -1))
		if res.is_empty():
			continue
		base.write_rotation(upper, pose_u.slerp(res["upper"], total))
		base.write_rotation(lower, pose_l.slerp(res["lower"], total))
		# Keep the foot flat on the floor (crouch) or lying along it, toes back (kneel).
		var lower_global := skel.get_bone_global_pose(lower).basis.orthonormalized()
		var foot_rest := skel.get_bone_global_rest(foot).basis.orthonormalized()
		var foot_goal := Basis(Vector3.RIGHT, deg_to_rad(-80.0 * kneel_frac)) * foot_rest
		var q_foot := (lower_global.inverse() * foot_goal).get_rotation_quaternion()
		base.write_rotation(foot, pose_f.slerp(q_foot, total))
