class_name GesturePose
extends RefCounted
## The complete body-language state of one character: a small set of parameters, NOT an animation.
## Any combination of values is valid (right arm raised + three fingers + left arm pointing + head turned...).
## The same GesturePose drives the controllers on every machine, and packs into 17 bytes for the network.
##
## Conventions (character looks along +Z, its LEFT side is +X, as in character_base.glb):
##   arm_target  point the WRIST should reach, in metres, in the SHOULDER frame of that arm:
##               x = outward (away from the body), y = up, z = forward. Limited to MAX_REACH from the shoulder.
##   head_yaw    + = look to the character's left          head_pitch  + = look up
##   head_tilt   + = tilt the head to the character's left
##   torso_lean  + = bend forward                           torso_side  + = lean to the character's left
##   torso_twist + = turn the upper body to the left
##   hand_roll   + = turn the thumb upwards (supination for a thumbs-up)

enum Posture { STAND, CROUCH, KNEEL }
## ONE shows the same shape as POINT (kept as its own value so "one finger" and "pointing" can be told apart).
enum Hand { RELAXED, OPEN, FIST, POINT, ONE, TWO, THREE, FOUR, FIVE, THUMBS_UP }

const LEFT := 0
const RIGHT := 1

const MAX_REACH := 0.52
const AXIS_RANGE := 0.55
const HEAD_YAW_MAX := 80.0
const HEAD_PITCH_MAX := 50.0
const HEAD_TILT_MAX := 35.0
const LEAN_MAX := 70.0
const SIDE_MAX := 25.0
const TWIST_MAX := 45.0
const ROLL_MAX := 180.0
const PACKED_SIZE := 17
const HAND_COUNT := 10

## Arm hanging relaxed at the side.
const ARM_DOWN := Vector3(0.03, -0.50, 0.02)

var arm_active: Array = [false, false]
var arm_target: Array = [ARM_DOWN, ARM_DOWN]
var hand: Array = [Hand.RELAXED, Hand.RELAXED]
var hand_roll: Array = [0.0, 0.0]
var head_yaw := 0.0
var head_pitch := 0.0
var head_tilt := 0.0
var torso_lean := 0.0
var torso_side := 0.0
var torso_twist := 0.0
var shrug := 0.0
var posture: int = Posture.STAND


func copy() -> GesturePose:
	var p := GesturePose.new()
	p.arm_active = arm_active.duplicate()
	p.arm_target = arm_target.duplicate()
	p.hand = hand.duplicate()
	p.hand_roll = hand_roll.duplicate()
	p.head_yaw = head_yaw
	p.head_pitch = head_pitch
	p.head_tilt = head_tilt
	p.torso_lean = torso_lean
	p.torso_side = torso_side
	p.torso_twist = torso_twist
	p.shrug = shrug
	p.posture = posture
	return p


## Bring every value inside its legal range (what the network format and the controllers expect).
func clamp_to_limits() -> void:
	for side in 2:
		var t: Vector3 = arm_target[side]
		if t.length() > MAX_REACH:
			t = t.normalized() * MAX_REACH
		arm_target[side] = Vector3(clampf(t.x, -AXIS_RANGE, AXIS_RANGE), clampf(t.y, -AXIS_RANGE, AXIS_RANGE), clampf(t.z, -AXIS_RANGE, AXIS_RANGE))
		hand[side] = clampi(int(hand[side]), 0, HAND_COUNT - 1)
		hand_roll[side] = clampf(float(hand_roll[side]), -ROLL_MAX, ROLL_MAX)
	head_yaw = clampf(head_yaw, -HEAD_YAW_MAX, HEAD_YAW_MAX)
	head_pitch = clampf(head_pitch, -HEAD_PITCH_MAX, HEAD_PITCH_MAX)
	head_tilt = clampf(head_tilt, -HEAD_TILT_MAX, HEAD_TILT_MAX)
	torso_lean = clampf(torso_lean, 0.0, LEAN_MAX)
	torso_side = clampf(torso_side, -SIDE_MAX, SIDE_MAX)
	torso_twist = clampf(torso_twist, -TWIST_MAX, TWIST_MAX)
	shrug = clampf(shrug, 0.0, 1.0)
	posture = clampi(posture, 0, 2)


# ------------------------------------------------------------------ network format (17 bytes)
##  0      flags: bit0 left arm active, bit1 right arm active, bits 2-3 posture
##  1..3   left wrist target   4..6  right wrist target   (8 bit per axis, about 4 mm steps)
##  7      hand presets: low nibble left, high nibble right
##  8, 9   hand roll left / right
##  10..12 head yaw, pitch, tilt          13..15 torso lean, side, twist          16 shrug

