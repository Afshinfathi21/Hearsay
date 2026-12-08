extends SceneTree
## Milestone M6: secrets and guessing (config, library, validation, selection, matching, the guess book).
## Run with: godot --headless --path . --script res://tests/glass_room_secrets_test.gd

var passed := 0
var failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_config()
	_test_library()
	_test_custom_validation()
	_test_selection()
	_test_matching()
	_test_guess_book()
	print("\nglass_room_secrets_test: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _cfg() -> GlassRoomConfig:
	return (load("res://Levels/Glass Room/Data/glass_room_config.tres") as GlassRoomConfig).duplicate()


func _test_config() -> void:
	var c := _cfg()
	_check(c != null, "config resource loads")
	_check(c.prepare_time == 10.0 and c.performance_time == 60.0 and c.reveal_time == 6.0 and c.scoring_time == 4.0 and c.transit_time == 3.0, "default timings match section 2")
	_check(c.guesses_per_observer == 5 and c.late_guess_grace == 0.0, "5 guesses per observer, no grace by default")
	_check(c.guess_mode == GlassRoomConfig.GuessMode.INDEPENDENT and c.performer_feedback == GlassRoomConfig.PerformerFeedback.FULL_TEXT, "independent guesses and full-text ticker by default (D7, D8)")
	_check(c.first_correct_points == 10 and c.later_correct_points == 5 and c.performer_points_per_solver == 4 and c.performer_speed_bonus_max == 4, "hybrid scoring numbers from section 9")


func _test_library() -> void:
	var lib := GlassSecretLibrary.load_default()
	_check(lib.errors.is_empty(), "shipped library has no errors %s" % [lib.errors])
	_check(lib.secrets.size() >= 40, "shipped library has %d secrets" % lib.secrets.size())
	for cat in GlassSecret.CATEGORIES:
		_check(lib.secrets.any(func(s): return s.category == cat), "category '%s' present" % cat)
	var all_self := true
	var bad := ""
	for s in lib.secrets:
		if not GuessMatcher.matches(s.text, s):
			all_self = false
			bad = s.id
	_check(all_self, "every secret matches its own display text %s" % bad)
	# no secret is accepted by a guess that is another secret's display text (the deck does not overlap)
	var overlaps := []
	for a in lib.secrets:
		for b in lib.secrets:
			if a != b and GuessMatcher.matches(b.text, a):
				overlaps.append("%s<-%s" % [a.id, b.id])
	_check(overlaps.is_empty(), "no secret is matched by another secret's text %s" % [overlaps])


func _test_custom_validation() -> void:
	var lib := GlassSecretLibrary.new()
	var n := lib.load_json_text("""{"secrets": [
		{"id": "ok1", "text": "teapot", "category": "object", "difficulty": 1},
		{"id": "", "text": "x", "category": "object"},
		{"id": "bad_cat", "text": "y", "category": "animal"},
		{"id": "bad_diff", "text": "z", "category": "object", "difficulty": 7},
		{"id": "ok1", "text": "duplicate", "category": "object"},
		{"id": "bad_grp", "text": "w", "category": "scenario", "groups": [["a"], []], "groups_required": 5},
		{"id": "punct", "text": "!!!", "category": "object"}
	]}""", "custom")
	_check(n == 1 and lib.secrets.size() == 1, "only the valid custom entry is added (%d)" % n)
	_check(lib.errors.size() >= 6, "each invalid entry is reported (%d errors)" % lib.errors.size())
	var joined := "\n".join(lib.errors)
	_check(joined.contains("unknown category") and joined.contains("difficulty") and joined.contains("duplicate") and joined.contains("groups_required") and joined.contains("empty after normalising"), "errors name the problem")
	var lib2 := GlassSecretLibrary.new()
	_check(lib2.load_json_text("{not json", "broken") == 0 and lib2.errors.size() == 1, "broken JSON is reported, not crashed on")
	_check(lib2.load_file("res://does/not/exist.json") == 0, "a missing file is reported")


func _test_selection() -> void:
	var lib := GlassSecretLibrary.load_default()
	var c := _cfg()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var used := PackedStringArray()
	var last := ""
	var repeats := 0
	var same_cat_in_row := 0
	for i in 30:
		var s := lib.pick(rng, c, used, last)
		if used.has(s.id):
			repeats += 1
		if s.category == last:
			same_cat_in_row += 1
		used.append(s.id)
		last = s.category
	_check(repeats == 0, "no repeats within a match")
	_check(same_cat_in_row == 0, "the category changes between rounds")
	c.categories = ["object"]
	c.max_difficulty = 1
	var ok := true
	for i in 20:
		var s := lib.pick(rng, c)
		ok = ok and s.category == "object" and s.difficulty == 1
	_check(ok, "category and difficulty filters are respected")
	var objs := lib.candidates(c)
	var all_ids := PackedStringArray()
	for s in objs:
		all_ids.append(s.id)
	_check(lib.pick(rng, c, all_ids) != null, "when the deck is used up, repeats are allowed instead of failing")
	c.categories = ["nope"]
	_check(lib.pick(rng, c) == null, "no candidates: null")
	var r1 := RandomNumberGenerator.new(); r1.seed = 7
	var r2 := RandomNumberGenerator.new(); r2.seed = 7
	_check(lib.pick(r1, _cfg()).id == lib.pick(r2, _cfg()).id, "selection is deterministic for a seed")


func _test_matching() -> void:
	var lib := GlassSecretLibrary.load_default()
	var cases := [
		# [secret id, guess, expected]
		["obj_umbrella", "Umbrella", true], ["obj_umbrella", "an umbrella!", true], ["obj_umbrella", "umbrela", true],
		["obj_umbrella", "UMBRELLAS", true], ["obj_umbrella", "it's an umbrella", true], ["obj_umbrella", "parasol", true],
		["obj_umbrella", "rain", false], ["obj_umbrella", "umb", false],
		["obj_phone", "cell-phone", true], ["obj_phone", "cellphone", true], ["obj_phone", "phone call", true], ["obj_phone", "pone", true],
		["obj_kite", "kit", false], ["obj_kite", "kites", true],
		["act_swim", "swimming", true], ["act_swim", "swim", true], ["act_swim", "Swims", true], ["act_swim", "swimmer", true], ["act_swim", "diving", false],
		["act_fish", "fishing", true], ["act_dance", "dancing", true], ["act_juggle", "jugling", true],
		["act_row", "rowing", true], ["act_row", "row a boat", true], ["act_row", "boat", false],
		["obj_toothbrush", "tooth brush", true], ["obj_toothbrush", "brushing teeth", false],
		["obj_steering_wheel", "steeringwheel", true], ["obj_steering_wheel", "driving", false],
		["obj_guitar", "gîtar", true],
		["sit_lost_keys", "can't find my keys", true], ["sit_lost_keys", "lost keys", true], ["sit_lost_keys", "keys", false], ["sit_lost_keys", "lost", false],
		["sit_stuck_elevator", "trapped in a lift", true], ["sit_stuck_elevator", "elevator", false],
		["scn_wrong_patient", "doctor operates on the wrong person", true], ["scn_wrong_patient", "surgeon makes a mistake", true],
		["scn_wrong_patient", "doctor", false], ["scn_wrong_patient", "surgery", false],
		["scn_haunted", "ghost", true], ["scn_haunted", "house", false], ["scn_haunted", "haunted house", true],
		["abs_fear", "scared", true], ["abs_fear", "afraid", true], ["abs_fear", "fearless", false],
		["abs_lie", "lying", true], ["abs_lie", "a liar", true],
	]
	var wrong := []
	for c in cases:
		var s := lib.find(c[0])
		if s == null or GuessMatcher.matches(c[1], s) != c[2]:
			wrong.append("%s/'%s'" % [c[0], c[1]])
	_check(wrong.is_empty(), "%d matching cases (typos, plurals, synonyms, accents, groups, near misses) %s" % [cases.size(), wrong])
	var spam := "umbrella hammer phone kite guitar ladder camera mirror"
	_check(not GuessMatcher.matches(spam, lib.find("obj_umbrella")), "a long list of words is not accepted")
	_check(not GuessMatcher.matches("", lib.find("obj_umbrella")) and not GuessMatcher.matches("  !? ", lib.find("obj_umbrella")), "empty and punctuation-only guesses never match")
	_check(GuessMatcher.normalize("  The Café's  Crème-Brûlée!! ") == "cafe creme brulee", "normalise: case, accents, punctuation, articles")
	_check(GuessMatcher.edit_distance("kitten", "sitting") == 3, "edit distance")


func _test_guess_book() -> void:
	var lib := GlassSecretLibrary.load_default()
	var c := _cfg()
	var s := lib.find("obj_umbrella")
	var book := GuessBook.new(c, s, [2, 3, 4], 60.0)
	_check(book.submit(9, "umbrella", 1.0) == GuessBook.Result.REJECTED_NOT_OBSERVER, "the performer (not an observer) cannot guess")
	_check(book.submit(2, "rain", 1.0) == GuessBook.Result.WRONG and book.guesses_left(2) == 4, "wrong guess uses one of 5")
	_check(book.submit(2, "Rain!", 1.5) == GuessBook.Result.REJECTED_DUPLICATE and book.guesses_left(2) == 4, "repeating a guess costs nothing")
	_check(book.submit(2, "   ", 1.5) == GuessBook.Result.REJECTED_EMPTY, "empty guess rejected")
	_check(book.submit(3, "umbrella", 2.0) == GuessBook.Result.CORRECT, "correct guess")
	_check(book.submit(3, "parasol", 2.5) == GuessBook.Result.REJECTED_ALREADY_CORRECT, "box locks after a correct guess")
	_check(book.submit(2, "an umbrella", 3.0) == GuessBook.Result.CORRECT, "second solver")
	_check(book.solvers == [3, 2], "solvers kept in arrival order (first-correct bonus)")
	_check(not book.is_complete(), "not complete while an observer is unsolved")
	for g in ["a", "b", "c", "d", "e"]:
		book.submit(4, "guess " + g, 4.0)
	_check(book.guesses_left(4) == 0 and book.submit(4, "umbrella", 5.0) == GuessBook.Result.REJECTED_LIMIT, "limit reached: further guesses rejected, even correct ones")
	_check(book.everyone_done(), "everyone done (solved or out of guesses)")
	book.remove_observer(4)
	_check(book.is_complete(), "observer leaves: completion recomputed without them (edge case 3)")
	# closing time and grace
	var b2 := GuessBook.new(c, s, [2], 60.0)
	_check(b2.submit(2, "umbrella", 60.05) == GuessBook.Result.REJECTED_CLOSED, "late guess rejected (no grace)")
	c.late_guess_grace = 0.2
	var b3 := GuessBook.new(c, s, [2], 60.0)
	_check(b3.submit(2, "umbrella", 60.15) == GuessBook.Result.CORRECT, "within the grace: accepted (D9)")
	_check(b3.submit(2, "x", 60.3) != GuessBook.Result.WRONG, "beyond the grace: never judged")
	# team mode
	var ct := _cfg()
	ct.guess_mode = GlassRoomConfig.GuessMode.TEAM
	ct.team_guess_limit = 2
	var bt := GuessBook.new(ct, s, [2, 3], 60.0)
	bt.submit(2, "rain", 1.0)
	_check(bt.guesses_left(3) == 1, "team mode: one shared limit")
	_check(bt.submit(3, "rain", 1.0) == GuessBook.Result.REJECTED_DUPLICATE, "team mode: shared duplicate check")
	_check(bt.submit(3, "umbrella", 2.0) == GuessBook.Result.CORRECT and bt.is_complete() and bt.has_solved(2), "team mode: one correct answer completes the team")
	# early-end options and nobody guessing
	var co := _cfg()
	co.early_end = GlassRoomConfig.EarlyEnd.OFF
	var bo := GuessBook.new(co, s, [2], 60.0)
	bo.submit(2, "umbrella", 1.0)
	_check(not bo.is_complete(), "early end off: never complete")
	var bn := GuessBook.new(_cfg(), s, [2, 3], 60.0)
	_check(bn.solvers.is_empty() and not bn.is_complete(), "nobody submits: nobody solved (edge case 6)")
	# performer confirm fallback
	var cc := _cfg()
	var bc := GuessBook.new(cc, lib.find("abs_jealousy"), [2], 60.0)
	bc.submit(2, "green eyed monster", 5.0)
	_check(not bc.performer_confirm(0), "performer confirm is off by default")
	cc.allow_performer_confirm = true
	_check(bc.performer_confirm(0) and bc.solvers == [2] and bc.solve_times[2] == 5.0, "performer confirm (D5 fallback) counts at the guess's time")
	_check(not bc.performer_confirm(0), "confirming twice does nothing")
	# ticker and long text
	_check(book.ticker_entry(0).text == "rain", "full-text ticker shows the guess")
	c.performer_feedback = GlassRoomConfig.PerformerFeedback.COUNT_ONLY
	_check(book.ticker_entry(0).is_empty(), "count-only ticker hides the text")
	var bl := GuessBook.new(_cfg(), s, [2], 60.0)
	bl.submit(2, "x".repeat(500), 1.0)
	_check(bl.entries[0].text.length() == 60, "guesses are cut to the maximum length")


func _check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", what)
	else:
		failed += 1
		print("  FAIL ", what)
