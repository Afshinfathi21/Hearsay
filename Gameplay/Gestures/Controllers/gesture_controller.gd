class_name GestureController
extends Node
## Coordinates the gesture layer for ONE character. It owns the target GesturePose (set by local input or by the
## network), smooths it with critically damped springs, and applies it to the skeleton every frame AFTER the locomotion
## animator, so a player can walk and gesture at the same time.
##
## Order each frame:  torso -> shrug -> head -> posture (hips + legs) -> arms (they follow the chest) -> hand shapes.
##
## Usage:  var g := GestureController.new(); add_child(g); g.setup(character_model_root)
##         g.set_target_pose(pose)               # smoothed over time
##         g.apply_pose_immediately(pose)        # no smoothing (tests, snapshots)

signal pose_applied(pose: GesturePose)

## Seconds each group needs to settle on a new target (spring smooth time; smaller = snappier, 0.1 is about a blink).
@export var arm_time := 0.12
## Cross-fade between the animator's arm and the gesture arm. Short on purpose: the gesture starts exactly where the
## animator's hand is, so there is nothing to blend over distance.
@export var arm_blend_time := 0.08
## Fastest the wrist may move (m/s). A real hand peaks around 2 to 4 m/s; without a limit a big move looks like a punch.
@export var arm_max_speed := 3.0
@export var head_time := 0.10
@export var body_time := 0.16
@export var posture_time := 0.24
@export var enabled := true
## Size of the hand shapes relative to the generated hands (1.0 = a real adult hand, about 18 cm).
@export_range(0.5, 3.0) var hand_scale := 1.0:
	set(value):
		hand_scale = value
		if hands != null:
			hands.set_hand_scale(value)

var skeleton: Skeleton3D
var target := GesturePose.new()
var current := GesturePose.new()           # the smoothed pose that is actually applied

var bone_base: BoneBase
var arms: ArmController
var head: HeadController
var body: BodyPoseController
var hands: HandPoseController

var _ready_ok := false
var _arm_weight: Array[float] = [0.0, 0.0]
var _engaged: Array[bool] = [false, false]          # is the gesture currently driving this arm?
var _base_wrist: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _crouch := 0.0
var _kneel := 0.0
# spring velocities
var _arm_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _weight_vel: Array[float] = [0.0, 0.0]
var _roll_vel: Array[float] = [0.0, 0.0]
var _head_vel := Vector3.ZERO
var _torso_vel := Vector3.ZERO
var _shrug_vel := 0.0
var _crouch_vel := 0.0
var _kneel_vel := 0.0


func _init() -> void:
	process_priority = 1000          # run after Player/character_animator.gd (priority 0)


## `model_root` is the node that contains the character's Skeleton3D and Char_Body mesh.
func setup(model_root: Node) -> bool:
	var skeletons := model_root.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		push_warning("GestureController: no Skeleton3D under %s." % model_root.name)
		return false
	skeleton = skeletons[0] as Skeleton3D
	var body_mesh := model_root.find_child("Char_Body", true, false) as MeshInstance3D
	bone_base = BoneBase.new(skeleton)
	arms = ArmController.new(skeleton, bone_base)
	head = HeadController.new(skeleton, bone_base)
	body = BodyPoseController.new(skeleton, bone_base)
	hands = HandPoseController.new(skeleton, body_mesh)
	_ready_ok = arms.valid and head.valid and body.valid
	if not _ready_ok:
		push_warning("GestureController: the skeleton is missing expected bones.")
	hands.set_hand_scale(hand_scale)
	hands.set_hand(GesturePose.LEFT, GesturePose.Hand.RELAXED)
	hands.set_hand(GesturePose.RIGHT, GesturePose.Hand.RELAXED)
	hands.snap()
	return _ready_ok


## Give every bone back to the animator (called automatically when the node leaves the tree).
func release() -> void:
	if bone_base != null:
		bone_base.release_all()


func _exit_tree() -> void:
	release()


func is_ready() -> bool:
	return _ready_ok


## Smoothly move towards this pose.
func set_target_pose(pose: GesturePose) -> void:
	target = pose.copy()
	target.clamp_to_limits()


