extends SceneTree
## Hand shapes: finger counts, smooth morphing, the original mitten hands are hidden, mirrored right hand, attachment to the wrist.
## Run with: godot --headless --path . --script res://tests/gesture_hands_test.gd

const CHARACTER := "res://assets/common/characters/character_base.glb"
var passed := 0
var failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var model := (load(CHARACTER) as PackedScene).instantiate() as Node3D
	root.add_child(model)
	var original_body := model.find_child("Char_Body", true, false) as MeshInstance3D
	var original_vertex_sum := _sum(original_body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])
	var g := GestureController.new()
	model.add_child(g)
	_check(g.setup(model), "the controller starts on the real character")
	var h := g.hands
	var data := h.data
	await process_frame
	await process_frame
	_check(h.valid and data.valid, "the hand shape data loads (%d shapes, %d vertices each)" % [data.shapes.size(), data.vertex_count])
	_check(data.shapes == ["Relaxed", "Open", "Fist", "Point", "Two", "Three", "Four", "Five", "ThumbsUp"], "the nine shapes are all there")

	# --- original hands hidden ---
	_title("the baked-in hands are hidden")
	_check(h.hidden_vertex_count() >= 500, "about 512 hand vertices were moved to the wrists (%d)" % h.hidden_vertex_count())
	var body := model.find_child("Char_Body", true, false) as MeshInstance3D
	var arr := body.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	var skel := g.skeleton
	var spread := 0.0
	var counted := 0
	for side in ["Left", "Right"]:
		var bone := skel.find_bone(side + "Hand")
		var wrist := skel.get_bone_global_rest(bone).origin
		for i in verts.size():
			var w := 0.0
			for k in per:
				if bones[i * per + k] == bone:
					w += weights[i * per + k]
			if w > 0.5:
				spread = maxf(spread, verts[i].distance_to(wrist))
				counted += 1
	_check(counted >= 500 and spread < 0.0005, "every hand vertex now sits on its wrist (%d vertices, max distance %.4f m)" % [counted, spread])
	_check(_sum(verts) != original_vertex_sum, "the mesh was really replaced")
	_check(body.mesh.surface_get_material(0) != null, "the skin material is kept")
	var head_kept := false
	for v in verts:
		if v.y > 1.55:
			head_kept = true
			break
	_check(head_kept, "the head and neck are untouched")
	var imported := (load(CHARACTER) as PackedScene).instantiate()
	var untouched := imported.find_child("Char_Body", true, false) as MeshInstance3D
	_check(absf(_sum(untouched.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]) - original_vertex_sum) < 0.001, "the shared character file itself is unchanged")
	imported.free()

	# --- shapes ---
	_title("shapes")
	var expected := {
		GesturePose.Hand.RELAXED: "Relaxed", GesturePose.Hand.OPEN: "Open", GesturePose.Hand.FIST: "Fist", GesturePose.Hand.POINT: "Point",
		GesturePose.Hand.ONE: "Point", GesturePose.Hand.TWO: "Two", GesturePose.Hand.THREE: "Three", GesturePose.Hand.FOUR: "Four",
		GesturePose.Hand.FIVE: "Five", GesturePose.Hand.THUMBS_UP: "ThumbsUp",
	}
	var every_preset_ok := true
	for preset in expected:
		for side in 2:
			h.set_hand(side, preset)
			h.snap()
			var name: String = expected[preset]
			if h.shape_name(side) != name or absf(h.shape_weight(side, name) - 1.0) > 0.001 or not h.is_settled(side):
				every_preset_ok = false
	_check(every_preset_ok, "all 10 presets show exactly their shape (weight 1) on each hand")
	h.set_hand(GesturePose.RIGHT, GesturePose.Hand.THREE)
	h.set_hand(GesturePose.LEFT, GesturePose.Hand.FIST)
	h.snap()
	_check(h.shape_name(GesturePose.RIGHT) == "Three" and h.shape_name(GesturePose.LEFT) == "Fist", "the two hands are independent")

	var signatures := {}
	for i in data.shapes.size():
		var v := data.shape_vertices(i)
		var s := 0.0
		for p in v:
			s += p.x * 1.0 + p.y * 1.7 + p.z * 2.3
		signatures[snappedf(s, 0.0001)] = true
	_check(signatures.size() == 9, "the 9 shapes are all geometrically different")

	var size_ok := true
	var heights := {}
	for i in data.shapes.size():
		var top := 0.0
		for p in data.shape_vertices(i):
			top = maxf(top, p.y)
		heights[data.shapes[i]] = top
		if top < 0.11 or top > 0.23:
			size_ok = false
	_check(size_ok, "every hand is a believable size, wrist to longest fingertip 11 to 23 cm")
	_check(heights["Open"] > heights["Fist"] + 0.05, "an open hand is clearly longer than a fist (%.0f vs %.0f cm)" % [heights["Open"] * 100.0, heights["Fist"] * 100.0])
	_check(heights["Five"] > 0.18 and heights["Five"] < 0.23, "a hand is about 19 to 21 cm, a real adult hand (%.0f cm)" % (heights["Five"] * 100.0))

	# --- mirrored right hand ---
	_title("right hand")
	for name in ["Open", "ThumbsUp", "Five", "Two"]:
		var idx := data.shapes.find(name)
		var l := data.shape_vertices(idx, GesturePose.LEFT)
		var r := data.shape_vertices(idx, GesturePose.RIGHT)
		var worst := 0.0
		for k in l.size():
			worst = maxf(worst, absf(l[k].x + r[k].x) + absf(l[k].y - r[k].y) + absf(l[k].z - r[k].z))
		_check(worst < 0.00001, "shape %s: the right hand is the exact mirror of the left" % name)
	var open_left := data.shape_vertices(data.shapes.find("Five"), GesturePose.LEFT)
	var max_x := -1.0
	for p in open_left:
		max_x = maxf(max_x, p.x)
	_check(max_x > 0.09, "the left thumb points to +X, like the character's own hand (%.0f cm out)" % (max_x * 100.0))

	# --- smooth morph ---
	_title("shapes morph smoothly")
	h.set_hand(GesturePose.RIGHT, GesturePose.Hand.FIST)
	h.snap()
	h.set_hand(GesturePose.RIGHT, GesturePose.Hand.FIVE)
	var prev_fist := 1.0
	var prev_five := 0.0
	var worst_jump := 0.0
	var worst_sum := 0.0
	var monotonic := true
	var steps_to_settle := -1
	for i in 120:
		h.step(1.0 / 60.0)
		var f := h.shape_weight(GesturePose.RIGHT, "Fist")
		var fv := h.shape_weight(GesturePose.RIGHT, "Five")
		worst_jump = maxf(worst_jump, maxf(absf(f - prev_fist), absf(fv - prev_five)))
		worst_sum = maxf(worst_sum, absf(f + fv + h.shape_weight(GesturePose.RIGHT, "Relaxed") + _others(h, GesturePose.RIGHT) - 1.0))
		if f > prev_fist + 0.0001 or fv < prev_five - 0.0001:
			monotonic = false
		if steps_to_settle < 0 and h.is_settled(GesturePose.RIGHT):
			steps_to_settle = i
		prev_fist = f
		prev_five = fv
	_check(worst_jump < 0.16, "no single frame changes a shape by more than 16 percent, so nothing pops (worst %.1f percent)" % (worst_jump * 100.0))
	_check(monotonic, "the fist fades out and the five fades in, never going back and forth")
	_check(steps_to_settle > 5 and steps_to_settle < 60, "the change takes a few frames, not zero and not forever (%d frames, %.0f ms)" % [steps_to_settle, steps_to_settle * 1000.0 / 60.0])
	_check(worst_sum < 0.001, "the shapes always add up to one whole hand")

	# --- scale ---
	_title("scale")
	_check(absf(h.hand_scale() - 1.0) < 0.001, "hands are drawn at their natural size by default")
	g.hand_scale = 1.4
	_check(is_equal_approx(h.hand_mesh(GesturePose.LEFT).scale.x, 1.4) and is_equal_approx(h.hand_mesh(GesturePose.RIGHT).scale.x, 1.4), "the scale applies to both hands")
	g.hand_scale = 9.0
	_check(h.hand_scale() <= 3.0, "an absurd scale is limited")
	g.hand_scale = 1.0

	# --- attachment ---
	_title("attachment to the wrist")
	g.apply_pose_immediately(GestureLibrary.get_pose("hold_up_5"))
	for i in 3:
		await process_frame
	var attach := skel.get_node("RightHandPoses") as BoneAttachment3D
	var hand_origin := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("RightHand")).origin
	_check(attach.global_position.distance_to(hand_origin) < 0.005, "the hand shapes follow the wrist (%.1f mm)" % (attach.global_position.distance_to(hand_origin) * 1000.0))
	var tip := h.finger_tip(GesturePose.RIGHT)
	_check(tip.distance_to(hand_origin) > 0.17 and tip.distance_to(hand_origin) < 0.23, "the fingertips are about 20 cm from the wrist (%.0f cm)" % (tip.distance_to(hand_origin) * 100.0))
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _others(h: HandPoseController, side: int) -> float:
	var s := 0.0
	for name in ["Open", "Point", "Two", "Three", "Four", "ThumbsUp"]:
		s += h.shape_weight(side, name)
	return s


func _sum(v: PackedVector3Array) -> float:
	var s := 0.0
	for p in v:
		s += p.x * 1.0 + p.y * 1.7 + p.z * 2.3
	return s


func _check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("  PASS  ", label)
	else:
		failed += 1
		print("  FAIL  ", label)


func _title(value: String) -> void:
	print("\n== ", value)
