class_name GestureInput
extends Node
## Turns the local player's mouse and keyboard into a GesturePose and hands it to a GestureController.
## Local only: remote players never run this, they receive the packed pose instead.
##
## Controls (first proposal, to be playtested; see Levels/Glass Room/DESIGN.md section 4.5):
##   Hold LEFT / RIGHT mouse   move that hand with the mouse (wheel = reach in / out). Release: the arm stays put.
##   F fist   G open palm   X point   Y thumbs up   B relaxed   1 to 5 = that many fingers   [ ] roll the wrist
##   C crouch   Z kneel   (press again to stand)     Hold Q: bend forward   Hold E: lean to the side   Hold H: shrug
##   Hold Ctrl + mouse: look with the head only (Ctrl + wheel tilts the head)
##   F1 shrug   F2 cross arms   F3 think   F4 hands up   F5 or Backspace: reset all
##   R lowers both arms.  Hand keys act on the hand you used last.

@export var controller: GestureController
@export var enabled := true
## Metres of hand movement per pixel of mouse movement.
@export var mouse_sensitivity := 0.0017
@export var wheel_step := 0.03
@export var lean_forward_degrees := 40.0
@export var lean_side_degrees := 18.0

## The pose being built. The controller smooths it and applies it.
var pose := GesturePose.new()
var active_side := GesturePose.RIGHT

## A comfortable place for a hand that was just raised (in front of the shoulder).
const ARM_START := Vector3(0.12, 0.05, 0.32)

## Handicaps for a round (set through GlassRoomModifier on the performer's machine; nothing here is networked).
## A locked arm hangs down and cannot be raised. In slow motion every movement is rate-limited, and the limited
## pose (`output_pose()`) is what both the controller and the network get.
const SLOW_HAND_SPEED := 0.25      # metres per second
const SLOW_ANGLE_SPEED := 35.0     # degrees per second (head, torso, wrist)
const SLOW_SHRUG_SPEED := 0.6      # full shrug per second

var arm_locked: Array = [false, false]
var slow_motion := false

var _slow := GesturePose.new()
var _holding := -1
var _head_mode := false
var _held: Dictionary = {}     # keycode -> true while held


static func help_text() -> String:
	return "HOLD LEFT / RIGHT MOUSE  move that hand      WHEEL  reach in / out\n" \
		+ "F fist   G open   X point   Y thumbs up   B relaxed   1-5 fingers   [ ] wrist roll\n" \
		+ "C crouch   Z kneel   Q bend forward   E lean   H shrug   CTRL + mouse: head\n" \
		+ "F1 shrug   F2 cross arms   F3 think   F4 hands up   R lower arms   F5 / BACKSPACE reset"


func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseButton:
		if _handle_mouse_button(event as InputEventMouseButton):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _handle_mouse_motion(event as InputEventMouseMotion):
			get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.echo:
			return
		if key.keycode == KEY_CTRL:
			_head_mode = key.pressed
		if key.pressed:
			if _handle_key(key.keycode, key.shift_pressed):
				get_viewport().set_input_as_handled()
		set_key_held(key.keycode, key.pressed)


func _process(delta: float) -> void:
	if not enabled:
		return
	pose.torso_lean = lean_forward_degrees if _held.get(KEY_Q, false) else 0.0
	var side := 0.0
	if _held.get(KEY_E, false):
		side = lean_side_degrees * (-1.0 if _held.get(KEY_SHIFT, false) else 1.0)
	pose.torso_side = side
	pose.shrug = 1.0 if _held.get(KEY_H, false) else pose.shrug if _library_shrug else 0.0
	_enforce_locks()
	if controller != null:
		controller.set_target_pose(_step_output(delta))


var _library_shrug := false


# ------------------------------------------------------------------ actions (also used by tests)

