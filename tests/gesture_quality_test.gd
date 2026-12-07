extends SceneTree
## Precision and smoothness of the gestures, measured on the real character: where fingertips, palms and thumbs end up,
## that hands never pass through the body, and that motion is smooth and frame-rate independent.
## Run with: godot --headless --path . --script res://tests/gesture_quality_test.gd

const CHARACTER := "res://assets/common/characters/character_base.glb"
var passed := 0
var failed := 0
var skel: Skeleton3D
var g: GestureController
var model: Node3D


func _init() -> void:
	call_deferred("_run")


func _fresh() -> void:
	if model != null:
		model.queue_free()
		await process_frame
	model = (load(CHARACTER) as PackedScene).instantiate() as Node3D
	root.add_child(model)
	g = GestureController.new()
	model.add_child(g)
	g.setup(model)
	skel = g.skeleton
	await process_frame


func _pos(bone: String) -> Vector3:
	return skel.get_bone_global_pose(skel.find_bone(bone)).origin


func _run() -> void:
	await _test_library_gestures()
	await _test_natural_hand()
	await _test_body_avoidance()
	await _test_elbow()
	await _test_smooth_arm_motion()
	await _test_frame_rate_independence()
	await _test_network_staircase()
	await _test_release_and_body_smoothing()
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _test_library_gestures() -> void:
	_title("every gesture ends up where a person would expect")
	var chin := Vector3(0.0, 1.555, 0.10)
	await _fresh()
	g.apply_pose_immediately(GestureLibrary.get_pose("think"))
	var d := g.hands.finger_tip(GesturePose.RIGHT).distance_to(chin)
	_check(d < 0.07, "think: the fingertips are at the chin (%.1f cm away)" % (d * 100.0))
	for n in 5:
		await _fresh()
		g.apply_pose_immediately(GestureLibrary.get_pose("hold_up_%d" % (n + 1)))
		var palm := g.hands.palm_normal(GesturePose.RIGHT)
		_check(palm.z > 0.75, "hold_up_%d: the palm faces the observers (z %.2f)" % [n + 1, palm.z])
		var hand := _pos("RightHand")
		_check(hand.y > 1.6 and g.hands.finger_tip(GesturePose.RIGHT).y > hand.y + 0.1, "hold_up_%d: the hand is raised with the fingers pointing up" % [n + 1])
	await _fresh()
	g.apply_pose_immediately(GestureLibrary.get_pose("thumbs_up"))
	var thumb := g.hands.thumb_direction(GesturePose.RIGHT)
	_check(thumb.y > 0.85, "thumbs_up: the thumb points up (y %.2f)" % thumb.y)
	await _fresh()
	g.apply_pose_immediately(GestureLibrary.get_pose("point_forward"))
	var tip_dir := (g.hands.finger_tip(GesturePose.RIGHT) - _pos("RightHand")).normalized()
	var forearm := (_pos("RightHand") - _pos("RightLowerArm")).normalized()
	_check(tip_dir.z > 0.85 and tip_dir.dot(forearm) > 0.95, "point_forward: the finger points forward, along the forearm (z %.2f, aligned %.2f)" % [tip_dir.z, tip_dir.dot(forearm)])
	await _fresh()
	g.apply_pose_immediately(GestureLibrary.get_pose("shrug"))
	_check(g.hands.palm_normal(GesturePose.LEFT).y > 0.55 and g.hands.palm_normal(GesturePose.RIGHT).y > 0.55, "shrug: both palms turn up (%.2f / %.2f)" % [g.hands.palm_normal(GesturePose.LEFT).y, g.hands.palm_normal(GesturePose.RIGHT).y])
	await _fresh()
	g.apply_pose_immediately(GestureLibrary.get_pose("hands_up"))
	_check(_pos("LeftHand").y > 1.8 and _pos("RightHand").y > 1.8, "hands_up: both hands are above the head")
	_check(g.hands.palm_normal(GesturePose.LEFT).z > 0.75 and g.hands.palm_normal(GesturePose.RIGHT).z > 0.75, "hands_up: the palms face forward")
	await _fresh()
	g.apply_pose_immediately(GestureLibrary.get_pose("cross_arms"))
	_check(_pos("RightHand").x > 0.05 and _pos("LeftHand").x < -0.05, "cross_arms: the wrists really cross the middle of the body")


