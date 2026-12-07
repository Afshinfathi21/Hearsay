class_name TwoBoneSolver
extends RefCounted
## Analytic two-bone limb solver (shoulder-elbow-wrist, hip-knee-ankle) that works directly on Skeleton3D bone poses.
## Chosen over Godot's TwoBoneIK3D node because it is deterministic (identical on every client), trivially testable
## (the wrist either reaches the target or it does not) and needs no extra scene nodes.
##
## It only COMPUTES the two local rotations; the caller applies and blends them.


## upper/lower/end are bone indices (upper arm, lower arm, hand). `target` and `pole` are in skeleton space.
## `flex_rest_dir` is the direction (skeleton space, rest pose) the lower bone swings towards when the joint bends:
## forwards (+Z) for an elbow, backwards (-Z) for a knee. Returns {"upper": Quaternion, "lower": Quaternion,
## "elbow": Vector3, "reach": Vector3, "bend": float} (local pose rotations), or an empty Dictionary if the limb is degenerate.
static func solve(skel: Skeleton3D, upper: int, lower: int, end: int, target: Vector3, pole: Vector3, flex_rest_dir: Vector3) -> Dictionary:
	var rest_u := skel.get_bone_global_rest(upper)
	var rest_l := skel.get_bone_global_rest(lower)
	var rest_e := skel.get_bone_global_rest(end)
	var l1 := rest_u.origin.distance_to(rest_l.origin)
	var l2 := rest_l.origin.distance_to(rest_e.origin)
	if l1 < 1e-4 or l2 < 1e-4:
		return {}

	var shoulder := skel.get_bone_global_pose(upper).origin
	var to := target - shoulder
	var d := to.length()
	var a := to / d if d > 1e-5 else (rest_e.origin - rest_u.origin).normalized()
	d = clampf(d, absf(l1 - l2) + 0.003, (l1 + l2) * 0.999)

	# Elbow position: on the circle of points that are l1 from the shoulder and l2 from the target.
	var x := (l1 * l1 + d * d - l2 * l2) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var perp := pole - a * pole.dot(a)
	if perp.length() < 1e-4:
		perp = a.cross(Vector3.UP) if absf(a.dot(Vector3.UP)) < 0.99 else a.cross(Vector3.RIGHT)
	perp = perp.normalized()
	var elbow := shoulder + a * x + perp * h
	var reach := shoulder + a * d

	var e1 := (elbow - shoulder).normalized()
	var e2 := (reach - elbow).normalized()
	var bend_cos := clampf(e1.dot(e2), -1.0, 1.0)
	var bend := acos(bend_cos)
	var p := e2 - e1 * bend_cos                       # the direction the lower bone swings towards
	p = -perp if p.length() < 1e-5 else p.normalized()

	# Local frame of the upper bone: y runs along the bone, b is the local axis the joint flexes towards.
	var y_local := Vector3.UP
	var b_local := rest_u.basis.inverse() * flex_rest_dir
	b_local = b_local - y_local * b_local.dot(y_local)
	b_local = Vector3.RIGHT if b_local.length() < 1e-5 else b_local.normalized()
	var local_frame := Basis(b_local, y_local, b_local.cross(y_local))
	var world_frame := Basis(p, e1, p.cross(e1))
	var upper_global := world_frame * local_frame.transposed()

	var parent := skel.get_bone_parent(upper)
	var parent_basis := skel.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var q_upper := (parent_basis.inverse() * upper_global).get_rotation_quaternion()

	var hinge := y_local.cross(b_local).normalized()
	var lower_basis := Basis(hinge, bend) * skel.get_bone_rest(lower).basis
	return {"upper": q_upper, "lower": lower_basis.get_rotation_quaternion(), "elbow": elbow, "reach": reach, "bend": bend}
