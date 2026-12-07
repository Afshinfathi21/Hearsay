extends SceneTree
## The gesture layer on the REAL Player (with its own animator), while walking, and the sandbox scene.
## Run with: godot --headless --path . --script res://tests/gesture_player_test.gd

var passed := 0
var failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var sandbox := (load("res://Levels/Glass Room/Scenes/gesture_sandbox.tscn") as PackedScene).instantiate()
	root.add_child(sandbox)
	for i in 30:
		await physics_frame
	var player: Node3D = sandbox.player
	var g: GestureController = sandbox.gestures
	_check(player != null and g != null and g.is_ready(), "the sandbox builds the player and the gesture layer")
	_check(sandbox.gesture_input != null, "the sandbox has the input layer")
	var animator: Node = null
	for c in player.get("model").get_parent().find_children("*", "Node", true, false):
		if c.get_script() != null and c.get_script().resource_path.ends_with("character_animator.gd"):
			animator = c
	_check(animator != null and g.process_priority > animator.process_priority, "the gesture layer runs after the character animator (priority %d > %d)" % [g.process_priority, animator.process_priority if animator else -1])

	var skel := g.skeleton
	var chest_basis := func() -> Basis: return skel.get_bone_global_pose(skel.find_bone("UpperChest")).basis.orthonormalized()
	var pose := GestureLibrary.get_pose("hold_up_3")
	pose.arm_active[GesturePose.LEFT] = true
	pose.arm_target[GesturePose.LEFT] = Vector3(0.45, 0.0, 0.05)
	sandbox.gesture_input.pose = pose
	for i in 60:
		await physics_frame

	# walk forward while gesturing, and keep measuring the hand relative to the chest
	Input.action_press("move_up")
	var worst := 0.0
	var leg_motion := 0.0
	var last_leg := skel.get_bone_pose_rotation(skel.find_bone("LeftUpperLeg"))
	for i in 90:
		await physics_frame
		var rel: Vector3 = (chest_basis.call() as Basis).inverse() * (skel.get_bone_global_pose(skel.find_bone("RightHand")).origin - skel.get_bone_global_pose(skel.find_bone("RightUpperArm")).origin)
		var want: Vector3 = pose.arm_target[GesturePose.RIGHT]
		worst = maxf(worst, rel.distance_to(Vector3(-want.x, want.y, want.z)))
		var leg := skel.get_bone_pose_rotation(skel.find_bone("LeftUpperLeg"))
		leg_motion += (leg - last_leg).length()
		last_leg = leg
	Input.action_release("move_up")
	_check(player.velocity.length() > 0.5 or leg_motion > 0.0, "the player is really walking")
	_check(leg_motion > 0.05, "the legs keep their walking animation while the arms gesture (%.2f)" % leg_motion)
	_check(worst < 0.02, "the raised hand stays at its target while walking (worst %.1f mm off)" % (worst * 1000.0))
	_check(g.hands.shape_name(GesturePose.RIGHT) == "Three", "three fingers stay up while walking")

	# stop gesturing: the animator owns the arms again
	sandbox.gesture_input.reset_all()
	for i in 120:
		await physics_frame
	_check(g._arm_weight[0] < 0.01 and g._arm_weight[1] < 0.01, "after releasing the gesture the arms belong to the animator again")

	# crouch while the player stands on the floor
	var floor_y: float = player.global_position.y
	sandbox.gesture_input.toggle_posture(GesturePose.Posture.CROUCH)
	for i in 80:
		await physics_frame
	_check(skel.get_bone_global_pose(skel.find_bone("Hips")).origin.y < 0.7, "the crouch lowers the character's hips")
	_check(absf(player.global_position.y - floor_y) < 0.05, "the player's body does not sink into the floor")
	sandbox.gesture_input.reset_all()
	for i in 120:
		await physics_frame
	_check(skel.get_bone_global_pose(skel.find_bone("Hips")).origin.y > 0.9, "standing up restores the hips")
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("  PASS  ", label)
	else:
		failed += 1
		print("  FAIL  ", label)