func _test_natural_hand() -> void:
	_title("the hand turns the way a real hand does")
	await _fresh()
	var p := GesturePose.new()
	p.arm_active[GesturePose.RIGHT] = true
	p.arm_target[GesturePose.RIGHT] = Vector3(0.25, 0.0, 0.40)          # arm held out, level
	g.apply_pose_immediately(p)
	var palm_level := g.hands.palm_normal(GesturePose.RIGHT)
	_check(palm_level.y < -0.8, "a level arm has its palm facing down (y %.2f)" % palm_level.y)
	p.arm_target[GesturePose.RIGHT] = GesturePose.ARM_DOWN
	g.apply_pose_immediately(p)
	var palm_down := g.hands.palm_normal(GesturePose.RIGHT)
	_check(palm_down.x > 0.6, "a hanging arm has its palm towards the thigh (x %.2f)" % palm_down.x)
	p.arm_target[GesturePose.RIGHT] = Vector3(0.10, 0.35, 0.20)
	g.apply_pose_immediately(p)
	_check(g.hands.palm_normal(GesturePose.RIGHT).z > 0.6, "a raised forearm has its palm forward")
	p.arm_target[GesturePose.RIGHT] = Vector3(0.25, 0.0, 0.40)
	g.apply_pose_immediately(p)
	var base_palm := g.hands.palm_normal(GesturePose.RIGHT)
	p.hand_roll[GesturePose.RIGHT] = 90.0
	g.apply_pose_immediately(p)
	var angle := rad_to_deg(base_palm.angle_to(g.hands.palm_normal(GesturePose.RIGHT)))
	_check(absf(angle - 90.0) < 4.0, "roll is an extra turn on top of the natural hand: 90 gives a quarter turn (%.0f degrees)" % angle)
	p.hand_roll[GesturePose.RIGHT] = 0.0
	g.apply_pose_immediately(p)
	var mirror := GesturePose.new()
	mirror.arm_active[GesturePose.LEFT] = true
	mirror.arm_target[GesturePose.LEFT] = Vector3(0.25, 0.0, 0.40)
	g.apply_pose_immediately(mirror)
	var left_palm := g.hands.palm_normal(GesturePose.LEFT)
	_check(absf(left_palm.y - base_palm.y) < 0.05, "the left hand turns exactly like the right")


func _test_body_avoidance() -> void:
	_title("hands never pass through the body")
	await _fresh()
	var p := GesturePose.new()
	for side in 2:
		p.arm_active[side] = true
		p.arm_target[side] = Vector3(-0.18, -0.05, 0.02)                  # a point inside the chest
	g.apply_pose_immediately(p)
	var chest := skel.get_bone_global_pose(skel.find_bone("UpperChest"))
	var worst := 9.0
	for bone in ["LeftHand", "RightHand"]:
		var local: Vector3 = chest.affine_inverse() * _pos(bone)
		var e := pow(local.x / ArmController.TORSO_HALF_WIDTH, 2.0) + pow(local.z / ArmController.TORSO_HALF_DEPTH, 2.0)
		worst = minf(worst, e)
	_check(worst >= 1.0, "a target inside the torso is moved to its surface (body ellipse value %.2f, 1 = on the surface)" % worst)
	_check(_pos("RightHand").z > 0.14, "and in front of the body, not behind it")
	var normal := GestureLibrary.get_pose("hold_up_3")
	g.apply_pose_immediately(normal)
	var want := Vector3(-normal.arm_target[GesturePose.RIGHT].x, normal.arm_target[GesturePose.RIGHT].y, normal.arm_target[GesturePose.RIGHT].z)
	var rel: Vector3 = _pos("RightHand") - _pos("RightUpperArm")
	_check(rel.distance_to(want) < 0.01, "a target outside the body is reached exactly (%.1f mm)" % (rel.distance_to(want) * 1000.0))


func _test_elbow() -> void:
	_title("the elbow")
	await _fresh()
	var p := GesturePose.new()
	p.arm_active[GesturePose.RIGHT] = true
	p.arm_target[GesturePose.RIGHT] = Vector3(0.10, 0.35, 0.25)
	g.apply_pose_immediately(p)
	var out_high := _pos("RightUpperArm").x - _pos("RightLowerArm").x
	_check(out_high > 0.10, "with the hand raised the elbow swings out to the side (%.0f cm)" % (out_high * 100.0))
	_check(_pos("RightLowerArm").y < _pos("RightHand").y - 0.1, "and stays below the hand")
	p.arm_target[GesturePose.RIGHT] = Vector3(0.05, -0.25, 0.30)
	g.apply_pose_immediately(p)
	_check(_pos("RightLowerArm").y > _pos("RightHand").y - 0.2 and _pos("RightLowerArm").y < _pos("RightUpperArm").y, "with a low hand the elbow hangs below the shoulder")