func pack() -> PackedByteArray:
	var p := copy()
	p.clamp_to_limits()
	var b := PackedByteArray()
	b.resize(PACKED_SIZE)
	b[0] = (1 if p.arm_active[0] else 0) | ((1 if p.arm_active[1] else 0) << 1) | (p.posture << 2)
	for side in 2:
		var t: Vector3 = p.arm_target[side]
		b[1 + side * 3] = _q(t.x, -AXIS_RANGE, AXIS_RANGE)
		b[2 + side * 3] = _q(t.y, -AXIS_RANGE, AXIS_RANGE)
		b[3 + side * 3] = _q(t.z, -AXIS_RANGE, AXIS_RANGE)
	b[7] = (int(p.hand[0]) & 0xF) | ((int(p.hand[1]) & 0xF) << 4)
	b[8] = _q(p.hand_roll[0], -ROLL_MAX, ROLL_MAX)
	b[9] = _q(p.hand_roll[1], -ROLL_MAX, ROLL_MAX)
	b[10] = _q(p.head_yaw, -HEAD_YAW_MAX, HEAD_YAW_MAX)
	b[11] = _q(p.head_pitch, -HEAD_PITCH_MAX, HEAD_PITCH_MAX)
	b[12] = _q(p.head_tilt, -HEAD_TILT_MAX, HEAD_TILT_MAX)
	b[13] = _q(p.torso_lean, 0.0, LEAN_MAX)
	b[14] = _q(p.torso_side, -SIDE_MAX, SIDE_MAX)
	b[15] = _q(p.torso_twist, -TWIST_MAX, TWIST_MAX)
	b[16] = _q(p.shrug, 0.0, 1.0)
	return b


## Returns null for anything that is not a valid packet (wrong size, unknown hand or posture value).
static func unpack(b: PackedByteArray) -> GesturePose:
	if b.size() != PACKED_SIZE:
		return null
	var p := GesturePose.new()
	var posture_bits := (int(b[0]) >> 2) & 0x3
	var left_hand := int(b[7]) & 0xF
	var right_hand := (int(b[7]) >> 4) & 0xF
	if posture_bits > 2 or left_hand >= HAND_COUNT or right_hand >= HAND_COUNT or (int(b[0]) >> 4) != 0:
		return null
	p.arm_active = [(int(b[0]) & 1) != 0, (int(b[0]) & 2) != 0]
	p.posture = posture_bits
	for side in 2:
		p.arm_target[side] = Vector3(
			_dq(b[1 + side * 3], -AXIS_RANGE, AXIS_RANGE),
			_dq(b[2 + side * 3], -AXIS_RANGE, AXIS_RANGE),
			_dq(b[3 + side * 3], -AXIS_RANGE, AXIS_RANGE))
	p.hand = [left_hand, right_hand]
	p.hand_roll = [_dq(b[8], -ROLL_MAX, ROLL_MAX), _dq(b[9], -ROLL_MAX, ROLL_MAX)]
	p.head_yaw = _dq(b[10], -HEAD_YAW_MAX, HEAD_YAW_MAX)
	p.head_pitch = _dq(b[11], -HEAD_PITCH_MAX, HEAD_PITCH_MAX)
	p.head_tilt = _dq(b[12], -HEAD_TILT_MAX, HEAD_TILT_MAX)
	p.torso_lean = _dq(b[13], 0.0, LEAN_MAX)
	p.torso_side = _dq(b[14], -SIDE_MAX, SIDE_MAX)
	p.torso_twist = _dq(b[15], -TWIST_MAX, TWIST_MAX)
	p.shrug = _dq(b[16], 0.0, 1.0)
	return p


## The pose after a trip through the network format: exactly what remote players will see.
func quantized() -> GesturePose:
	return GesturePose.unpack(pack())


## True when no gesture is active (the character is moving only with its normal animation).
func is_neutral() -> bool:
	return not arm_active[0] and not arm_active[1] and posture == Posture.STAND \
		and is_zero_approx(head_yaw) and is_zero_approx(head_pitch) and is_zero_approx(head_tilt) \
		and is_zero_approx(torso_lean) and is_zero_approx(torso_side) and is_zero_approx(torso_twist) \
		and is_zero_approx(shrug)


func equals(other: GesturePose, tolerance := 0.0001) -> bool:
	if other == null:
		return false
	for side in 2:
		if arm_active[side] != other.arm_active[side] or hand[side] != other.hand[side]:
			return false
		if not (arm_target[side] as Vector3).is_equal_approx(other.arm_target[side]) and (arm_target[side] as Vector3).distance_to(other.arm_target[side]) > tolerance:
			return false
		if absf(float(hand_roll[side]) - float(other.hand_roll[side])) > tolerance:
			return false
	return posture == other.posture \
		and absf(head_yaw - other.head_yaw) <= tolerance and absf(head_pitch - other.head_pitch) <= tolerance \
		and absf(head_tilt - other.head_tilt) <= tolerance and absf(torso_lean - other.torso_lean) <= tolerance \
		and absf(torso_side - other.torso_side) <= tolerance and absf(torso_twist - other.torso_twist) <= tolerance \
		and absf(shrug - other.shrug) <= tolerance


static func _q(value: float, lo: float, hi: float) -> int:
	return clampi(int(round((clampf(value, lo, hi) - lo) / (hi - lo) * 255.0)), 0, 255)


static func _dq(byte: int, lo: float, hi: float) -> float:
	return lo + float(byte) / 255.0 * (hi - lo)
