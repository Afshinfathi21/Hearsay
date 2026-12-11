extends Node
## The Glass Room's client side without a network: HUD (role, handicap, timer bar, secret card, guess log, scores),
## the clock ticks, every sound, and the fade between the rooms. Messages are fed to the same handler the RPC calls.
## It needs the project's autoloads (NetPlayers), so it runs as a scene:
## Run with: godot --headless --path . res://tests/glass_room_net_test.tscn

const S := GlassRoomMatch.State

var passed := 0
var failed := 0
var net: GlassRoomNet


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := (load("res://Levels/Glass Room/Scenes/glass_room.tscn") as PackedScene).instantiate() as GlassRoomEnvironment
	scene.spawn_preview_player = false
	get_tree().root.add_child(scene)
	await get_tree().physics_frame
	net = GlassRoomNet.new()
	net.name = "GlassRoomNet"
	scene.add_child(net)
	await get_tree().process_frame

	_test_sounds()
	_test_performer_hud()
	_test_observer_hud()
	_test_clock_and_bar()
	_test_log_and_scores()
	await _test_fade()
	print("\nglass_room_net_test: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _state(st: int, performer: int, modifier: String, left: float, rnd := 1) -> Dictionary:
	return {"state": st, "round": rnd, "performer": performer, "category": "object", "difficulty": 1, "modifier": modifier, "time_left": left}


func _test_sounds() -> void:
	var ok := true
	for e in GlassRoomSfx.EFFECTS:
		var w: AudioStreamWAV = net._sfx._stream(e)
		ok = ok and w != null and w.data.size() > 200
	_check(ok, "all %d Glass Room sounds exist and have audio data" % GlassRoomSfx.EFFECTS.size())
	_check(net._sfx._stream("lock") != null and net._sfx._stream("zzz_unknown") == null, "unknown names make no sound")
	_check(net._sfx._stream("tick") == net._sfx._stream("tick"), "sounds are built once and cached")
	net._sfx.play("correct")
	_check(net._sfx._players.size() == Sfx.POOL and net._sfx._players.any(func(p): return p.stream != null), "a sound is handed to a player of the pool")


func _test_performer_hud() -> void:
	var me := net.multiplayer.get_unique_id()
	net._handle("round_state", _state(S.ROUND_SETUP, me, "one_handed_left", 2.0))
	net._handle("secret_assigned", {"round": 1, "secret": "umbrella"})
	net._update_ui()
	_check(net._role.visible and net._role.text.contains("PERFORMER"), "performer: role banner says so")
	_check(net._mod_label.visible and net._mod_label.text.contains("LEFT ARM TIED"), "the handicap is announced")
	_check(net._card.visible and net._card.text.contains("UMBRELLA"), "the secret card shows the secret")
	_check(net.modifier == "one_handed_left" and not net._guess_row.visible, "performer has no guess box")
	net._handle("round_state", _state(S.TRANSIT_OUT, me, "one_handed_left", 3.0))
	net._update_ui()
	_check(net._help.visible and net._help.text.contains("MOUSE"), "the controls help is shown to the performer")
	net._handle("round_state", _state(S.PERFORMANCE, me, "", 60.0))
	net._update_ui()
	_check(not net._mod_label.visible and net._log.visible, "no handicap: no banner; the guess log is shown")
	net._handle("round_state", _state(S.SCORING, me, "", 4.0))
	net._update_ui()
	_check(not net._help.visible and not net._log.visible and not net._card.visible, "after the performance the performer HUD is gone")


func _test_observer_hud() -> void:
	var me := net.multiplayer.get_unique_id()
	net.secret_text = ""
	net._handle("round_state", _state(S.ROUND_SETUP, me + 1, "slow_motion", 2.0, 2))
	net._update_ui()
	_check(net._role.visible and net._role.text.contains("OBSERVER") and not net._card.visible, "observer: role banner, no secret card")
	_check(net._mod_label.visible and net._mod_label.text.contains("SLOW MOTION"), "observers are told the handicap too")
	net._handle("round_state", _state(S.PERFORMANCE, me + 1, "slow_motion", 60.0, 2))
	net._update_ui()
	_check(net._guess_row.visible and not net._help.visible and not net._log.visible, "observer: guess box, no performer tools")
	net._handle("round_state", _state(S.REVEAL, me + 1, "slow_motion", 6.0, 2))
	net._update_ui()
	_check(not net._guess_row.visible, "no guessing during the reveal")


func _test_clock_and_bar() -> void:
	var me := net.multiplayer.get_unique_id()
	net._handle("round_state", _state(S.PERFORMANCE, me + 1, "", 60.0))
	net._update_ui()
	_check(is_equal_approx(net._bar.value, 100.0) and net._bar.visible, "timer bar starts full")
	net.time_left = 30.0
	net._update_ui()
	_check(is_equal_approx(net._bar.value, 50.0), "timer bar at half")
	_check(net._bar_fill.bg_color.r < 0.5, "bar is calm blue early on")
	net.time_left = 8.0
	net._update_ui()
	_check(net._bar_fill.bg_color.r > 0.9, "bar turns red in the last 10 seconds")
	net._last_tick = -1
	net.time_left = 20.0
	net._tick_sounds()
	_check(net._last_tick == -1, "no tick before the last 10 seconds")
	net.time_left = 9.4
	net._tick_sounds()
	_check(net._last_tick == 10, "first tick at 10")
	net.time_left = 9.1
	net._tick_sounds()
	_check(net._last_tick == 10, "one tick per second")
	net.time_left = 2.5
	net._tick_sounds()
	_check(net._last_tick == 3, "ticks go on to the last seconds")
	net._handle("round_state", _state(S.PREPARATION, me + 1, "", 10.0))
	net.time_left = 9.0
	net._tick_sounds()
	_check(net._last_tick == -1, "preparation is silent until the last 3 seconds")
	net.time_left = 2.2
	net._tick_sounds()
	_check(net._last_tick == 3, "...then counts the performer in")
	net._handle("round_state", _state(S.REVEAL, me + 1, "", 6.0))
	net.time_left = 3.0
	net._tick_sounds()
	_check(net._last_tick == -1, "no ticking in other states")


func _test_log_and_scores() -> void:
	var me := net.multiplayer.get_unique_id()
	net._handle("round_state", _state(S.ROUND_SETUP, me, "", 2.0, 3))
	net._handle("round_state", _state(S.PERFORMANCE, me, "", 60.0, 3))
	net._handle("guess_ticker", {"peer": me + 1, "text": "cat", "correct": false})
	net._handle("guess_ticker", {"peer": me + 2, "text": "dog", "correct": true})
	_check(net._log.text.contains("\"CAT\"") and net._log.text.contains("\"DOG\"") and net._log.text.contains("✔") and net._log.text.contains("✘"), "the performer's log lists the guesses")
	net._handle("guess_ticker", {"count": 7})
	_check(net._log.text.contains("GUESSES SO FAR: 7") and not net._log.text.contains("7\nGUESSES SO FAR: 7"), "count-only feedback replaces the last line")
	for i in 12:
		net._handle("guess_ticker", {"peer": me + 1, "text": "g%d" % i, "correct": false})
	_check(net._log_lines.size() <= 8, "the log keeps the last 8 lines")
	net._handle("round_state", _state(S.ROUND_SETUP, me, "", 2.0, 4))
	_check(net._log.text == "", "a new round clears the log")
	net._handle("scores", {"round": {}, "total": {me: 12, me + 1: 7}})
	_check(net._board.text.contains("12") and net._board.text.contains("7") and net._center.visible, "scores: board and centre card")
	net._handle("round_aborted", {"round": 4, "reason": "performer_left"})
	_check(net._feedback.text.contains("CANCELLED"), "a cancelled round is announced")


func _test_fade() -> void:
	var t := Transform3D(Basis(), Vector3(0, 0, 5))
	net._travel(t)
	_check(net._pending_teleport, "the move waits for the screen to go dark")
	await get_tree().create_timer(0.25).timeout
	_check(net._fade.color.a > 0.3, "the screen is fading to black (%.2f)" % net._fade.color.a)
	await get_tree().create_timer(1.2).timeout
	_check(is_zero_approx(net._fade.color.a) and not net._pending_teleport, "faded back in and the move is done")
	# a second move before the first has landed finishes the first one
	net._travel(t)
	await get_tree().create_timer(0.1).timeout
	net._travel(t)
	await get_tree().create_timer(1.4).timeout
	_check(not net._pending_teleport and is_zero_approx(net._fade.color.a), "two quick moves both complete, the screen ends clear")


func _check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", what)
	else:
		failed += 1
		print("  FAIL ", what)
