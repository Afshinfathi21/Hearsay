class_name GlassRoomBot
extends RefCounted
## Offline stand-in for a player (milestone M7): lets a full match run without a network or other people.
## As an observer it guesses every few seconds; with probability `skill` per guess it "reads the performance" and
## guesses the answer (it peeks at the host's secret, which is only acceptable because bots run offline on the host).
## As the performer it reports a pose change every `pose_interval` seconds (or never, to test the idle nudge).

var peer := 0
var skill := 0.3
var guess_interval := 6.0
var pose_interval := 2.0
var rng := RandomNumberGenerator.new()
var _next_guess := 0.0
var _next_pose := 0.0


func _init(p_peer: int, p_skill := 0.3, seed_value := 0) -> void:
	peer = p_peer
	skill = p_skill
	rng.seed = seed_value + p_peer * 7919


func update(m: GlassRoomMatch) -> void:
	if not m.players.has(peer):
		return
	if m.state != GlassRoomMatch.State.PERFORMANCE:
		_next_guess = m.now + rng.randf_range(1.0, guess_interval)
		_next_pose = m.now
		return
	if m.performer == peer:
		if pose_interval > 0.0 and m.now >= _next_pose:
			_next_pose = m.now + pose_interval
			m.report_pose_change(peer)
		return
	if m.book == null or m.book.has_solved(peer) or m.book.guesses_left(peer) <= 0 or m.now < _next_guess:
		return
	_next_guess = m.now + rng.randf_range(guess_interval * 0.5, guess_interval * 1.5)
	if rng.randf() < skill:
		m.submit_guess(peer, m.secret.text)
	else:
		var pool := m.library.secrets
		m.submit_guess(peer, pool[rng.randi_range(0, pool.size() - 1)].text if m.secret.text != "" else "?")
