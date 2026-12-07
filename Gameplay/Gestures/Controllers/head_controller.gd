class_name HeadController
extends RefCounted
## Head look, nod and tilt, shared between the neck (40 %) and the head (60 %) bones. Added on top of whatever the
## animator did, so it follows the body when the torso leans.

var skel: Skeleton3D
var base: BoneBase
var valid := false
var _neck := -1
var _head := -1


func _init(skeleton: Skeleton3D, bone_base: BoneBase) -> void:
	skel = skeleton
	base = bone_base
	_neck = skel.find_bone("Neck")
	_head = skel.find_bone("Head")
	valid = _neck != -1 and _head != -1


## yaw + = look left, pitch + = look up, tilt + = ear towards the left shoulder (degrees).
func apply(yaw: float, pitch: float, tilt: float) -> void:
	if not valid or (is_zero_approx(yaw) and is_zero_approx(pitch) and is_zero_approx(tilt)):
		return
	var q := Quaternion(Vector3.UP, deg_to_rad(yaw)) * Quaternion(Vector3.RIGHT, deg_to_rad(-pitch)) * Quaternion(Vector3.BACK, deg_to_rad(-tilt))
	base.write_rotation(_neck, skel.get_bone_pose_rotation(_neck) * Quaternion.IDENTITY.slerp(q, 0.4))
	base.write_rotation(_head, skel.get_bone_pose_rotation(_head) * Quaternion.IDENTITY.slerp(q, 0.6))
