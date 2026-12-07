extends SceneTree
## The gesture controllers measured on the real character skeleton (character_base.glb).
## Run with: godot --headless --path . --script res://tests/gesture_controllers_test.gd

const CHARACTER := "res://assets/common/characters/character_base.glb"
var passed := 0
var failed := 0
var skel: Skeleton3D
var gestures: GestureController
var model: Node3D


func _init() -> void:
	call_deferred("_run")


func _fresh() -> void:
	if model != null:
		model.queue_free()
		await process_frame
	model = (load(CHARACTER) as PackedScene).instantiate() as Node3D
	root.add_child(model)
	gestures = GestureController.new()
	model.add_child(gestures)
	gestures.setup(model)
	skel = gestures.skeleton
	await process_frame


func _pos(bone: String) -> Vector3:
	return skel.get_bone_global_pose(skel.find_bone(bone)).origin


func _basis(bone: String) -> Basis:
	return skel.get_bone_global_pose(skel.find_bone(bone)).basis.orthonormalized()


func _pose(right_target := Vector3.ZERO, active_right := false) -> GesturePose:
	var p := GesturePose.new()
	p.arm_active[GesturePose.RIGHT] = active_right
	p.arm_target[GesturePose.RIGHT] = right_target
	return p


func _run() -> void:
	await _fresh()
	_check(gestures.is_ready(), "the controller finds every bone it needs")
	await _test_pass_through()
	await _test_arm_reach()
	await _test_bone_lengths_and_elbow()
	await _test_mirror()
	await _test_unreachable()
	await _test_head()
	await _test_torso_and_shrug()
	await _test_crouch_and_kneel()
	await _test_combination()
	await _test_network_equivalence()
	await _test_smoothing()
	await _test_no_accumulation()
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _test_pass_through() -> void:
	_title("neutral pose leaves the animator alone")
	await _fresh()
	var before: Array = []
	for i in skel.get_bone_count():
		before.append([skel.get_bone_pose_rotation(i), skel.get_bone_pose_position(i)])
	gestures.apply_pose_immediately(GesturePose.new())
	var worst := 0.0
	for i in skel.get_bone_count():
		var qa: Quaternion = before[i][0]
		var qb := skel.get_bone_pose_rotation(i)
		worst = maxf(worst, minf((qa - qb).length(), (qa + qb).length()))   # component difference (angle_to is noisy near 0)
		worst = maxf(worst, (before[i][1] as Vector3).distance_to(skel.get_bone_pose_position(i)))
	_check(worst < 1e-5, "no bone moves when no gesture is active (worst change %.6f)" % worst)


func _test_arm_reach() -> void:
	_title("the wrist reaches its target")
	var targets := [
		Vector3(0.03, -0.50, 0.02), Vector3(0.05, 0.0, 0.50), Vector3(0.10, 0.48, 0.06), Vector3(0.50, 0.0, 0.0),
		Vector3(-0.30, -0.26, 0.18), Vector3(0.0, 0.30, 0.30), Vector3(0.22, 0.42, 0.12), Vector3(-0.14, 0.12, 0.24),
		Vector3(0.2, -0.3, -0.25),
	]
	var worst := 0.0
	var worst_name := ""
	for side in 2:
		for t in targets:
			await _fresh()
			var p := GesturePose.new()
			p.arm_active[side] = true
			p.arm_target[side] = t
			gestures.apply_pose_immediately(p)
			var hand := "LeftHand" if side == 0 else "RightHand"
			var upper := "LeftUpperArm" if side == 0 else "RightUpperArm"
			var sign := 1.0 if side == 0 else -1.0
			var expected := _pos(upper) + Vector3(sign * t.x, t.y, t.z)
			var err := _pos(hand).distance_to(expected)
			if err > worst:
				worst = err
				worst_name = "%s %s" % [hand, str(t)]
	_check(worst < 0.01, "18 targets (both arms): wrist within 1 cm of the target (worst %.1f mm at %s)" % [worst * 1000.0, worst_name])


