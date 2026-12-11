extends SceneTree
## Milestone M7: the round state machine with a fake clock and bots. Full matches, early end, edge cases, scoring,
## and the information rule: no secret in any message to an observer before the reveal.
## Run with: godot --headless --path . --script res://tests/glass_room_match_test.gd

const S := GlassRoomMatch.State

var passed := 0
var failed := 0
var log: Array = []      # [target, kind, data, state]


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_full_match()
	_test_scoring()
	_test_early_end()
	_test_no_secret_leak()
	_test_disconnects()
	_test_loading_and_join()
	_test_idle_nudge_and_late_guess()
	_test_team_and_feedback()
	_test_many_seeds()
	print("\nglass_room_match_test: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _cfg() -> GlassRoomConfig:
	return (load("res://Levels/Glass Room/Data/glass_room_config.tres") as GlassRoomConfig).duplicate()


func _lib() -> GlassSecretLibrary:
	return GlassSecretLibrary.load_default()


func _match(players: Array[int], cfg: GlassRoomConfig = null, seed_value := 1) -> GlassRoomMatch:
	log.clear()
	var m := GlassRoomMatch.new(cfg if cfg else _cfg(), _lib(), players, seed_value)
	m.message.connect(func(t, k, d): log.append([t, k, d, m.state, m.round_index]))
	return m


func _ready_all(m: GlassRoomMatch) -> void:
	for p in m.players.duplicate():
		m.set_ready(p)


func _run_bots(m: GlassRoomMatch, bots: Array, seconds: float) -> void:
	var t := 0.0
	while t < seconds and m.state != S.MATCH_SUMMARY:
		for b in bots:
			b.update(m)
		m.advance(0.1)
		t += 0.1


func _states(m: GlassRoomMatch) -> Array:
	var seen := []
	m.state_changed.connect(func(s): seen.append(s))
	return seen


func _test_full_match() -> void:
	var m := _match([1, 2, 3, 4])
	var seen := _states(m)
	_check(m.state == S.LOADING, "starts in LOADING")
	_ready_all(m)
	_check(m.state == S.ROUND_SETUP and m.performer == 1, "all ready: first performer is the first player")
	var bots := [GlassRoomBot.new(1, 0.4), GlassRoomBot.new(2, 0.4), GlassRoomBot.new(3, 0.4), GlassRoomBot.new(4, 0.4)]
	_run_bots(m, bots, 2000.0)
	_check(m.state == S.MATCH_SUMMARY and m.end_reason == GlassRoomMatch.EndReason.COMPLETED, "a full 4-player match plays to the summary")
	_check(m.round_index == 4 and m.performed == [1, 2, 3, 4], "everyone performs once, in rotation")
	var order := [S.ROUND_SETUP, S.TRANSIT_OUT, S.PREPARATION, S.PERFORMANCE]
	_check(seen.slice(0, 4) == order and seen.has(S.REVEAL) and seen.has(S.SCORING) and seen.has(S.TRANSIT_BACK), "states follow section 3 %s" % [seen.slice(0, 8)])
	var ids := {}
	for s in m.used_secret_ids:
		ids[s] = true
	_check(ids.size() == 4, "four different secrets")
	_check(m.result().points.size() == 4 and m.result().has("eliminated"), "result has points per player and eliminated ids (D10)")
	var two := _match([5, 6])
	_ready_all(two)
	_run_bots(two, [GlassRoomBot.new(5, 1.0), GlassRoomBot.new(6, 1.0)], 1000.0)
	_check(two.state == S.MATCH_SUMMARY and two.round_index == 2, "two players: two rounds (edge case 1)")
	# timings: a round with nobody guessing lasts setup + transit + prepare + performance + closed + reveal + scoring + transit
	var c := _cfg()
	var q := _match([1, 2], c)
	_ready_all(q)
	var t0 := q.now
	while q.round_index == 1 and q.state != S.NEXT_PERFORMER and q.now - t0 < 500.0:
		q.advance(0.05)
	var expect := c.round_setup_time + c.transit_time + c.prepare_time + c.performance_time + c.closed_time + c.reveal_time + c.scoring_time + c.transit_time
	_check(absf((q.now - t0) - expect) < 0.2, "unsolved round lasts %.1f s (expected %.1f)" % [q.now - t0, expect])


func _test_scoring() -> void:
	var c := _cfg()
	var s := _lib().find("obj_umbrella")
	var b := GuessBook.new(c, s, [2, 3, 4], 60.0)
	b.submit(2, "umbrella", 15.0)
	b.submit(3, "umbrella", 30.0)
	var pts := GlassRoomScoring.score_round(c, b, 1, 0.0)
	_check(pts[2] == 10 and pts[3] == 5 and not pts.has(4), "observers: +10 first, +5 later, 0 unsolved")
	_check(pts[1] == 4 * 2 + 3, "performer: +4 per solver plus speed (first solve at 15 of 60 s -> +3), got %d" % pts[1])
	var nb := GuessBook.new(c, s, [2, 3], 60.0)
	nb.submit(2, "rain", 5.0)
	_check(GlassRoomScoring.score_round(c, nb, 1, 0.0).is_empty(), "nobody solves: nobody scores (edge cases 4, 6)")
	c.guess_mode = GlassRoomConfig.GuessMode.TEAM
	var tb := GuessBook.new(c, s, [2, 3], 60.0)
	tb.submit(3, "umbrella", 0.0)
	var tp := GlassRoomScoring.score_round(c, tb, 1, 0.0)
	_check(tp[2] == 10 and tp[3] == 10 and tp[1] == 4 * 2 + 4, "team mode: the shared answer counts for every observer")


func _test_early_end() -> void:
	var m := _match([1, 2, 3])
	_ready_all(m)
	while m.state != S.PERFORMANCE:
		m.advance(0.1)
	m.advance(5.0)
	m.submit_guess(2, m.secret.text)
	_check(m.state == S.PERFORMANCE, "one of two observers solved: round goes on")
	m.advance(3.0)
	m.submit_guess(3, m.secret.text)
	_check(m.state == S.REVEAL and m.round_solved, "all observers solved: early end to REVEAL (SOLVED)")
	var reveal_len := m.time_left()
	_check(absf(reveal_len - (m.config.reveal_time + m.config.celebration_time)) < 0.01, "a solved round adds the short celebration")
	while m.state != S.TRANSIT_BACK:
		m.advance(0.1)
	_check(m.scores[2] == 10 and m.scores[3] == 5 and m.scores[1] > 8, "scores applied after SCORING %s" % [m.scores])
	_check(log.any(func(e): return e[1] == "scores" and e[0] == GlassRoomMatch.ALL), "scores are public")


func _test_no_secret_leak() -> void:
	for seed_value in [1, 2, 3, 4, 5]:
		var m := _match([1, 2, 3, 4], null, seed_value)
		var secrets_by_round := {}
		m.message.connect(func(t, k, d):
			if k == "secret_assigned":
				secrets_by_round[d.round] = [t, d.secret])
		_ready_all(m)
		_run_bots(m, [GlassRoomBot.new(1, 0.3, seed_value), GlassRoomBot.new(2, 0.3, seed_value), GlassRoomBot.new(3, 0.3, seed_value), GlassRoomBot.new(4, 0.3, seed_value)], 2000.0)
		var leaks := []
		for e in log:
			var target: int = e[0]
			var kind: String = e[1]
			var data: Dictionary = e[2]
			var st: int = e[3]
			if kind == "secret_assigned":
				continue
			for r in secrets_by_round:
				if e[4] != r:
					continue   # each secret is checked only against messages of its own round
				var performer: int = secrets_by_round[r][0]
				var text: String = secrets_by_round[r][1]
				var reaches_observer := target == GlassRoomMatch.ALL or target != performer
				var reveal_kind: bool = kind in ["reveal", "match_summary", "scores"]
				if reaches_observer and not reveal_kind and _contains(data, text, kind, target, performer):
					leaks.append("%s->%d" % [kind, target])
		var assigned_to_performer := true
		for r in secrets_by_round:
			assigned_to_performer = assigned_to_performer and m.performed[r - 1] == secrets_by_round[r][0]
		_check(leaks.is_empty() and assigned_to_performer and secrets_by_round.size() == 4, "seed %d: secret only to the performer; never in a public or observer message before REVEAL %s" % [seed_value, leaks])
	var pub := _match([1, 2]).call("_public_state") as Dictionary
	_check(pub.keys().all(func(k): return k in ["state", "round", "performer", "category", "difficulty", "modifier", "time_left"]), "round_state has only the documented, secret-free fields")


## Does a message contain the secret, its length, or the guesser's own words? (Guess results carry only a result code.)
func _contains(data: Dictionary, text: String, kind: String, target: int, performer: int) -> bool:
	for k in data:
		var v = data[k]
		if v is String and (v == text or GuessMatcher.normalize(v) == GuessMatcher.normalize(text)):
			# the guesser's own correct guess echoed in the performer's ticker goes only to the performer
			return not (kind == "guess_ticker" and target == performer)
		if k in ["length", "letters", "hash"]:
			return true
	return false


func _test_disconnects() -> void:
	# performer leaves mid-performance: abort, no points, next performer
	var m := _match([1, 2, 3, 4])
	_ready_all(m)
	while m.state != S.PERFORMANCE:
		m.advance(0.1)
	m.submit_guess(2, m.secret.text)
	m.player_left(1)
	_check(log.any(func(e): return e[1] == "round_aborted"), "performer disconnects: round aborted (edge case 2)")
	m.advance(m.config.abort_notice_time + 0.2)
	_check(m.state == S.ROUND_SETUP and m.performer == 2 and m.scores[2] == 0, "no points for the void round; next performer starts")
	# observer leaves: round continues, completion recomputed
	while m.state != S.PERFORMANCE:
		m.advance(0.1)
	m.submit_guess(3, m.secret.text)
	m.player_left(4)
	_check(m.state == S.REVEAL, "observer leaves: the rest had solved, so the round ends early (edge case 3)")
	# fewer than two players: abandoned
	m.player_left(3)
	_check(m.state == S.MATCH_SUMMARY and m.end_reason == GlassRoomMatch.EndReason.ABANDONED, "one player left: match abandoned (edge case 14)")
	# host leaves
	var h := _match([1, 2, 3])
	_ready_all(h)
	h.advance(3.0)
	h.player_left(1, true)
	_check(h.state == S.MATCH_SUMMARY and h.end_reason == GlassRoomMatch.EndReason.HOST_LEFT, "host leaves: match ends (edge case 11)")
	# elimination: spectator, never performs or scores
	var e := _match([1, 2, 3, 4])
	_ready_all(e)
	e.eliminate(3)
	_check(e.eliminated == [3] and not e.players.has(3), "eliminated player becomes a spectator (edge case 13)")
	_run_bots(e, [GlassRoomBot.new(1, 1.0), GlassRoomBot.new(2, 1.0), GlassRoomBot.new(3, 1.0), GlassRoomBot.new(4, 1.0)], 2000.0)
	_check(not e.performed.has(3) and e.scores[3] == 0 and e.result().eliminated == [3], "spectator never performs and never scores")
	var rejected := false
	var e2 := _match([1, 2, 3])
	_ready_all(e2)
	e2.eliminate(3)
	while e2.state != S.PERFORMANCE:
		e2.advance(0.1)
	e2.submit_guess(3, e2.secret.text)
	rejected = log.any(func(x): return x[1] == "guess_result" and x[0] == 3 and x[2].result == GuessBook.Result.REJECTED_NOT_OBSERVER)
	_check(rejected and e2.state == S.PERFORMANCE, "a spectator's guess is rejected")


func _test_loading_and_join() -> void:
	var m := _match([1, 2, 3])
	_check(m.add_player(4), "joining is allowed while loading")
	m.set_ready(1)
	m.set_ready(2)
	m.set_ready(4)
	_check(m.state == S.LOADING, "waits for every player")
	m.advance(m.config.load_timeout + 0.1)
	_check(not m.players.has(3) and m.state == S.ROUND_SETUP, "loading timeout drops the player who never got ready")
	_check(not m.add_player(9), "joining during the match is rejected (edge case 10)")
	var solo := _match([1, 2])
	solo.set_ready(1)
	solo.advance(solo.config.load_timeout + 0.1)
	_check(solo.state == S.MATCH_SUMMARY and solo.end_reason == GlassRoomMatch.EndReason.ABANDONED, "not enough players after loading: abandoned")


func _test_idle_nudge_and_late_guess() -> void:
	var m := _match([1, 2])
	_ready_all(m)
	while m.state != S.PERFORMANCE:
		m.advance(0.1)
	m.advance(m.config.idle_nudge_time - 1.0)
	_check(not log.any(func(e): return e[1] == "idle_nudge"), "no nudge before 15 s")
	m.advance(1.2)
	var nudges := log.filter(func(e): return e[1] == "idle_nudge")
	_check(nudges.size() == 1 and nudges[0][0] == 1, "idle performer gets one private nudge (edge case 7)")
	m.report_pose_change(1)
	m.advance(5.0)
	_check(log.filter(func(e): return e[1] == "idle_nudge").size() == 1, "moving resets the nudge")
	while m.state == S.PERFORMANCE:
		m.advance(0.05)
	_check(log.any(func(e): return e[1] == "box_locking"), "box-locking warning before the end")
	m.submit_guess(2, m.secret.text)
	var last: Array = log.filter(func(e): return e[1] == "guess_result").back()
	_check(last[2].result == GuessBook.Result.REJECTED_CLOSED and m.book.solvers.is_empty(), "guess after the host clock closed is rejected (edge case 12)")


func _test_team_and_feedback() -> void:
	var c := _cfg()
	c.performer_feedback = GlassRoomConfig.PerformerFeedback.COUNT_ONLY
	var m := _match([1, 2, 3], c)
	_ready_all(m)
	while m.state != S.PERFORMANCE:
		m.advance(0.1)
	m.submit_guess(2, "something wrong")
	var tick: Array = log.filter(func(e): return e[1] == "guess_ticker")
	_check(tick.size() == 1 and tick[0][0] == 1 and tick[0][2] == {"count": 1}, "count-only ticker: the performer sees only the count")
	var res: Array = log.filter(func(e): return e[1] == "guess_result")
	_check(res.size() == 1 and res[0][0] == 2 and res[0][2].keys() == ["result", "left"], "guess result goes only to the guesser, without the answer")
	c.performer_feedback = GlassRoomConfig.PerformerFeedback.NONE
	m.submit_guess(3, "also wrong")
	_check(log.filter(func(e): return e[1] == "guess_ticker").size() == 1, "no ticker when feedback is off")


func _test_many_seeds() -> void:
	var bad := 0
	for sd in range(10, 40):
		var n := 2 + sd % 3
		var ps: Array[int] = []
		for i in n:
			ps.append(i + 1)
		var m := _match(ps, null, sd)
		_ready_all(m)
		var bots := []
		for p in ps:
			bots.append(GlassRoomBot.new(p, 0.15 + (sd % 5) * 0.2, sd))
		_run_bots(m, bots, 3000.0)
		var total := 0
		for p in m.scores:
			total += m.scores[p]
		if m.state != S.MATCH_SUMMARY or m.round_index != n or total < 0:
			bad += 1
	_check(bad == 0, "30 random bot matches (2 to 4 players) all finish (%d bad)" % bad)


func _check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", what)
	else:
		failed += 1
		print("  FAIL ", what)
