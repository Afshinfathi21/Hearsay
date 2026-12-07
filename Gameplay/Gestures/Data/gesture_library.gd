class_name GestureLibrary
extends RefCounted
## Named, reusable poses (quick-slots, tests, tutorials). Each one is only a GesturePose: it can be changed afterwards
## and combined with other parameters; it is not a clip. Targets are in the arm's shoulder frame (see GesturePose).
## The wrist turns by itself (palm down for a level arm, forward for a raised forearm), so `roll` is only an EXTRA turn:
## 0 for the natural hand, about 85 for a thumbs-up, 150 for palms up.

const NAMES: Array[String] = [
	"neutral", "shrug", "cross_arms", "think", "hands_up", "point_forward", "thumbs_up", "wave",
	"hold_up_1", "hold_up_2", "hold_up_3", "hold_up_4", "hold_up_5", "crouch", "kneel", "bow", "arms_out",
]


static func names() -> Array[String]:
	return NAMES.duplicate()


## A fresh copy of the named gesture, or null if the name is unknown.
static func get_pose(pose_name: String) -> GesturePose:
	var p := GesturePose.new()
	match pose_name:
		"neutral":
			pass
		"shrug":
			p.shrug = 1.0
			_arms(p, Vector3(0.20, -0.30, 0.24), GesturePose.Hand.OPEN, 150.0)      # palms up
			p.head_tilt = 12.0
		"cross_arms":
			_arms(p, Vector3(-0.30, -0.26, 0.18), GesturePose.Hand.RELAXED, 0.0)
		"think":
			p.arm_active[GesturePose.RIGHT] = true
			p.arm_target[GesturePose.RIGHT] = Vector3(-0.03, 0.09, 0.15)      # fingertips at the chin (measured: within 4 cm)
			p.hand[GesturePose.RIGHT] = GesturePose.Hand.RELAXED
			p.hand_roll[GesturePose.RIGHT] = 20.0
			p.head_tilt = 10.0
			p.head_pitch = -6.0
		"hands_up":
			_arms(p, Vector3(0.10, 0.48, 0.06), GesturePose.Hand.OPEN, 0.0)
		"point_forward":
			p.arm_active[GesturePose.RIGHT] = true
			p.arm_target[GesturePose.RIGHT] = Vector3(0.05, 0.0, 0.50)
			p.hand[GesturePose.RIGHT] = GesturePose.Hand.POINT
		"thumbs_up":
			p.arm_active[GesturePose.RIGHT] = true
			p.arm_target[GesturePose.RIGHT] = Vector3(0.06, 0.04, 0.46)
			p.hand[GesturePose.RIGHT] = GesturePose.Hand.THUMBS_UP
			p.hand_roll[GesturePose.RIGHT] = 85.0
		"wave":
			p.arm_active[GesturePose.RIGHT] = true
			p.arm_target[GesturePose.RIGHT] = Vector3(0.22, 0.42, 0.12)
			p.hand[GesturePose.RIGHT] = GesturePose.Hand.FIVE
		"hold_up_1", "hold_up_2", "hold_up_3", "hold_up_4", "hold_up_5":
			var n := int(pose_name.substr(8))
			p.arm_active[GesturePose.RIGHT] = true
			p.arm_target[GesturePose.RIGHT] = Vector3(0.10, 0.32, 0.30)
			p.hand[GesturePose.RIGHT] = [GesturePose.Hand.ONE, GesturePose.Hand.TWO, GesturePose.Hand.THREE, GesturePose.Hand.FOUR, GesturePose.Hand.FIVE][n - 1]
		"crouch":
			p.posture = GesturePose.Posture.CROUCH
		"kneel":
			p.posture = GesturePose.Posture.KNEEL
		"bow":
			p.torso_lean = 45.0
			p.head_pitch = -15.0
		"arms_out":
			_arms(p, Vector3(0.50, 0.0, 0.0), GesturePose.Hand.OPEN, 0.0)
		_:
			return null
	return p


static func _arms(p: GesturePose, target: Vector3, hand_preset: int, roll: float) -> void:
	for side in 2:
		p.arm_active[side] = true
		p.arm_target[side] = target
		p.hand[side] = hand_preset
		p.hand_roll[side] = roll