func _test_bone_lengths_and_elbow() -> void:
	_title("limb proportions and elbow direction")
	await _fresh()
	var rest_l1 := skel.get_bone_global_rest(skel.find_bone("RightUpperArm")).origin.distance_to(skel.get_bone_global_rest(skel.find_bone("RightLowerArm")).origin)
	var rest_l2 := skel.get_bone_global_rest(skel.find_bone("RightLowerArm")).origin.distance_to(skel.get_bone_global_rest(skel.find_bone("RightHand")).origin)
	gestures.apply_pose_immediately(_pose(Vector3(0.05, 0.0, 0.30), true))
	var l1 := _pos("RightUpperArm").distance_to(_pos("RightLowerArm"))
	var l2 := _pos("RightLowerArm").distance_to(_pos("RightHand"))
	_check(absf(l1 - rest_l1) < 0.002 and absf(l2 - rest_l2) < 0.002, "upper and lower arm keep their length (%.3f / %.3f m)" % [l1, l2])
	var mid_y := (_pos("RightUpperArm").y + _pos("RightHand").y) * 0.5
	_check(_pos("RightLowerArm").y < mid_y, "a forward-held hand has its elbow hanging down, like a real arm")
	var closer_bend := (_pos("RightLowerArm") - _pos("RightUpperArm")).normalized().dot((_pos("RightHand") - _pos("RightLowerArm")).normalized())
	gestures.apply_pose_immediately(_pose(Vector3(0.04, 0.0, 0.515), true))
	var straight_bend := (_pos("RightLowerArm") - _pos("RightUpperArm")).normalized().dot((_pos("RightHand") - _pos("RightLowerArm")).normalized())
	_check(straight_bend > 0.9 and straight_bend > closer_bend, "a hand near full reach gives an almost straight arm, straighter than a closer one (cos %.3f vs %.3f)" % [straight_bend, closer_bend])
	gestures.apply_pose_immediately(_pose(Vector3(0.0, 0.05, 0.10), true))
	var folded := (_pos("RightLowerArm") - _pos("RightUpperArm")).normalized().dot((_pos("RightHand") - _pos("RightLowerArm")).normalized())
	_check(folded < 0.2, "a hand held close to the shoulder folds the elbow (cos %.2f)" % folded)


func _test_mirror() -> void:
	_title("left and right mirror each other")
	await _fresh()
	var p := GesturePose.new()
	p.arm_active = [true, true]
	p.arm_target = [Vector3(0.20, 0.25, 0.30), Vector3(0.20, 0.25, 0.30)]
	gestures.apply_pose_immediately(p)
	var l := _pos("LeftHand")
	var r := _pos("RightHand")
	_check(absf(l.x + r.x) < 0.005 and absf(l.y - r.y) < 0.005 and absf(l.z - r.z) < 0.005, "the same target gives mirrored wrist positions (%.1f mm off)" % (maxf(absf(l.x + r.x), maxf(absf(l.y - r.y), absf(l.z - r.z))) * 1000.0))
	var le := _pos("LeftLowerArm")
	var re := _pos("RightLowerArm")
	_check(absf(le.x + re.x) < 0.005 and absf(le.y - re.y) < 0.005 and absf(le.z - re.z) < 0.005, "the elbows mirror as well")


func _test_unreachable() -> void:
	_title("impossible targets are handled")
	await _fresh()
	gestures.arms.apply(GesturePose.RIGHT, Vector3(0.0, 0.0, 3.0), 1.0, 0.0)    # three metres away, bypassing the clamp
	var wrist := _pos("RightHand")
	_check(is_finite(wrist.x) and is_finite(wrist.y) and is_finite(wrist.z), "an out-of-reach target gives no NaN")
	var d := wrist.distance_to(_pos("RightUpperArm"))
	_check(d > 0.50 and d < 0.53, "the arm stretches fully towards it instead of breaking (%.3f m)" % d)
	await _fresh()
	gestures.arms.apply(GesturePose.LEFT, Vector3.ZERO, 1.0, 0.0)                  # target exactly at the shoulder
	var w := _pos("LeftHand")
	_check(is_finite(w.x) and is_finite(w.y) and is_finite(w.z), "a target at the shoulder gives no NaN")
	var wild := GesturePose.new()
	wild.arm_active = [true, true]
	wild.arm_target = [Vector3(9, 9, 9), Vector3(-9, -9, -9)]
	gestures.apply_pose_immediately(wild)
	_check(is_finite(_pos("LeftHand").x) and (_pos("RightHand") - _pos("RightUpperArm")).length() <= 0.53, "a wild pose is clamped before it reaches the skeleton")


