class_name GlassRoomMatch
extends RefCounted
## The Glass Room round state machine (DESIGN.md section 3), host-authoritative and network-free (milestone M7).
## Time only moves through `advance(delta)`, so the whole match runs headless with a fake clock.
##
## Everything the match wants players to know leaves through the `message` signal:
##   target == ALL    public: no field ever depends on the secret before REVEAL
##   target == peer   private: the secret goes only to the performer (`secret_assigned`), guess results only to the guesser
## M8 turns these into RPCs; the "no secret reaches an observer" test runs against the same signal.

signal message(target: int, kind: String, data: Dictionary)
signal state_changed(state: State)

const ALL := 0

enum State { LOADING, ROUND_SETUP, TRANSIT_OUT, PREPARATION, PERFORMANCE, CLOSED, REVEAL, SCORING, TRANSIT_BACK, NEXT_PERFORMER, MATCH_SUMMARY }
enum EndReason { NONE, COMPLETED, ABANDONED, HOST_LEFT }

var config: GlassRoomConfig
var library: GlassSecretLibrary
var rng := RandomNumberGenerator.new()
var mod_rng := RandomNumberGenerator.new()   # modifiers have their OWN generator: they never depend on, or change, the secret picks

var state: State = State.LOADING
var now := 0.0                         # host clock (seconds)
var state_time := 0.0                  # time spent in the current state
var round_index := 0
var players: Array[int] = []           # active players, in join order (also the rotation order)
var eliminated: Array[int] = []        # spectators (edge case 13): never perform, never score
var ready: Dictionary = {}             # LOADING: peer -> true
var queue: Array[int] = []             # who still has to perform
var performed: Array[int] = []
var performer := -1
var secret: GlassSecret
var modifier := GlassRoomModifier.NONE   # this round's handicap for the performer (public: everybody is told)
var book: GuessBook
var used_secret_ids := PackedStringArray()
var last_category := ""
var scores: Dictionary = {}            # peer -> total points this match
var round_points: Dictionary = {}      # last round's points
var round_solved := false              # the last performance ended early because it was solved
var end_reason: EndReason = EndReason.NONE
var _performance_start := 0.0
var _last_pose_change := 0.0
var _nudged := false


func _init(p_config: GlassRoomConfig, p_library: GlassSecretLibrary, p_players: Array[int], seed_value: int = 0) -> void:
	config = p_config
	library = p_library
	players = p_players.duplicate()
	rng.seed = seed_value
	mod_rng.seed = seed_value ^ 0x4D4F44
	for p in players:
		scores[p] = 0


# --- input from players (the host calls these; M8 routes RPCs here) ---------------------------------------------

func set_ready(peer: int) -> void:
	if state == State.LOADING and players.has(peer):
		ready[peer] = true
		if _all_ready():
			_begin_match()


## Edge case 10: joining is only possible before the match starts.
func add_player(peer: int) -> bool:
	if state != State.LOADING or players.has(peer):
		return false
	players.append(peer)
	scores[peer] = 0
	return true


func submit_guess(peer: int, text: String) -> void:
	if state != State.PERFORMANCE and state != State.CLOSED:
		_send(peer, "guess_result", {"result": GuessBook.Result.REJECTED_CLOSED, "left": 0})
		return
	if peer == performer or eliminated.has(peer):
		_send(peer, "guess_result", {"result": GuessBook.Result.REJECTED_NOT_OBSERVER, "left": 0})
		return
	var res := book.submit(peer, text, now)
	_send(peer, "guess_result", {"result": res, "left": book.guesses_left(peer)})
	if res == GuessBook.Result.CORRECT or res == GuessBook.Result.WRONG:
		var i := book.entries.size() - 1
		var tick := book.ticker_entry(i)
		if config.performer_feedback == GlassRoomConfig.PerformerFeedback.NONE:
			pass
		elif tick.is_empty():
			_send(performer, "guess_ticker", {"count": book.entries.size()})
		else:
			_send(performer, "guess_ticker", tick)
		if res == GuessBook.Result.CORRECT:
			_send(ALL, "observer_solved", {"peer": peer, "order": book.solvers.size()})
	if state == State.PERFORMANCE and book.is_complete():
		round_solved = true
		_enter(State.REVEAL)


## The performer's pose changed (used for the idle nudge, edge case 7).
func report_pose_change(peer: int) -> void:
	if peer == performer:
		_last_pose_change = now
		_nudged = false


