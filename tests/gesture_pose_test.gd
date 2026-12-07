extends SceneTree
## Pose data model, library and the 17-byte network format (pure data, no scene).
## Run with: godot --headless --path . --script res://tests/gesture_pose_test.gd

var passed := 0
var failed := 0


func _init() -> void:
	_test_defaults_and_copy()
	_test_pack_format()
	_test_round_trip()
	_test_invalid_packets()
	_test_limits()
	_test_library()
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _test_defaults_and_copy() -> void:
	_title("defaults and copy")
	var p := GesturePose.new()
	_check(p.is_neutral(), "a new pose is neutral (no gesture active)")
	p.arm_active[GesturePose.RIGHT] = true
	p.arm_target[GesturePose.RIGHT] = Vector3(0.1, 0.2, 0.3)
	p.hand[GesturePose.RIGHT] = GesturePose.Hand.THREE
	var c := p.copy()
	c.arm_target[GesturePose.RIGHT] = Vector3.ZERO
	c.hand[GesturePose.RIGHT] = GesturePose.Hand.FIST
	_check(p.arm_target[GesturePose.RIGHT] == Vector3(0.1, 0.2, 0.3) and p.hand[GesturePose.RIGHT] == GesturePose.Hand.THREE, "a copy does not share data with the original")
	_check(not p.is_neutral(), "an active arm makes the pose non-neutral")


func _test_pack_format() -> void:
	_title("packed format")
	var p := GesturePose.new()
	_check(p.pack().size() == 17, "a pose packs into exactly 17 bytes")
	var b := p.pack()
	_check(b[0] == 0, "flags are empty for a neutral pose")
	p.arm_active = [true, true]
	p.posture = GesturePose.Posture.KNEEL
	b = p.pack()
	_check(b[0] == (1 | 2 | (2 << 2)), "flags hold both arms and the posture")
	p.hand = [GesturePose.Hand.THUMBS_UP, GesturePose.Hand.FOUR]
	b = p.pack()
	_check(b[7] == (9 | (7 << 4)), "both hand presets share one byte")
	_check(float(b.size()) * 15.0 < 300.0, "at 15 packets/s the pose stream is under 300 bytes/s (%d B/s)" % (b.size() * 15))


func _test_round_trip() -> void:
	_title("round trip")
	var p := GesturePose.new()
	p.arm_active = [true, true]
	p.arm_target = [Vector3(0.22, 0.31, -0.18), Vector3(-0.05, 0.40, 0.29)]
	p.hand = [GesturePose.Hand.FIVE, GesturePose.Hand.TWO]
	p.hand_roll = [-87.0, 55.0]
	p.head_yaw = -33.3
	p.head_pitch = 21.7
	p.head_tilt = -12.1
	p.torso_lean = 33.3
	p.torso_side = -11.1
	p.torso_twist = 20.2
	p.shrug = 0.62
	p.posture = GesturePose.Posture.CROUCH
	var q := p.quantized()
	_check(q != null, "a packed pose unpacks")
	if q == null:
		return
	var worst := 0.0
	for side in 2:
		worst = maxf(worst, (p.arm_target[side] as Vector3).distance_to(q.arm_target[side]))
	_check(worst < 0.005, "arm targets survive the network to within 5 mm (worst %.1f mm)" % (worst * 1000.0))
	_check(absf(p.head_yaw - q.head_yaw) < 0.5 and absf(p.head_pitch - q.head_pitch) < 0.5 and absf(p.head_tilt - q.head_tilt) < 0.5, "head angles survive within half a degree")
	_check(absf(p.torso_lean - q.torso_lean) < 0.5 and absf(p.torso_side - q.torso_side) < 0.5 and absf(p.torso_twist - q.torso_twist) < 0.5, "torso angles survive within half a degree")
	_check(absf(p.shrug - q.shrug) < 0.01 and absf(p.hand_roll[0] - q.hand_roll[0]) < 1.0, "shrug and wrist roll survive")
	_check(q.hand == p.hand and q.posture == p.posture and q.arm_active == p.arm_active, "discrete values (hands, posture, active arms) are exact")
	_check(q.quantized().equals(q, 0.0001), "packing twice changes nothing (stable)")