func _test_head() -> void:
	_title("head")
	await _fresh()
	var p := GesturePose.new()
	p.head_yaw = 40.0
	gestures.apply_pose_immediately(p)
	var fwd := _basis("Head") * Vector3.BACK
	var yaw := rad_to_deg(atan2(fwd.x, fwd.z))
	_check(absf(yaw - 40.0) < 1.5, "head_yaw 40 turns the face 40 degrees to the character's left (%.1f)" % yaw)
	await _fresh()
	p = GesturePose.new()
	p.head_pitch = 30.0
	gestures.apply_pose_immediately(p)
	fwd = _basis("Head") * Vector3.BACK
	_check(fwd.y > 0.45 and fwd.y < 0.55, "head_pitch 30 looks up by 30 degrees (y %.2f)" % fwd.y)
	await _fresh()
	p = GesturePose.new()
	p.head_tilt = 20.0
	gestures.apply_pose_immediately(p)
	var up := _basis("Head") * Vector3.UP
	_check(up.x > 0.30 and up.x < 0.38, "head_tilt 20 tilts the head towards the left shoulder (x %.2f)" % up.x)


func _test_torso_and_shrug() -> void:
	_title("torso and shoulders")
	await _fresh()
	var rest_head := _pos("Head")
	var p := GesturePose.new()
	p.torso_lean = 40.0
	gestures.apply_pose_immediately(p)
	var up := _basis("UpperChest") * Vector3.UP
	_check(absf(up.z - sin(deg_to_rad(40.0))) < 0.03, "torso_lean 40 bends the chest forward by 40 degrees (z %.2f)" % up.z)
	_check(_pos("Head").z > rest_head.z + 0.2, "the head moves forward with the lean")
	await _fresh()
	p = GesturePose.new()
	p.torso_side = 20.0
	gestures.apply_pose_immediately(p)
	_check(_basis("UpperChest").y.x > 0.30, "torso_side 20 leans the chest to the left")
	await _fresh()
	p = GesturePose.new()
	p.torso_twist = 30.0
	gestures.apply_pose_immediately(p)
	_check(absf((_basis("UpperChest") * Vector3.BACK).x - sin(deg_to_rad(30.0))) < 0.03, "torso_twist 30 turns the chest to the left")
	await _fresh()
	var l0 := _pos("LeftUpperArm").y
	var r0 := _pos("RightUpperArm").y
	p = GesturePose.new()
	p.shrug = 1.0
	gestures.apply_pose_immediately(p)
	_check(_pos("LeftUpperArm").y > l0 + 0.03 and _pos("RightUpperArm").y > r0 + 0.03, "shrug raises both shoulders (%.1f / %.1f cm)" % [(_pos("LeftUpperArm").y - l0) * 100.0, (_pos("RightUpperArm").y - r0) * 100.0])


func _test_crouch_and_kneel() -> void:
	_title("crouch and kneel")
	await _fresh()
	var hips0 := _pos("Hips")
	var foot0 := {"l": _pos("LeftFoot"), "r": _pos("RightFoot")}
	var leg_len := _pos("LeftUpperLeg").distance_to(_pos("LeftLowerLeg"))
	var p := GesturePose.new()
	p.posture = GesturePose.Posture.CROUCH
	gestures.apply_pose_immediately(p)
	_check(absf((hips0.y - _pos("Hips").y) - 0.30) < 0.01, "crouch lowers the hips by 30 cm")
	_check(_pos("LeftFoot").distance_to(foot0["l"]) < 0.02 and _pos("RightFoot").distance_to(foot0["r"]) < 0.02, "the feet stay planted while crouching (%.1f mm)" % (_pos("LeftFoot").distance_to(foot0["l"]) * 1000.0))
	_check(_pos("LeftLowerLeg").y > 0.05 and _pos("LeftLowerLeg").z > _pos("LeftUpperLeg").z + 0.05, "the knees bend forward and stay above the floor")
	_check(absf(_pos("LeftUpperLeg").distance_to(_pos("LeftLowerLeg")) - leg_len) < 0.002, "the thigh keeps its length")
	await _fresh()
	p = GesturePose.new()
	p.posture = GesturePose.Posture.KNEEL
	gestures.apply_pose_immediately(p)
	_check(absf((hips0.y - _pos("Hips").y) - 0.46) < 0.01, "kneel lowers the hips by 46 cm")
	var knee := _pos("LeftLowerLeg")
	_check(knee.y > -0.01 and knee.y < 0.14, "the knee rests on the floor (y %.3f)" % knee.y)
	_check(absf(_pos("LeftFoot").z + 0.38) < 0.03, "the shins lie back along the floor (ankle z %.2f)" % _pos("LeftFoot").z)
	var side_sym := absf(_pos("LeftLowerLeg").y - _pos("RightLowerLeg").y) < 0.005 and absf(_pos("LeftLowerLeg").z - _pos("RightLowerLeg").z) < 0.005
	_check(side_sym, "both legs kneel the same way")


