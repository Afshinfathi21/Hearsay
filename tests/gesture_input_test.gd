extends SceneTree
## Mouse and keyboard -> GesturePose.
## Run with: godot --headless --path . --script res://tests/gesture_input_test.gd

var passed := 0
var failed := 0
var input: GestureInput


func _init() -> void:
	call_deferred("_run")


func _mouse_button(button: int, pressed: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	return e


func _motion(dx: float, dy: float) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.relative = Vector2(dx, dy)
	return e


func _key(code: Key, pressed := true, shift := false) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	e.shift_pressed = shift
	return e


func _fresh() -> void:
	if input != null:
		input.queue_free()
		await process_frame
	input = GestureInput.new()
	root.add_child(input)
	await process_frame


func _run() -> void:
	await _fresh()
	await _test_hands_with_the_mouse()
	await _test_hand_keys()
	await _test_posture_and_body()
	await _test_head()
	await _test_quick_slots_and_reset()
	await _test_feeds_the_controller()
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _test_hands_with_the_mouse() -> void:
	_title("moving the hands")
	await _fresh()
	_check(input.pose.is_neutral(), "nothing happens until the player does something")
	input._input(_mouse_button(MOUSE_BUTTON_RIGHT, true))
	_check(input.pose.arm_active[GesturePose.RIGHT] and not input.pose.arm_active[GesturePose.LEFT], "holding the right mouse button raises the right arm")
	_check((input.pose.arm_target[GesturePose.RIGHT] as Vector3).is_equal_approx(GestureInput.ARM_START), "a newly raised hand starts in front of the shoulder")
	var before: Vector3 = input.pose.arm_target[GesturePose.RIGHT]
	input._input(_motion(100.0, 0.0))
	var after: Vector3 = input.pose.arm_target[GesturePose.RIGHT]
	_check(after.x > before.x, "moving the mouse right moves the right hand towards the character's right (outward)")
	input._input(_motion(0.0, -100.0))
	_check((input.pose.arm_target[GesturePose.RIGHT] as Vector3).y > after.y, "moving the mouse up raises the hand")
	input._input(_mouse_button(MOUSE_BUTTON_WHEEL_UP, true))
	_check((input.pose.arm_target[GesturePose.RIGHT] as Vector3).z > before.z, "the wheel reaches the hand forward")
	input._input(_mouse_button(MOUSE_BUTTON_RIGHT, false))
	var latched: Vector3 = input.pose.arm_target[GesturePose.RIGHT]
	input._input(_motion(300.0, 300.0))
	_check((input.pose.arm_target[GesturePose.RIGHT] as Vector3).is_equal_approx(latched), "after releasing the button the hand stays where it is")
	_check(input.pose.arm_active[GesturePose.RIGHT], "the arm stays raised")

	await _fresh()
	input._input(_mouse_button(MOUSE_BUTTON_LEFT, true))
	var l0: Vector3 = input.pose.arm_target[GesturePose.LEFT]
	input._input(_motion(100.0, 0.0))
	_check((input.pose.arm_target[GesturePose.LEFT] as Vector3).x < l0.x, "for the left hand the mouse direction is mirrored (right = across the body)")
	for i in 40:
		input._input(_motion(500.0, -500.0))
		input._input(_mouse_button(MOUSE_BUTTON_WHEEL_UP, true))
	_check((input.pose.arm_target[GesturePose.LEFT] as Vector3).length() <= GesturePose.MAX_REACH + 0.0001, "the hand can never be dragged beyond the arm's reach")
	input._input(_mouse_button(MOUSE_BUTTON_LEFT, false))
	input.pose.arm_active[GesturePose.LEFT] = false
	input.lower_arms()
	_check(not input.pose.arm_active[GesturePose.LEFT] and input.pose.hand[0] == GesturePose.Hand.RELAXED, "R lowers the arms")


func _test_hand_keys() -> void:
	_title("hand shapes")
	await _fresh()
	input._input(_mouse_button(MOUSE_BUTTON_RIGHT, true))
	input._input(_mouse_button(MOUSE_BUTTON_RIGHT, false))
	var expected := {KEY_F: GesturePose.Hand.FIST, KEY_G: GesturePose.Hand.OPEN, KEY_X: GesturePose.Hand.POINT, KEY_Y: GesturePose.Hand.THUMBS_UP,
		KEY_B: GesturePose.Hand.RELAXED, KEY_1: GesturePose.Hand.ONE, KEY_2: GesturePose.Hand.TWO, KEY_3: GesturePose.Hand.THREE,
		KEY_4: GesturePose.Hand.FOUR, KEY_5: GesturePose.Hand.FIVE}
	var ok := true
	for code in expected:
		input._input(_key(code))
		if input.pose.hand[GesturePose.RIGHT] != expected[code]:
			ok = false
	_check(ok, "F G X Y B and 1 to 5 select the matching hand shape")
	input._input(_mouse_button(MOUSE_BUTTON_LEFT, true))
	input._input(_mouse_button(MOUSE_BUTTON_LEFT, false))
	input._input(_key(KEY_3))
	_check(input.pose.hand[GesturePose.LEFT] == GesturePose.Hand.THREE and input.pose.hand[GesturePose.RIGHT] == GesturePose.Hand.FIVE, "hand keys act on the hand used last, the other keeps its shape")
	input._input(_key(KEY_BRACKETRIGHT))
	input._input(_key(KEY_BRACKETRIGHT))
	_check(is_equal_approx(input.pose.hand_roll[GesturePose.LEFT], 40.0), "] rolls the wrist")
	for i in 20:
		input._input(_key(KEY_BRACKETLEFT))
	_check(input.pose.hand_roll[GesturePose.LEFT] >= -GesturePose.ROLL_MAX, "wrist roll is limited")


func _test_posture_and_body() -> void:
	_title("posture and body")
	await _fresh()
	input._input(_key(KEY_C))
	_check(input.pose.posture == GesturePose.Posture.CROUCH, "C crouches")
	input._input(_key(KEY_C))
	_check(input.pose.posture == GesturePose.Posture.STAND, "C again stands up")
	input._input(_key(KEY_Z))
	_check(input.pose.posture == GesturePose.Posture.KNEEL, "Z kneels")
	input._input(_key(KEY_C))
	_check(input.pose.posture == GesturePose.Posture.CROUCH, "C while kneeling switches to crouch")
	input._input(_key(KEY_Q, true))
	input._process(0.016)
	_check(input.pose.torso_lean > 30.0, "holding Q bends forward")
	input._input(_key(KEY_Q, false))
	input._process(0.016)
	_check(is_zero_approx(input.pose.torso_lean), "releasing Q stands up straight")
	input._input(_key(KEY_E, true))
	input._process(0.016)
	var left_lean := input.pose.torso_side
	input._input(_key(KEY_SHIFT, true))
	input._process(0.016)
	_check(left_lean > 0.0 and input.pose.torso_side < 0.0, "E leans left, Shift + E leans right")
	input._input(_key(KEY_E, false))
	input._input(_key(KEY_SHIFT, false))
	input._input(_key(KEY_H, true))
	input._process(0.016)
	_check(is_equal_approx(input.pose.shrug, 1.0), "holding H shrugs")
	input._input(_key(KEY_H, false))
	input._process(0.016)
	_check(is_zero_approx(input.pose.shrug), "releasing H lowers the shoulders")


func _test_head() -> void:
	_title("head")
	await _fresh()
	input._input(_key(KEY_CTRL, true))
	input._input(_motion(100.0, 0.0))
	_check(input.pose.head_yaw < -10.0, "Ctrl + mouse right turns the head to the character's right")
	input._input(_motion(0.0, -100.0))
	_check(input.pose.head_pitch > 10.0, "Ctrl + mouse up looks up")
	input._input(_mouse_button(MOUSE_BUTTON_WHEEL_UP, true))
	_check(input.pose.head_tilt > 0.0, "Ctrl + wheel tilts the head")
	input._input(_key(KEY_CTRL, false))
	var yaw := input.pose.head_yaw
	input._input(_motion(100.0, 0.0))
	_check(is_equal_approx(input.pose.head_yaw, yaw), "without Ctrl the mouse does not move the head (it belongs to the camera)")
	_check(not input.pose.arm_active[0] and not input.pose.arm_active[1], "head movement does not raise any arm")


func _test_quick_slots_and_reset() -> void:
	_title("quick slots")
	await _fresh()
	input._input(_key(KEY_F2))
	_check(input.pose.arm_active[0] and input.pose.arm_active[1] and (input.pose.arm_target[0] as Vector3).x < 0.0, "F2 crosses the arms")
	input._input(_key(KEY_F1))
	input._process(0.016)
	_check(input.pose.shrug == 1.0, "F1 shrugs and the shrug stays after the key is released")
	input._input(_key(KEY_F3))
	_check(input.pose.arm_active[GesturePose.RIGHT] and not input.pose.arm_active[GesturePose.LEFT], "F3 puts the right hand to the chin")
	input.pose.head_yaw = 40.0
	input._input(_key(KEY_F5))
	_check(input.pose.is_neutral(), "F5 resets everything")
	input._input(_key(KEY_F4))
	input._input(_key(KEY_BACKSPACE))
	input._process(0.016)
	_check(input.pose.is_neutral(), "Backspace resets everything too")
	_check(GestureInput.help_text().contains("F1") and GestureInput.help_text().contains("CTRL"), "the on-screen help lists the controls")
	input.enabled = false
	input._input(_key(KEY_C))
	_check(input.pose.posture == GesturePose.Posture.STAND, "a disabled input layer ignores everything")


func _test_feeds_the_controller() -> void:
	_title("feeds the gesture controller")
	await _fresh()
	var model := (load("res://assets/common/characters/character_base.glb") as PackedScene).instantiate() as Node3D
	root.add_child(model)
	var g := GestureController.new()
	model.add_child(g)
	g.setup(model)
	input.controller = g
	input._input(_mouse_button(MOUSE_BUTTON_RIGHT, true))
	input._input(_mouse_button(MOUSE_BUTTON_RIGHT, false))
	input._input(_key(KEY_3))
	input._process(0.016)
	_check(g.target.arm_active[GesturePose.RIGHT] and g.target.hand[GesturePose.RIGHT] == GesturePose.Hand.THREE, "the controller receives the player's pose every frame")
	for i in 90:
		g._step(1.0 / 60.0)
		g._apply()
	var sk := g.skeleton
	var wrist := sk.get_bone_global_pose(sk.find_bone("RightHand")).origin
	var shoulder := sk.get_bone_global_pose(sk.find_bone("RightUpperArm")).origin
	_check(wrist.distance_to(shoulder) > 0.3 and g.hands.shape_name(GesturePose.RIGHT) == "Three", "the character raises its right hand and shows three fingers")
	model.queue_free()


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("  PASS  ", label)
	else:
		failed += 1
		print("  FAIL  ", label)


func _title(value: String) -> void:
	print("\n== ", value)
