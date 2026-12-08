class_name GuessBook
extends RefCounted
## Host-side record of one round's guesses (DESIGN.md 8.2, 8.3, edge cases 3, 5, 6, 12, 15).
## Judges each guess against the secret, enforces limits and the closing time, and keeps the order of correct answers
## for scoring. Nothing here is sent to observers except the per-guess result for the guesser.

enum Result { CORRECT, WRONG, REJECTED_CLOSED, REJECTED_LIMIT, REJECTED_ALREADY_CORRECT, REJECTED_NOT_OBSERVER, REJECTED_EMPTY, REJECTED_DUPLICATE }

var config: GlassRoomConfig
var secret: GlassSecret
var observers: Array[int] = []
var close_time := INF                    # host clock (seconds) when the performance ends
var entries: Array[Dictionary] = []      # every judged guess: {peer, text, time, correct}
var solvers: Array[int] = []             # observers in the order they were first correct
var solve_times: Dictionary = {}         # peer -> host time of the correct guess
var _used: Dictionary = {}               # peer (or -1 for the team) -> guesses used
var _seen: Dictionary = {}               # peer (or -1) -> normalised guesses already made


func _init(p_config: GlassRoomConfig, p_secret: GlassSecret, p_observers: Array[int], p_close_time: float = INF) -> void:
	config = p_config
	secret = p_secret
	observers = p_observers.duplicate()
	close_time = p_close_time


func is_team() -> bool:
	return config.guess_mode == GlassRoomConfig.GuessMode.TEAM


func limit() -> int:
	return config.team_guess_limit if is_team() else config.guesses_per_observer


func guesses_left(peer: int) -> int:
	return maxi(0, limit() - int(_used.get(-1 if is_team() else peer, 0)))


func has_solved(peer: int) -> bool:
	return solvers.has(peer) or (is_team() and not solvers.is_empty())


## Judge one guess received at host time `now`. Returns a Result.
func submit(peer: int, text: String, now: float) -> Result:
	if not observers.has(peer):
		return Result.REJECTED_NOT_OBSERVER
	if now > close_time + config.late_guess_grace:
		return Result.REJECTED_CLOSED
	if has_solved(peer):
		return Result.REJECTED_ALREADY_CORRECT
	text = text.strip_edges().substr(0, config.max_guess_length)
	var norm := GuessMatcher.normalize(text)
	if norm == "":
		return Result.REJECTED_EMPTY
	var key := -1 if is_team() else peer
	var seen: Array = _seen.get(key, [])
	if seen.has(norm):
		return Result.REJECTED_DUPLICATE   # repeating a wrong guess costs nothing
	if guesses_left(peer) <= 0:
		return Result.REJECTED_LIMIT
	_used[key] = int(_used.get(key, 0)) + 1
	seen.append(norm)
	_seen[key] = seen
	var correct := GuessMatcher.matches(text, secret)
	entries.append({"peer": peer, "text": text, "time": now, "correct": correct})
	if correct:
		solvers.append(peer)
		solve_times[peer] = now
		return Result.CORRECT
	return Result.WRONG


## The performer marks a guess correct (D5 fallback, only when the config allows it). Returns true if it counted.
func performer_confirm(entry_index: int) -> bool:
	if not config.allow_performer_confirm or entry_index < 0 or entry_index >= entries.size():
		return false
	var e := entries[entry_index]
	if e.correct or has_solved(e.peer):
		return false
	e.correct = true
	solvers.append(e.peer)
	solve_times[e.peer] = e.time
	return true


## An observer left: drop them from the completion condition (edge case 3). Their earlier correct answer still counts.
func remove_observer(peer: int) -> void:
	observers.erase(peer)


## Should the round end early (section 2)?
func is_complete() -> bool:
	match config.early_end:
		GlassRoomConfig.EarlyEnd.OFF:
			return false
		GlassRoomConfig.EarlyEnd.FIRST_CORRECT:
			return not solvers.is_empty()
		_:
			if is_team():
				return not solvers.is_empty()
			if observers.is_empty():
				return false
			for p in observers:
				if not solvers.has(p):
					return false
			return true


## Nobody can still guess (all solved or out of guesses): the round may also end.
func everyone_done() -> bool:
	for p in observers:
		if not has_solved(p) and guesses_left(p) > 0:
			return false
	return true


## What the performer's ticker shows for an entry, per config (1.3): full text, or nothing per guess.
func ticker_entry(i: int) -> Dictionary:
	var e := entries[i]
	if config.performer_feedback == GlassRoomConfig.PerformerFeedback.FULL_TEXT:
		return {"peer": e.peer, "text": e.text, "correct": e.correct}
	return {}