func _test_combination() -> void:
	_title("gestures combine")
	await _fresh()
	var p := GestureLibrary.get_pose("hold_up_3")                 # right arm raised, three fingers
	p.arm_active[GesturePose.LEFT] = true
	p.arm_target[GesturePose.LEFT] = Vector3(0.45, 0.05, 0.05)    # left arm pointing out to the left
	p.head_yaw = 35.0
	p.torso_lean = 25.0
	p.posture = GesturePose.Posture.CROUCH
	gestures.apply_pose_immediately(p)
	var chest := _basis("UpperChest")
	var rel := chest.inverse() * (_pos("RightHand") - _pos("RightUpperArm"))
	var want: Vector3 = p.arm_target[GesturePose.RIGHT]
	var expected := Vector3(-want.x, want.y, want.z)              # right arm: outward = -x of the chest
	_check(rel.distance_to(expected) < 0.012, "after leaning and crouching the right hand is still where it was asked to be, relative to the chest (%.1f mm)" % (rel.distance_to(expected) * 1000.0))
	_check(gestures.hands.shape_name(GesturePose.RIGHT) == "Three", "the right hand shows three fingers")
	_check(gestures.hands.shape_name(GesturePose.LEFT) == "Relaxed", "the left hand is unaffected")
	var yaw := rad_to_deg(atan2((_basis("Head") * Vector3.BACK).x, (_basis("Head") * Vector3.BACK).z))
	_check(yaw > 25.0, "the head is still turned (%.0f degrees from forward, includes the lean)" % yaw)
	_check(is_finite(_pos("LeftHand").x) and is_finite(_pos("RightFoot").y), "everything stays finite")


func _test_network_equivalence() -> void:
	_title("remote players see the same pose")
	await _fresh()
	var p := GestureLibrary.get_pose("hold_up_4")
	p.arm_active[GesturePose.LEFT] = true
	p.arm_target[GesturePose.LEFT] = Vector3(-0.28, -0.1, 0.22)
	p.head_yaw = -28.0
	p.torso_lean = 18.0
	gestures.apply_pose_immediately(p)
	var local := [_pos("LeftHand"), _pos("RightHand"), _pos("Head")]
	await _fresh()
	gestures.apply_pose_immediately(GesturePose.unpack(p.pack()))
	var remote := [_pos("LeftHand"), _pos("RightHand"), _pos("Head")]
	var worst := 0.0
	for i in 3:
		worst = maxf(worst, (local[i] as Vector3).distance_to(remote[i]))
	_check(worst < 0.012, "a pose that crossed the network lands within 1.2 cm of the local one (%.1f mm)" % (worst * 1000.0))
	var other := GesturePose.unpack(p.pack())
	_check(other.equals(p.quantized()), "every receiver decodes the same pose")