## Jump to this pose with no smoothing and apply it once.
func apply_pose_immediately(pose: GesturePose) -> void:
	set_target_pose(pose)
	current = target.copy()
	for side in 2:
		_engaged[side] = current.arm_active[side]
		_arm_weight[side] = 1.0 if current.arm_active[side] else 0.0
		_arm_vel[side] = Vector3.ZERO
		_weight_vel[side] = 0.0
		_roll_vel[side] = 0.0
	_head_vel = Vector3.ZERO
	_torso_vel = Vector3.ZERO
	_shrug_vel = 0.0
	_crouch = 1.0 if current.posture == GesturePose.Posture.CROUCH else 0.0
	_kneel = 1.0 if current.posture == GesturePose.Posture.KNEEL else 0.0
	_crouch_vel = 0.0
	_kneel_vel = 0.0
	if _ready_ok:
		for side in 2:
			hands.set_hand(side, int(current.hand[side]))
		hands.snap()
	_apply()


func _process(delta: float) -> void:
	if not enabled or not _ready_ok:
		return
	_step(delta)
	_apply()


## Advance the smoothing by `delta` seconds (called every frame; tests call it directly).
func _step(delta: float) -> void:
	var t := target
	# Look at the arms as the animator left them, so a gesture can start from (and return to) the real hand position.
	bone_base.begin_frame()
	for side in 2:
		_base_wrist[side] = arms.wrist_in_shoulder_frame(side)
	for side in 2:
		var active: bool = t.arm_active[side]
		if active and not _engaged[side]:
			_engaged[side] = true
			current.arm_target[side] = _base_wrist[side]
			_arm_vel[side] = Vector3.ZERO
		if _engaged[side]:
			var goal: Vector3 = t.arm_target[side] if active else _base_wrist[side]
			var r := Spring.damp_vector(current.arm_target[side], goal, _arm_vel[side], arm_time, delta, arm_max_speed)
			current.arm_target[side] = r[0]
			_arm_vel[side] = r[1]
			if not active and (current.arm_target[side] as Vector3).distance_to(goal) < 0.012 and (_arm_vel[side] as Vector3).length() < 0.3:
				_engaged[side] = false          # the hand is back where the animator has it: hand the arm back
		else:
			_arm_vel[side] = Vector3.ZERO
		var w := Spring.damp(_arm_weight[side], 1.0 if _engaged[side] else 0.0, _weight_vel[side], arm_blend_time, delta)
		_arm_weight[side] = w.x
		_weight_vel[side] = w.y
		var roll := Spring.damp(current.hand_roll[side], t.hand_roll[side], _roll_vel[side], arm_time, delta)
		current.hand_roll[side] = roll.x
		_roll_vel[side] = roll.y
		current.arm_active[side] = active
		current.hand[side] = t.hand[side]
	var head_r := Spring.damp_vector(Vector3(current.head_yaw, current.head_pitch, current.head_tilt), Vector3(t.head_yaw, t.head_pitch, t.head_tilt), _head_vel, head_time, delta)
	current.head_yaw = head_r[0].x
	current.head_pitch = head_r[0].y
	current.head_tilt = head_r[0].z
	_head_vel = head_r[1]
	var torso_r := Spring.damp_vector(Vector3(current.torso_lean, current.torso_side, current.torso_twist), Vector3(t.torso_lean, t.torso_side, t.torso_twist), _torso_vel, body_time, delta)
	current.torso_lean = torso_r[0].x
	current.torso_side = torso_r[0].y
	current.torso_twist = torso_r[0].z
	_torso_vel = torso_r[1]
	var shrug_r := Spring.damp(current.shrug, t.shrug, _shrug_vel, body_time, delta)
	current.shrug = shrug_r.x
	_shrug_vel = shrug_r.y
	current.posture = t.posture
	var crouch_r := Spring.damp(_crouch, 1.0 if t.posture == GesturePose.Posture.CROUCH else 0.0, _crouch_vel, posture_time, delta)
	_crouch = crouch_r.x
	_crouch_vel = crouch_r.y
	var kneel_r := Spring.damp(_kneel, 1.0 if t.posture == GesturePose.Posture.KNEEL else 0.0, _kneel_vel, posture_time, delta)
	_kneel = kneel_r.x
	_kneel_vel = kneel_r.y
	for side in 2:
		hands.set_hand(side, int(current.hand[side]))
	hands.step(delta)


func _apply() -> void:
	bone_base.begin_frame()          # undo last frame's changes so nothing accumulates
	var c := current
	body.apply_torso(c.torso_lean, c.torso_side, c.torso_twist)
	body.apply_shrug(c.shrug)
	head.apply(c.head_yaw, c.head_pitch, c.head_tilt)
	body.apply_posture(_crouch, _kneel)
	for side in 2:
		arms.apply(side, c.arm_target[side], _arm_weight[side], c.hand_roll[side])
	pose_applied.emit(c)