func raise_arm(side: int) -> void:
	if arm_locked[side]:
		return
	if not pose.arm_active[side]:
		pose.arm_active[side] = true
		if (pose.arm_target[side] as Vector3).distance_to(GesturePose.ARM_DOWN) < 0.05:
			pose.arm_target[side] = ARM_START
	active_side = side


func move_hand(side: int, relative: Vector2) -> void:
	if arm_locked[side]:
		return
	raise_arm(side)
	var t: Vector3 = pose.arm_target[side]
	t.x += relative.x * mouse_sensitivity * (1.0 if side == GesturePose.RIGHT else -1.0)   # mouse right = character's right
	t.y += -relative.y * mouse_sensitivity
	pose.arm_target[side] = _limit(t)


func push_hand_depth(side: int, amount: float) -> void:
	if arm_locked[side]:
		return
	raise_arm(side)
	var t: Vector3 = pose.arm_target[side]
	t.z += amount
	pose.arm_target[side] = _limit(t)


func set_hand_preset(preset: int, side := -1) -> void:
	var s := active_side if side < 0 else side
	if arm_locked[s]:
		return
	pose.hand[s] = preset


func roll_wrist(degrees: float, side := -1) -> void:
	var s := active_side if side < 0 else side
	if arm_locked[s]:
		return
	pose.hand_roll[s] = clampf(pose.hand_roll[s] + degrees, -GesturePose.ROLL_MAX, GesturePose.ROLL_MAX)


func look_head(relative: Vector2) -> void:
	pose.head_yaw = clampf(pose.head_yaw - relative.x * 0.18, -GesturePose.HEAD_YAW_MAX, GesturePose.HEAD_YAW_MAX)     # mouse right = look right
	pose.head_pitch = clampf(pose.head_pitch - relative.y * 0.18, -GesturePose.HEAD_PITCH_MAX, GesturePose.HEAD_PITCH_MAX)


func tilt_head(degrees: float) -> void:
	pose.head_tilt = clampf(pose.head_tilt + degrees, -GesturePose.HEAD_TILT_MAX, GesturePose.HEAD_TILT_MAX)


func toggle_posture(posture: int) -> void:
	pose.posture = GesturePose.Posture.STAND if pose.posture == posture else posture


func lower_arms() -> void:
	for side in 2:
		pose.arm_active[side] = false
		pose.arm_target[side] = GesturePose.ARM_DOWN
		pose.hand[side] = GesturePose.Hand.RELAXED
		pose.hand_roll[side] = 0.0


func reset_all() -> void:
	pose = GesturePose.new()
	_library_shrug = false
	_slow = pose.copy()
	_enforce_locks()


func apply_library(pose_name: String) -> void:
	var p := GestureLibrary.get_pose(pose_name)
	if p == null:
		return
	pose = p
	_library_shrug = p.shrug > 0.0
	_enforce_locks()


## Tie (or free) one arm for the round. A tied arm drops at once and nothing can raise it.
func set_arm_locked(side: int, locked: bool) -> void:
	arm_locked[side] = locked
	if locked and active_side == side:
		active_side = 1 - side
	_enforce_locks()


## Slow motion on or off. Starts from the current pose, so nothing jumps.
func set_slow_motion(on: bool) -> void:
	if on and not slow_motion:
		_slow = pose.copy()
	slow_motion = on


## The pose to show and to send: the player's pose, or its rate-limited version in slow motion.
func output_pose() -> GesturePose:
	return _slow if slow_motion else pose


func _enforce_locks() -> void:
	for side in 2:
		if arm_locked[side]:
			pose.arm_active[side] = false
			pose.arm_target[side] = GesturePose.ARM_DOWN
			pose.hand[side] = GesturePose.Hand.RELAXED
			pose.hand_roll[side] = 0.0


