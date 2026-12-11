extends SceneTree
## Round modifiers (DESIGN.md section 11): the roll, the performer-side handicaps (tied arm, slow motion, staying on the
## spot) and their place in the match: public, independent of the secret, no effect on scoring.
## Run with: godot --headless --path . --script res://tests/glass_room_modifier_test.gd

const S := GlassRoomMatch.State
const M := preload("res://Levels/Glass Room/Scripts/glass_room_modifier.gd")

var passed := 0
var failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_roll()
	_test_clamp()
	_test_tied_arm()
	_test_slow_motion()
	_test_in_match()
	print("\nglass_room_modifier_test: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _test_roll() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var none := 0
	var counts := {}
	for i in 4000:
		var id := M.roll(rng, 0.3)
		if id == M.NONE:
			none += 1
		else:
			counts[id] = int(counts.get(id, 0)) + 1
	_check(none > 2600 and none < 2900, "chance 0.3: about 70%% of 4000 rounds have no modifier (%d)" % none)
	_check(counts.size() == 4 and counts.values().all(func(c): return c > 200), "all four modifiers come up %s" % [counts])
	_check(M.ALL.all(func(id): return M.is_valid(id) and M.label(id) != "" and M.description(id) != ""), "every modifier has a label and a description")
	_check(M.is_valid(M.NONE) and not M.is_valid("bogus"), "ids are validated")

	rng.seed = 9
	_check(range(500).all(func(i): return M.roll(rng, 0.0) == M.NONE), "chance 0 never rolls a modifier")
	_check(range(500).all(func(i): return M.roll(rng, 1.0) != M.NONE), "chance 1 always rolls one")
	var only: Array[String] = [M.SLOW_MOTION]
	_check(range(100).all(func(i): return M.roll(rng, 1.0, only) == M.SLOW_MOTION), "the allowed list is respected")
	var nothing_allowed: Array[String] = ["bogus"]
	_check(M.roll(rng, 1.0, nothing_allowed) == M.NONE, "an allowed list with no valid id rolls nothing")

	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 77
	b.seed = 77
	var same := true
	for i in 50:
		same = same and M.roll(a, 0.5) == M.roll(b, 0.5)
	_check(same, "same seed, same rolls")
	a.seed = 3
	b.seed = 3
	for i in 20:
		M.roll(a, 0.0)
		M.roll(b, 1.0)
	_check(a.randi() == b.randi(), "a roll always uses the same number of random numbers, whatever the chance")


func _test_clamp() -> void:
	var anchor := Vector3(1, 0, 2)
	_check(M.clamp_position(M.LIMITED_MOVEMENT, anchor, Vector3(1.3, 0.9, 2.0)).is_equal_approx(Vector3(1.3, 0.9, 2.0)), "inside the circle nothing changes")
	var out := M.clamp_position(M.LIMITED_MOVEMENT, anchor, Vector3(3.0, 0.9, 2.0))
	_check(out.is_equal_approx(Vector3(1.0 + M.MOVEMENT_RADIUS, 0.9, 2.0)), "outside: pulled back to the circle's edge, height kept %s" % out)
	var diag := M.clamp_position(M.LIMITED_MOVEMENT, anchor, Vector3(4.0, 0.0, 6.0))
	_check(absf(Vector2(diag.x - anchor.x, diag.z - anchor.z).length() - M.MOVEMENT_RADIUS) < 0.001, "any direction ends on the circle")
	_check(M.clamp_position(M.SLOW_MOTION, anchor, Vector3(9, 0, 9)) == Vector3(9, 0, 9), "other modifiers do not restrict walking")


func _test_tied_arm() -> void:
	var input := GestureInput.new()
	M.apply(input, M.ONE_HANDED_LEFT)
	input.raise_arm(GesturePose.LEFT)
	_check(not input.pose.arm_active[GesturePose.LEFT], "a tied arm cannot be raised")
	input.move_hand(GesturePose.LEFT, Vector2(80, -80))
	input.push_hand_depth(GesturePose.LEFT, 0.2)
	_check((input.pose.arm_target[GesturePose.LEFT] as Vector3).is_equal_approx(GesturePose.ARM_DOWN) and not input.pose.arm_active[GesturePose.LEFT], "moving the tied hand does nothing")
	input.set_hand_preset(GesturePose.Hand.FIST, GesturePose.LEFT)
	input.roll_wrist(40.0, GesturePose.LEFT)
	_check(input.pose.hand[GesturePose.LEFT] == GesturePose.Hand.RELAXED and is_zero_approx(input.pose.hand_roll[GesturePose.LEFT]), "the tied hand cannot change shape or roll")
	input.apply_library("hands_up")
	_check(not input.pose.arm_active[GesturePose.LEFT] and input.pose.arm_active[GesturePose.RIGHT], "a library pose cannot raise the tied arm, the free arm still goes up")
	input.move_hand(GesturePose.RIGHT, Vector2(10, 0))
	_check(input.pose.arm_active[GesturePose.RIGHT], "the other arm works normally")
	_check(input.output_pose().pack().size() == GesturePose.PACKED_SIZE and not input.output_pose().arm_active[GesturePose.LEFT], "what is sent shows the tied arm down")
	M.apply(input, M.NONE)
	input.raise_arm(GesturePose.LEFT)
	_check(input.pose.arm_active[GesturePose.LEFT], "lifting the modifier frees the arm")
	var r := GestureInput.new()
	M.apply(r, M.ONE_HANDED_RIGHT)
	r.set_hand_preset(GesturePose.Hand.POINT, GesturePose.RIGHT)
	r.raise_arm(GesturePose.RIGHT)
	_check(not r.pose.arm_active[GesturePose.RIGHT] and r.active_side == GesturePose.LEFT, "right arm tied: the left becomes the active hand")
	input.free()
	r.free()


func _test_slow_motion() -> void:
	var input := GestureInput.new()
	input.raise_arm(GesturePose.RIGHT)
	input.pose.arm_target[GesturePose.RIGHT] = Vector3(0.2, 0.2, 0.3)
	_check(input.call("_step_output", 1.0 / 60.0) == input.pose, "normally the player's own pose is used as it is")
	M.apply(input, M.SLOW_MOTION)
	input.pose.arm_target[GesturePose.RIGHT] = Vector3(-0.2, -0.1, 0.1)
	input.pose.head_yaw = 60.0
	input.pose.torso_lean = 40.0
	input.pose.hand[GesturePose.RIGHT] = GesturePose.Hand.FIST
	var prev: Vector3 = input.output_pose().arm_target[GesturePose.RIGHT]
	var start := prev
	var biggest := 0.0
	for i in 60:
		var out: GesturePose = input.call("_step_output", 1.0 / 60.0)
		var now: Vector3 = out.arm_target[GesturePose.RIGHT]
		biggest = maxf(biggest, now.distance_to(prev))
		prev = now
	var travelled := prev.distance_to(start)
	_check(biggest <= GestureInput.SLOW_HAND_SPEED / 60.0 + 0.0001, "slow motion: the hand never moves more than %.1f mm per frame (%.2f)" % [GestureInput.SLOW_HAND_SPEED / 60.0 * 1000.0, biggest * 1000.0])
	_check(absf(travelled - GestureInput.SLOW_HAND_SPEED) < 0.005, "one second of slow motion moves the hand %.2f m (%.3f)" % [GestureInput.SLOW_HAND_SPEED, travelled])
	var o := input.output_pose()
	_check(absf(o.head_yaw - GestureInput.SLOW_ANGLE_SPEED) < 0.5 and absf(o.torso_lean - GestureInput.SLOW_ANGLE_SPEED) < 0.5, "head and body turn slowly too (%.1f / %.1f degrees after 1 s)" % [o.head_yaw, o.torso_lean])
	_check(o.hand[GesturePose.RIGHT] == GesturePose.Hand.FIST, "a hand shape is not slowed down")
	_check(input.pose.head_yaw == 60.0 and input.pose.arm_target[GesturePose.RIGHT] == Vector3(-0.2, -0.1, 0.1), "the player's own wish is kept; only the output is limited")
	for i in 200:
		input.call("_step_output", 1.0 / 60.0)
	_check((input.output_pose().arm_target[GesturePose.RIGHT] as Vector3).is_equal_approx(Vector3(-0.2, -0.1, 0.1)) and is_equal_approx(input.output_pose().head_yaw, 60.0), "given time, the limited pose arrives")
	_check(input.output_pose().pack().size() == GesturePose.PACKED_SIZE and GesturePose.unpack(input.output_pose().pack()) != null, "the slowed pose still packs for the network")
	M.apply(input, M.NONE)
	_check(input.output_pose() == input.pose and not input.slow_motion, "lifting slow motion gives the real pose back")
	input.free()


func _cfg(chance: float) -> GlassRoomConfig:
	var c := (load("res://Levels/Glass Room/Data/glass_room_config.tres") as GlassRoomConfig).duplicate() as GlassRoomConfig
	c.modifier_chance = chance
	return c


func _play(chance: float, seed_value: int, allowed: Array[String] = []) -> Dictionary:
	var cfg := _cfg(chance)
	cfg.modifiers = allowed
	var m := GlassRoomMatch.new(cfg, GlassSecretLibrary.load_default(), [1, 2, 3, 4], seed_value)
	var info := {"states": [], "secrets": [], "match": m}
	m.message.connect(func(t, k, d):
		if k == "round_state":
			info.states.append([d.round, d.state, d.modifier])
		elif k == "secret_assigned":
			info.secrets.append(d.secret))
	for p in [1, 2, 3, 4]:
		m.set_ready(p)
	var bots := [GlassRoomBot.new(1, 0.4, seed_value), GlassRoomBot.new(2, 0.4, seed_value), GlassRoomBot.new(3, 0.4, seed_value), GlassRoomBot.new(4, 0.4, seed_value)]
	var t := 0.0
	while m.state != S.MATCH_SUMMARY and t < 3000.0:
		for b in bots:
			b.update(m)
		m.advance(0.1)
		t += 0.1
	return info


func _test_in_match() -> void:
	var all := _play(1.0, 11)
	var constant_in_round := true
	var per_round := {}
	for e in all.states:
		if e[1] >= S.ROUND_SETUP and e[1] <= S.TRANSIT_BACK:
			if per_round.has(e[0]) and per_round[e[0]] != e[2]:
				constant_in_round = false
			per_round[e[0]] = e[2]
	_check(per_round.size() == 4 and per_round.values().all(func(id): return M.ALL.has(id)), "chance 1: all 4 rounds got a valid modifier %s" % [per_round])
	_check(constant_in_round, "a round's modifier is the same in every state message of that round")
	var none := _play(0.0, 11)
	_check(none.states.all(func(e): return e[2] == ""), "chance 0: round_state always says no modifier")
	_check(all.secrets == none.secrets, "the secrets of a seed do not depend on the modifier chance (separate generator)")
	_check(all.match.scores == none.match.scores, "modifiers never change the points")
	var only: Array[String] = [M.LIMITED_MOVEMENT]
	var limited := _play(1.0, 4, only)
	_check(limited.states.all(func(e): return e[2] == "" or e[2] == M.LIMITED_MOVEMENT), "config.modifiers narrows the choice")

	# the performer leaves: the cancelled round carries no modifier into the next state message
	var m := GlassRoomMatch.new(_cfg(1.0), GlassSecretLibrary.load_default(), [1, 2, 3], 2)
	for p in [1, 2, 3]:
		m.set_ready(p)
	while m.state != S.PERFORMANCE:
		m.advance(0.1)
	_check(m.modifier != "", "a modifier is active during the round")
	m.player_left(m.performer)
	_check(m.modifier == "" and (m.call("_public_state") as Dictionary).modifier == "", "an aborted round has no modifier left over")


func _check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", what)
	else:
		failed += 1
		print("  FAIL ", what)