func _test_smoothing() -> void:
	_title("smooth motion")
	await _fresh()
	gestures.set_target_pose(GestureLibrary.get_pose("hands_up"))
	var before := _pos("RightHand")
	gestures._step(1.0 / 60.0)
	gestures._apply()
	var one_frame := _pos("RightHand")
	_check(one_frame.distance_to(before) > 0.0005 and one_frame.y < before.y + 0.25, "after one frame the hand has started to move but has not jumped there")
	for i in 120:
		gestures._step(1.0 / 60.0)
		gestures._apply()
	var settled := _pos("RightHand")
	await _fresh()
	gestures.apply_pose_immediately(GestureLibrary.get_pose("hands_up"))
	_check(settled.distance_to(_pos("RightHand")) < 0.01, "after two seconds the smoothed pose has arrived at the target")
	gestures.set_target_pose(GesturePose.new())
	for i in 200:
		gestures._step(1.0 / 60.0)
		gestures._apply()
	_check(gestures._arm_weight[0] < 0.01 and gestures._arm_weight[1] < 0.01, "releasing the gesture hands the arms back to the animator")


func _snapshot() -> Array:
	var out: Array = []
	for i in skel.get_bone_count():
		out.append([skel.get_bone_pose_rotation(i), skel.get_bone_pose_position(i)])
	return out


func _difference(a: Array, b: Array) -> float:
	var worst := 0.0
	for i in a.size():
		var qa: Quaternion = a[i][0]
		var qb: Quaternion = b[i][0]
		worst = maxf(worst, minf((qa - qb).length(), (qa + qb).length()))
		worst = maxf(worst, (a[i][1] as Vector3).distance_to(b[i][1]))
	return worst


func _test_no_accumulation() -> void:
	_title("the gesture layer never piles up")
	await _fresh()
	var rest := _snapshot()
	var busy := GestureLibrary.get_pose("shrug")
	busy.head_yaw = 30.0
	busy.torso_lean = 25.0
	busy.posture = GesturePose.Posture.CROUCH
	gestures.apply_pose_immediately(busy)
	var once := _snapshot()
	for i in 25:
		gestures.apply_pose_immediately(busy)
	_check(_difference(once, _snapshot()) < 1e-5, "applying the same pose 26 times gives exactly the pose of applying it once (%.7f)" % _difference(once, _snapshot()))
	_check(_difference(rest, once) > 0.05, "...and that pose really is different from the rest pose")
	gestures.apply_pose_immediately(GesturePose.new())
	_check(_difference(rest, _snapshot()) < 1e-5, "returning to neutral puts every bone back exactly where the animator had it (%.7f)" % _difference(rest, _snapshot()))
	for name in ["kneel", "crouch", "bow", "think", "arms_out", "hold_up_5"]:
		gestures.apply_pose_immediately(GestureLibrary.get_pose(name))
	gestures.apply_pose_immediately(GesturePose.new())
	_check(_difference(rest, _snapshot()) < 1e-5, "after a whole sequence of gestures a neutral pose is again the original pose")

	# An animator that rewrites a bone every frame: our change must sit on top of ITS newest value, not on old ones.
	await _fresh()
	var head := skel.find_bone("Head")
	var p := GesturePose.new()
	p.head_yaw = 30.0
	var first_anim := Quaternion(Vector3.RIGHT, deg_to_rad(10.0))
	var second_anim := Quaternion(Vector3.RIGHT, deg_to_rad(-20.0))
	skel.set_bone_pose_rotation(head, first_anim)
	gestures.apply_pose_immediately(p)
	skel.set_bone_pose_rotation(head, second_anim)               # the animator writes a new value
	gestures.apply_pose_immediately(p)
	var expected := second_anim * Quaternion.IDENTITY.slerp(Quaternion(Vector3.UP, deg_to_rad(30.0)), 0.6)
	var got := skel.get_bone_pose_rotation(head)
	_check(minf((got - expected).length(), (got + expected).length()) < 1e-5, "when the animator moves a bone, the gesture is applied on top of the animator's newest pose")

	# Switching the layer off hands every bone back.
	await _fresh()
	rest = _snapshot()
	gestures.apply_pose_immediately(busy)
	gestures.release()
	_check(_difference(rest, _snapshot()) < 1e-5, "release() hands all bones back to the animator")
	gestures.apply_pose_immediately(busy)
	model.remove_child(gestures)              # leaving the tree releases the bones as well
	_check(_difference(rest, _snapshot()) < 1e-5, "removing the controller from the scene also restores the pose")
	model.add_child(gestures)


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("  PASS  ", label)
	else:
		failed += 1
		print("  FAIL  ", label)


func _title(value: String) -> void:
	print("\n== ", value)