func performer_confirm(peer: int, entry_index: int) -> void:
	if peer == performer and state == State.PERFORMANCE and book.performer_confirm(entry_index):
		var e := book.entries[entry_index]
		_send(e.peer, "guess_result", {"result": GuessBook.Result.CORRECT, "left": book.guesses_left(e.peer)})
		_send(ALL, "observer_solved", {"peer": e.peer, "order": book.solvers.size()})
		if book.is_complete():
			round_solved = true
			_enter(State.REVEAL)


## A player left (edge cases 2, 3, 11, 14).
func player_left(peer: int, is_host := false) -> void:
	if is_host:
		end_reason = EndReason.HOST_LEFT
		_enter(State.MATCH_SUMMARY)
		return
	if eliminated.has(peer):
		eliminated.erase(peer)
		return
	if not players.has(peer):
		return
	players.erase(peer)
	queue.erase(peer)
	ready.erase(peer)
	_send(ALL, "player_left", {"peer": peer})
	if state == State.MATCH_SUMMARY:
		return
	if players.size() < 2:
		end_reason = EndReason.ABANDONED
		_enter(State.MATCH_SUMMARY)
		return
	if state == State.LOADING:
		if _all_ready():
			_begin_match()
		return
	if peer == performer and _round_in_progress():
		abort_round("performer_left")
		return
	if book != null:
		book.remove_observer(peer)
		if state == State.PERFORMANCE and book.is_complete():
			round_solved = true
			_enter(State.REVEAL)


## Edge case 13: the player becomes a spectator.
func eliminate(peer: int) -> void:
	if not players.has(peer):
		return
	player_left(peer)
	if state != State.MATCH_SUMMARY or end_reason != EndReason.HOST_LEFT:
		eliminated.append(peer)


## The round is void: no points; the performer is re-queued if still playing (section 3, ABORTED).
func abort_round(reason: String) -> void:
	_send(ALL, "round_aborted", {"round": round_index, "reason": reason})
	if players.has(performer) and not queue.has(performer):
		queue.push_front(performer)
		performed.erase(performer)
	secret = null
	modifier = GlassRoomModifier.NONE
	book = null
	performer = -1
	round_points = {}
	_enter(State.NEXT_PERFORMER)


# --- clock ---------------------------------------------------------------------------------------------------------

func advance(delta: float) -> void:
	# step in small slices so that a large delta still passes through every state in order
	var remaining := delta
	while remaining > 0.0 and state != State.MATCH_SUMMARY:
		var step := minf(remaining, 0.05)
		now += step
		state_time += step
		remaining -= step
		_tick()
	if state == State.MATCH_SUMMARY:
		now += remaining


func time_left() -> float:
	return maxf(0.0, _duration(state) - state_time)


## The public result for the shared match layer (D10): points per player and eliminated ids.
func result() -> Dictionary:
	return {"points": scores.duplicate(), "eliminated": eliminated.duplicate(), "end_reason": end_reason}


# --- internals -----------------------------------------------------------------------------------------------------

func _tick() -> void:
	match state:
		State.LOADING:
			if state_time >= config.load_timeout:
				for p in players.duplicate():
					if not ready.has(p):
						player_left(p)
				if state == State.LOADING:
					_begin_match()
		State.PERFORMANCE:
			if config.idle_nudge_time > 0.0 and not _nudged and now - _last_pose_change >= config.idle_nudge_time:
				_nudged = true
				_send(performer, "idle_nudge", {})
			if state_time >= config.performance_time - config.box_lock_warning and state_time - 0.05 < config.performance_time - config.box_lock_warning:
				_send(ALL, "box_locking", {"in": config.box_lock_warning})
			if state_time >= config.performance_time:
				_timed_enter(State.CLOSED, state_time - config.performance_time)
		State.NEXT_PERFORMER:
			if state_time >= _duration(state):
				_pick_next()
		_:
			var d := _duration(state)
			if d >= 0.0 and state_time >= d:
				_timed_enter(_next(state), state_time - d)


## A timer-driven transition keeps the overshoot, so round timings stay exact whatever the step size.
func _timed_enter(s: State, overflow: float) -> void:
	_enter(s)
	if state == s:
		state_time = overflow


func _duration(s: State) -> float:
	match s:
		State.ROUND_SETUP: return config.round_setup_time
		State.TRANSIT_OUT: return config.transit_time
		State.PREPARATION: return config.prepare_time
		State.PERFORMANCE: return config.performance_time
		State.CLOSED: return config.closed_time + config.late_guess_grace
		State.REVEAL: return config.reveal_time + (config.celebration_time if round_solved else 0.0)
		State.SCORING: return config.scoring_time
		State.TRANSIT_BACK: return config.transit_time
		State.NEXT_PERFORMER: return config.abort_notice_time if performer == -1 and round_index > 0 and _last_was_abort else 0.0
	return -1.0