## Wrist positions while the arm moves from rest to a target, one sample per frame.
func _record(frames: int, dt: float, setup: Callable) -> Array:
	await _fresh()
	setup.call()
	var path: Array = []
	for i in frames:
		g._step(dt)
		g._apply()
		path.append(_pos("RightHand"))
	return path


func _test_smooth_arm_motion() -> void:
	_title("arm motion is smooth")
	var path: Array = await _record(120, 1.0 / 60.0, func() -> void: g.set_target_pose(GestureLibrary.get_pose("hands_up")))
	var final: Vector3 = path.back()
	var prev_dist := (path[0] as Vector3).distance_to(final)
	var worst_back := 0.0
	var max_step := 0.0
	var max_accel := 0.0
	var prev_step := 0.0
	var first_move := 0.0
	for i in range(1, path.size()):
		var dist := (path[i] as Vector3).distance_to(final)
		worst_back = maxf(worst_back, dist - prev_dist)
		prev_dist = dist
		var step := (path[i] as Vector3).distance_to(path[i - 1])
		if i == 1:
			first_move = step
		max_step = maxf(max_step, step)
		max_accel = maxf(max_accel, absf(step - prev_step))
		prev_step = step
	_check(worst_back < 0.01, "the hand moves steadily towards its target and never swings back (worst %.1f mm)" % (worst_back * 1000.0))
	_check(max_step < 0.07, "no frame moves the hand more than 7 cm (largest %.1f cm)" % (max_step * 100.0))
	_check(max_accel < 0.04, "speed changes gradually: no frame changes the speed by more than 4 cm (%.1f cm)" % (max_accel * 100.0))
	_check(first_move < max_step * 0.6, "it eases in: the first frame is slow (%.1f cm) compared with the fastest (%.1f cm)" % [first_move * 100.0, max_step * 100.0])
	_check(((path[119] as Vector3) - (path[100] as Vector3)).length() < 0.003, "and it has arrived and stopped after about two seconds")
	var reached := -1
	for i in path.size():
		if (path[i] as Vector3).distance_to(final) < 0.02:
			reached = i
			break
	_check(reached > 10 and reached < 60, "the move takes a natural time: %d ms to get within 2 cm" % int(reached * 1000.0 / 60.0))

	# changing your mind in mid-air must not jerk
	var path2: Array = await _record(120, 1.0 / 60.0, func() -> void: g.set_target_pose(GestureLibrary.get_pose("hands_up")))
	await _fresh()
	g.set_target_pose(GestureLibrary.get_pose("hands_up"))
	var path3: Array = []
	for i in 90:
		if i == 18:
			g.set_target_pose(GestureLibrary.get_pose("point_forward"))
		g._step(1.0 / 60.0)
		g._apply()
		path3.append(_pos("RightHand"))
	var worst_change := 0.0
	for i in range(2, path3.size()):
		var s1 := (path3[i] as Vector3).distance_to(path3[i - 1])
		var s0 := (path3[i - 1] as Vector3).distance_to(path3[i - 2])
		worst_change = maxf(worst_change, absf(s1 - s0))
	_check(worst_change < 0.04, "changing the target in mid-motion does not make the hand jerk (speed change %.1f cm per frame)" % (worst_change * 100.0))


func _test_frame_rate_independence() -> void:
	_title("the same at any frame rate")
	var slow: Array = await _record(30, 1.0 / 30.0, func() -> void: g.set_target_pose(GestureLibrary.get_pose("hands_up")))
	var fast: Array = await _record(144, 1.0 / 144.0, func() -> void: g.set_target_pose(GestureLibrary.get_pose("hands_up")))
	var mid := (slow[5] as Vector3).distance_to(fast[28])            # 0.2 s (6 steps of 1/30 s vs 29 steps of 1/144 s)
	var end := (slow[29] as Vector3).distance_to(fast[143])          # 1 s
	_check(mid < 0.04 and end < 0.01, "30 fps and 144 fps give the same motion (0.2 s: %.1f cm apart, 1 s: %.1f mm apart)" % [mid * 100.0, end * 1000.0])


