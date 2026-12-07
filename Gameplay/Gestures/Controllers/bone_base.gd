class_name BoneBase
extends RefCounted
## Makes the gesture layer idempotent. Controllers add to whatever pose a bone has (head turn on top of the animator's
## head pose, hips lowered from the animator's hip pose...). Without a reset these additions would pile up every frame.
##
## Every bone a controller writes goes through write_rotation / write_position, which remember the bone's pose from
## BEFORE our change. begin_frame() then undoes our previous changes (unless the animator has meanwhile written the bone
## itself, in which case its new value is kept as the new base). Result: calling the gesture layer once or a hundred
## times gives the same pose, and a bone returns to the animator's pose as soon as the gesture releases it.

var skel: Skeleton3D
var _rot: Dictionary = {}      # bone -> {"base": Quaternion, "written": Quaternion}
var _pos: Dictionary = {}      # bone -> {"base": Vector3, "written": Vector3}


func _init(skeleton: Skeleton3D) -> void:
	skel = skeleton


## Undo what the gesture layer wrote last frame. Call at the start of every frame, before any controller runs.
func begin_frame() -> void:
	for bone in _rot:
		var entry: Dictionary = _rot[bone]
		if _same_rotation(skel.get_bone_pose_rotation(bone), entry["written"]):
			skel.set_bone_pose_rotation(bone, entry["base"])
	for bone in _pos:
		var entry: Dictionary = _pos[bone]
		if (skel.get_bone_pose_position(bone) - (entry["written"] as Vector3)).length() < 1e-6:
			skel.set_bone_pose_position(bone, entry["base"])
	_rot.clear()
	_pos.clear()


func write_rotation(bone: int, value: Quaternion) -> void:
	if not _rot.has(bone):
		_rot[bone] = {"base": skel.get_bone_pose_rotation(bone), "written": value}
	skel.set_bone_pose_rotation(bone, value)
	_rot[bone]["written"] = skel.get_bone_pose_rotation(bone)


func write_position(bone: int, value: Vector3) -> void:
	if not _pos.has(bone):
		_pos[bone] = {"base": skel.get_bone_pose_position(bone), "written": value}
	skel.set_bone_pose_position(bone, value)
	_pos[bone]["written"] = skel.get_bone_pose_position(bone)


## Give every touched bone back to the animator (used when the gesture layer is switched off).
func release_all() -> void:
	begin_frame()


func touched_bone_count() -> int:
	return _rot.size() + _pos.size()


static func _same_rotation(a: Quaternion, b: Quaternion) -> bool:
	return (a - b).length() < 1e-6 or (a + b).length() < 1e-6