var _last_was_abort := false


func _next(s: State) -> State:
	match s:
		State.ROUND_SETUP: return State.TRANSIT_OUT
		State.TRANSIT_OUT: return State.PREPARATION
		State.PREPARATION: return State.PERFORMANCE
		State.CLOSED: return State.REVEAL
		State.REVEAL: return State.SCORING
		State.SCORING: return State.TRANSIT_BACK
		State.TRANSIT_BACK: return State.NEXT_PERFORMER
	return State.MATCH_SUMMARY


func _enter(s: State) -> void:
	var from := state
	state = s
	state_time = 0.0
	match s:
		State.ROUND_SETUP:
			_last_was_abort = false
			round_solved = false
			_send(ALL, "round_state", _public_state())
		State.PERFORMANCE:
			_performance_start = now
			_last_pose_change = now
			_nudged = false
			book = GuessBook.new(config, secret, _observers(), now + config.performance_time)
			_send(ALL, "round_state", _public_state())
		State.CLOSED:
			_send(ALL, "round_state", _public_state())
		State.REVEAL:
			_send(ALL, "round_state", _public_state())
			_send(ALL, "reveal", {"round": round_index, "secret": secret.text, "category": secret.category, "solvers": book.solvers.duplicate(), "solved_early": round_solved})
		State.SCORING:
			round_points = GlassRoomScoring.score_round(config, book, performer, _performance_start)
			for p in round_points:
				if scores.has(p):
					scores[p] += round_points[p]
			_send(ALL, "round_state", _public_state())
			_send(ALL, "scores", {"round": round_points.duplicate(), "total": scores.duplicate()})
		State.NEXT_PERFORMER:
			_last_was_abort = from != State.TRANSIT_BACK
			_send(ALL, "round_state", _public_state())
			if _duration(State.NEXT_PERFORMER) <= 0.0:
				_pick_next()
				return
		State.MATCH_SUMMARY:
			if end_reason == EndReason.NONE:
				end_reason = EndReason.COMPLETED
			performer = -1
			_send(ALL, "match_summary", {"total": scores.duplicate(), "end_reason": end_reason})
		_:
			_send(ALL, "round_state", _public_state())
	state_changed.emit(s)


func _begin_match() -> void:
	queue = players.duplicate()
	performed.clear()
	_enter(State.NEXT_PERFORMER)


func _pick_next() -> void:
	queue = queue.filter(func(p): return players.has(p))
	if queue.is_empty() or players.size() < 2:
		if players.size() < 2:
			end_reason = EndReason.ABANDONED
		_enter(State.MATCH_SUMMARY)
		return
	performer = queue.pop_front()
	performed.append(performer)
	secret = library.pick(rng, config, used_secret_ids, last_category)
	if secret == null:
		end_reason = EndReason.ABANDONED
		_enter(State.MATCH_SUMMARY)
		return
	used_secret_ids.append(secret.id)
	last_category = secret.category
	modifier = GlassRoomModifier.roll(mod_rng, config.modifier_chance, config.modifiers)
	round_index += 1
	book = null
	_send(performer, "secret_assigned", {"round": round_index, "secret": secret.text})
	_enter(State.ROUND_SETUP)


func _round_in_progress() -> bool:
	return state in [State.ROUND_SETUP, State.TRANSIT_OUT, State.PREPARATION, State.PERFORMANCE, State.CLOSED]


func _observers() -> Array[int]:
	var out: Array[int] = []
	for p in players:
		if p != performer:
			out.append(p)
	return out


func _all_ready() -> bool:
	for p in players:
		if not ready.has(p):
			return false
	return not players.is_empty()


## The public round state: deliberately no field that depends on the secret (DESIGN.md 6.4) until REVEAL.
func _public_state() -> Dictionary:
	return {
		"state": state, "round": round_index, "performer": performer,
		"category": secret.category if secret != null else "",
		"difficulty": secret.difficulty if secret != null else 0,
		"modifier": modifier if secret != null else GlassRoomModifier.NONE,
		"time_left": time_left(),
	}


func _send(target: int, kind: String, data: Dictionary) -> void:
	if target == -1:
		return
	message.emit(target, kind, data)