func _test_network_staircase() -> void:
	_title("poses arriving 15 times a second still look smooth")
	await _fresh()
	var pose := GesturePose.new()
	pose.arm_active[GesturePose.RIGHT] = true
	pose.arm_target[GesturePose.RIGHT] = Vector3(0.10, 0.0, 0.35)
	g.apply_pose_immediately(pose)
	var path: Array = []
	var raw_step := 0.0
	for frame in 120:
		if frame % 4 == 0:                                   # a new network pose every 4th frame at 60 fps
			var progress := float(frame) / 120.0
			var t := Vector3(0.10, progress * 0.45, 0.35)
			if frame > 0:
				raw_step = maxf(raw_step, t.distance_to(pose.arm_target[GesturePose.RIGHT]))
			pose.arm_target[GesturePose.RIGHT] = t
			g.set_target_pose(pose)
		g._step(1.0 / 60.0)
		g._apply()
		path.append(_pos("RightHand"))
	var worst := 0.0
	var worst_accel := 0.0
	for i in range(30, path.size()):
		var s1 := (path[i] as Vector3).distance_to(path[i - 1])
		var s0 := (path[i - 1] as Vector3).distance_to(path[i - 2])
		worst = maxf(worst, s1)
		worst_accel = maxf(worst_accel, absf(s1 - s0))
	_check(worst < raw_step * 0.7, "the stair steps are smoothed out: no frame moves more than a stair (%.1f mm vs %.1f mm)" % [worst * 1000.0, raw_step * 1000.0])
	_check(worst_accel < 0.003, "and the speed hardly changes from frame to frame (%.1f mm)" % (worst_accel * 1000.0))


func _test_release_and_body_smoothing() -> void:
	_title("releasing and body motion are smooth too")
	await _fresh()
	g.apply_pose_immediately(GestureLibrary.get_pose("hands_up"))
	g.set_target_pose(GesturePose.new())
	var rest_wrist := Vector3.ZERO
	var path: Array = []
	var handover_frame := -1
	for i in 120:
		g._step(1.0 / 60.0)
		g._apply()
		path.append(_pos("RightHand"))
		if handover_frame < 0 and not g._engaged[GesturePose.RIGHT]:
			handover_frame = i
	var worst_step := 0.0
	var steady := true
	var start_dist: float = (path[0] as Vector3).distance_to(path.back())
	var prev_dist := start_dist
	for i in range(1, path.size()):
		worst_step = maxf(worst_step, (path[i] as Vector3).distance_to(path[i - 1]))
		var dist := (path[i] as Vector3).distance_to(path.back())
		if dist > prev_dist + 0.01:
			steady = false
		prev_dist = dist
	_check(worst_step < 0.07 and steady, "letting go: the hand travels back smoothly in a straight line, no frame more than 7 cm (largest %.1f cm)" % (worst_step * 100.0))
	_check(handover_frame > 5 and handover_frame < 80, "the arm is handed back to the animator after the hand has arrived (frame %d, %.0f ms)" % [handover_frame, handover_frame * 1000.0 / 60.0])
	var jump_at_handover := 0.0
	if handover_frame > 0 and handover_frame + 3 < path.size():
		jump_at_handover = (path[handover_frame - 1] as Vector3).distance_to(path[handover_frame + 2])
	_check(jump_at_handover < 0.02, "and the handover itself is invisible: the hand moves %.1f mm across it" % (jump_at_handover * 1000.0))
	_check(g._arm_weight[0] < 0.01 and g._arm_weight[1] < 0.01, "after that the gesture layer no longer touches the arms")
	await _fresh()
	var p := GesturePose.new()
	p.torso_lean = 40.0
	p.head_yaw = 50.0
	p.posture = GesturePose.Posture.CROUCH
	g.set_target_pose(p)
	var hips: Array = []
	for i in 90:
		g._step(1.0 / 60.0)
		g._apply()
		hips.append(_pos("Hips").y)
	var worst_hip := 0.0
	var overshoot := 0.0
	for i in range(1, hips.size()):
		worst_hip = maxf(worst_hip, absf(hips[i] - hips[i - 1]))
		overshoot = maxf(overshoot, (hips[i] as float) < (hips.back() as float) - 0.002 and true if false else 0.0)
	var lowest: float = hips.min()
	_check(worst_hip < 0.02, "crouching is a smooth drop, not a jump (largest frame %.1f mm)" % (worst_hip * 1000.0))
	_check(lowest > (hips.back() as float) - 0.003, "the body does not overshoot when it settles into the crouch")


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("  PASS  ", label)
	else:
		failed += 1
		print("  FAIL  ", label)


func _title(value: String) -> void:
	print("\n== ", value)