func _step_output(delta: float) -> GesturePose:
	if not slow_motion:
		return pose
	var want := pose
	var hand_step := SLOW_HAND_SPEED * delta
	var angle_step := SLOW_ANGLE_SPEED * delta
	for side in 2:
		_slow.arm_active[side] = want.arm_active[side]
		_slow.hand[side] = want.hand[side]
		_slow.arm_target[side] = (_slow.arm_target[side] as Vector3).move_toward(want.arm_target[side] as Vector3, hand_step)
		_slow.hand_roll[side] = move_toward(float(_slow.hand_roll[side]), float(want.hand_roll[side]), angle_step)
	_slow.head_yaw = move_toward(_slow.head_yaw, want.head_yaw, angle_step)
	_slow.head_pitch = move_toward(_slow.head_pitch, want.head_pitch, angle_step)
	_slow.head_tilt = move_toward(_slow.head_tilt, want.head_tilt, angle_step)
	_slow.torso_lean = move_toward(_slow.torso_lean, want.torso_lean, angle_step)
	_slow.torso_side = move_toward(_slow.torso_side, want.torso_side, angle_step)
	_slow.torso_twist = move_toward(_slow.torso_twist, want.torso_twist, angle_step)
	_slow.shrug = move_toward(_slow.shrug, want.shrug, SLOW_SHRUG_SPEED * delta)
	_slow.posture = want.posture
	return _slow


func set_key_held(keycode: int, held: bool) -> void:
	if held:
		_held[keycode] = true
	else:
		_held.erase(keycode)


## Returns true when the key was a gesture key (the event is then consumed).
func _handle_key(keycode: int, _shift: bool) -> bool:
	match keycode:
		KEY_F: set_hand_preset(GesturePose.Hand.FIST)
		KEY_G: set_hand_preset(GesturePose.Hand.OPEN)
		KEY_X: set_hand_preset(GesturePose.Hand.POINT)
		KEY_Y: set_hand_preset(GesturePose.Hand.THUMBS_UP)
		KEY_B: set_hand_preset(GesturePose.Hand.RELAXED)
		KEY_1, KEY_KP_1: set_hand_preset(GesturePose.Hand.ONE)
		KEY_2, KEY_KP_2: set_hand_preset(GesturePose.Hand.TWO)
		KEY_3, KEY_KP_3: set_hand_preset(GesturePose.Hand.THREE)
		KEY_4, KEY_KP_4: set_hand_preset(GesturePose.Hand.FOUR)
		KEY_5, KEY_KP_5: set_hand_preset(GesturePose.Hand.FIVE)
		KEY_BRACKETLEFT: roll_wrist(-20.0)
		KEY_BRACKETRIGHT: roll_wrist(20.0)
		KEY_C: toggle_posture(GesturePose.Posture.CROUCH)
		KEY_Z: toggle_posture(GesturePose.Posture.KNEEL)
		KEY_R: lower_arms()
		KEY_F1: apply_library("shrug")
		KEY_F2: apply_library("cross_arms")
		KEY_F3: apply_library("think")
		KEY_F4: apply_library("hands_up")
		KEY_F5, KEY_BACKSPACE: reset_all()
		_: return false
	return true


func _handle_mouse_button(e: InputEventMouseButton) -> bool:
	match e.button_index:
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			var side := GesturePose.LEFT if e.button_index == MOUSE_BUTTON_LEFT else GesturePose.RIGHT
			if e.pressed:
				_holding = side
				raise_arm(side)
			elif _holding == side:
				_holding = -1
			return true
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			var dir := 1.0 if e.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if _head_mode:
				tilt_head(dir * 3.0)
				return true
			if _holding != -1:
				push_hand_depth(_holding, dir * wheel_step)
				return true
	return false


func _handle_mouse_motion(e: InputEventMouseMotion) -> bool:
	if _holding != -1:
		move_hand(_holding, e.relative)
		return true
	if _head_mode:
		look_head(e.relative)
		return true
	return false


static func _limit(t: Vector3) -> Vector3:
	if t.length() > GesturePose.MAX_REACH:
		t = t.normalized() * GesturePose.MAX_REACH
	return t