func _test_invalid_packets() -> void:
	_title("invalid packets are rejected")
	var good := GesturePose.new().pack()
	_check(GesturePose.unpack(PackedByteArray()) == null, "an empty packet is rejected")
	var short := good.slice(0, 16)
	_check(GesturePose.unpack(short) == null, "a 16 byte packet is rejected")
	var long := good.duplicate()
	long.append(0)
	_check(GesturePose.unpack(long) == null, "an 18 byte packet is rejected")
	var bad_posture := good.duplicate()
	bad_posture[0] = 3 << 2
	_check(GesturePose.unpack(bad_posture) == null, "an unknown posture is rejected")
	var bad_hand := good.duplicate()
	bad_hand[7] = 12
	_check(GesturePose.unpack(bad_hand) == null, "an unknown hand preset is rejected")
	var reserved := good.duplicate()
	reserved[0] = 0x10
	_check(GesturePose.unpack(reserved) == null, "reserved flag bits must be zero")


func _test_limits() -> void:
	_title("limits")
	var p := GesturePose.new()
	p.arm_target = [Vector3(5, 5, 5), Vector3(-9, 0, 0)]
	p.head_yaw = 500.0
	p.torso_lean = -20.0
	p.shrug = 3.0
	p.hand = [99, -4]
	p.posture = 7
	p.clamp_to_limits()
	_check((p.arm_target[0] as Vector3).length() <= GesturePose.MAX_REACH + 0.0001 and (p.arm_target[1] as Vector3).length() <= GesturePose.MAX_REACH + 0.0001, "arm targets are limited to the arm's reach")
	_check(p.head_yaw == GesturePose.HEAD_YAW_MAX and p.torso_lean == 0.0 and p.shrug == 1.0, "angles and amounts are clamped")
	_check(p.hand == [GesturePose.HAND_COUNT - 1, 0] and p.posture == 2, "invalid hand presets and postures are clamped")
	var packed := p.pack()
	_check(GesturePose.unpack(packed) != null, "even a wild pose packs into a valid packet")


func _test_library() -> void:
	_title("gesture library")
	var names := GestureLibrary.names()
	_check(names.size() >= 15, "the library has %d gestures" % names.size())
	_check(GestureLibrary.get_pose("does_not_exist") == null, "an unknown name returns null")
	var all_ok := true
	var reachable := true
	var roundtrips := true
	for n in names:
		var p := GestureLibrary.get_pose(n)
		if p == null:
			all_ok = false
			continue
		for side in 2:
			if (p.arm_target[side] as Vector3).length() > GesturePose.MAX_REACH:
				reachable = false
		if GesturePose.unpack(p.pack()) == null:
			roundtrips = false
	_check(all_ok, "every listed gesture can be created")
	_check(reachable, "every library target is within the arm's reach")
	_check(roundtrips, "every library gesture packs and unpacks")
	_check(GestureLibrary.get_pose("neutral").is_neutral(), "'neutral' is neutral")
	var combo := GestureLibrary.get_pose("hold_up_3")
	combo.arm_active[GesturePose.LEFT] = true
	combo.arm_target[GesturePose.LEFT] = Vector3(0.4, 0.0, 0.0)
	combo.head_yaw = 30.0
	_check(combo.hand[GesturePose.RIGHT] == GesturePose.Hand.THREE and combo.arm_active[0] and combo.arm_active[1] and combo.head_yaw == 30.0, "gestures combine: three fingers + left arm out + head turned = one pose, no new animation")
	for n in 5:
		var q := GestureLibrary.get_pose("hold_up_%d" % (n + 1))
		_check(q.hand[GesturePose.RIGHT] == [GesturePose.Hand.ONE, GesturePose.Hand.TWO, GesturePose.Hand.THREE, GesturePose.Hand.FOUR, GesturePose.Hand.FIVE][n], "hold_up_%d shows %d finger(s)" % [n + 1, n + 1])


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("  PASS  ", label)
	else:
		failed += 1
		print("  FAIL  ", label)


func _title(value: String) -> void:
	print("\n== ", value)
