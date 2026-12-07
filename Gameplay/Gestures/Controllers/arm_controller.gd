class_name ArmController
extends RefCounted
## Moves each arm so the wrist reaches a point defined in the SHOULDER frame (outward / up / forward), measured on the chest,
## so the hands follow the body when it leans or twists. Blended with the animator's own arm pose by a weight.
##
## What makes it look right, not just reach the target:
##  * the wrist can never be pushed INTO the torso (it is moved to the surface of the body),
##  * the elbow hangs down for a low hand and swings OUT when the hand is raised,
##  * the hand turns by itself the way a real one does: palm down for a level arm, palm forward for a raised forearm,
##    palm towards the thigh for a hanging arm. `roll` is an extra turn on top of that (thumbs up, palm up...).

## The body as an ellipse around the spine (metres), measured on the hoodie of character_base.glb.
const TORSO_HALF_WIDTH := 0.225
const TORSO_HALF_DEPTH := 0.145
const TORSO_MARGIN := 0.035
const TORSO_BELOW := 0.36      # torso extends this far below the UpperChest bone...
const TORSO_ABOVE := 0.10      # ...and this far above it

var skel: Skeleton3D
var base: BoneBase
var valid := false
var avoid_body := true
var natural_wrist := true
var _chest := -1
var _bones: Array = [{}, {}]


func _init(skeleton: Skeleton3D, bone_base: BoneBase) -> void:
	skel = skeleton
	base = bone_base
	_chest = skel.find_bone("UpperChest")
	var ok := _chest != -1
	for side in 2:
		var prefix := "Left" if side == GesturePose.LEFT else "Right"
		var b := {
			"upper": skel.find_bone(prefix + "UpperArm"), "lower": skel.find_bone(prefix + "LowerArm"),
			"hand": skel.find_bone(prefix + "Hand"),
		}
		for key in b:
			ok = ok and int(b[key]) != -1
		_bones[side] = b
	valid = ok


## Where the wrist is RIGHT NOW (whatever the animator or the last pose made of it), in the same shoulder frame that the
## targets use. A gesture starts from here and returns to here, so the hand travels in a straight, speed-limited line.
func wrist_in_shoulder_frame(side: int) -> Vector3:
	var basis := skel.get_bone_global_pose(_chest).basis.orthonormalized()
	var shoulder := skel.get_bone_global_pose(int(_bones[side]["upper"])).origin
	var d := skel.get_bone_global_pose(int(_bones[side]["hand"])).origin - shoulder
	return Vector3(d.dot(basis.x) * (1.0 if side == GesturePose.LEFT else -1.0), d.dot(basis.y), d.dot(basis.z))


## The wrist target (shoulder frame) converted to skeleton space with the CURRENT chest orientation, after the body
## avoidance. This is where the wrist will be.
func target_in_skeleton_space(side: int, target: Vector3) -> Vector3:
	var chest := skel.get_bone_global_pose(_chest)
	var basis := chest.basis.orthonormalized()
	var outward := basis.x * (1.0 if side == GesturePose.LEFT else -1.0)
	var shoulder := skel.get_bone_global_pose(int(_bones[side]["upper"])).origin
	var world := shoulder + outward * target.x + basis.y * target.y + basis.z * target.z
	return _keep_out_of_body(world, chest) if avoid_body else world


## weight 0..1 blends from the animator's pose to the solved pose. roll_deg turns the hand about the forearm.
func apply(side: int, target: Vector3, weight: float, roll_deg: float) -> void:
	if not valid or weight <= 0.001:
		return
	var b: Dictionary = _bones[side]
	var upper: int = b["upper"]
	var lower: int = b["lower"]
	var hand: int = b["hand"]
	var pose_u := skel.get_bone_pose_rotation(upper)
	var pose_l := skel.get_bone_pose_rotation(lower)
	var pose_h := skel.get_bone_pose_rotation(hand)

	var chest := skel.get_bone_global_pose(_chest).basis.orthonormalized()
	var sign := 1.0 if side == GesturePose.LEFT else -1.0
	var outward := chest.x * sign
	var world_target := target_in_skeleton_space(side, target)

	# Elbow: hangs down and slightly back for a low hand, swings out to the side as the hand rises above the shoulder.
	var high := clampf(target.y / 0.40, 0.0, 1.0)
	var pole := -chest.y * (0.9 - 0.55 * high) - chest.z * 0.25 * (1.0 - high) + outward * (0.45 + 0.65 * high)
	var res := TwoBoneSolver.solve(skel, upper, lower, hand, world_target, pole, Vector3(0, 0, 1))
	if res.is_empty():
		return
	base.write_rotation(upper, pose_u.slerp(res["upper"], weight))
	base.write_rotation(lower, pose_l.slerp(res["lower"], weight))

	# Hand: natural orientation about the forearm, then the player's extra roll.
	var rest_h := skel.get_bone_rest(hand).basis
	var natural := 0.0
	if natural_wrist:
		natural = _natural_roll(side, lower, hand, rest_h, chest, outward)
	var user := deg_to_rad(roll_deg) * (-1.0 if side == GesturePose.LEFT else 1.0)
	var wanted := rest_h.get_rotation_quaternion() * Quaternion(Vector3.UP, natural + user)
	base.write_rotation(hand, pose_h.slerp(wanted, weight))


## Angle (about the hand's own long axis) that turns the palm towards the direction a relaxed hand would face.
func _natural_roll(side: int, lower: int, hand: int, rest_h: Basis, chest: Basis, outward: Vector3) -> float:
	var lower_global := skel.get_bone_global_pose(lower)
	var forearm := (skel.get_bone_global_pose(hand).origin - lower_global.origin).normalized()
	var hand_basis := lower_global.basis.orthonormalized() * rest_h
	var palm := hand_basis * Vector3(0, 0, -1)
	var axis := (hand_basis * Vector3.UP).normalized()
	var up_amount := forearm.dot(chest.y)
	var preferred: Vector3
	if up_amount >= 0.0:
		preferred = (-chest.y).lerp(chest.z, up_amount)            # level: palm down, raised: palm forward
	else:
		preferred = (-chest.y).lerp(-outward, -up_amount)          # hanging: palm towards the thigh
	preferred = preferred - axis * preferred.dot(axis)
	if preferred.length() < 1e-4:
		return 0.0
	preferred = preferred.normalized()
	palm = (palm - axis * palm.dot(axis)).normalized()
	return atan2(axis.dot(palm.cross(preferred)), palm.dot(preferred))


## If the point is inside the torso, move it out to the surface (plus a margin), so hands never pass through the body.
func _keep_out_of_body(world: Vector3, chest: Transform3D) -> Vector3:
	var local := chest.affine_inverse() * world
	if local.y < -TORSO_BELOW or local.y > TORSO_ABOVE:
		return world
	var rx := TORSO_HALF_WIDTH + TORSO_MARGIN
	var rz := TORSO_HALF_DEPTH + TORSO_MARGIN
	var e := (local.x / rx) * (local.x / rx) + (local.z / rz) * (local.z / rz)
	if e >= 1.0:
		return world
	var dir := Vector2(local.x / rx, local.z / rz)
	dir = Vector2(0.0, 1.0) if dir.length() < 1e-4 else dir.normalized()          # centre of the body: push forward
	local.x = dir.x * rx
	local.z = dir.y * rz
	return chest * local
