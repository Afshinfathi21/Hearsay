class_name GlassRoomScoring
extends RefCounted
## The recommended hybrid (DESIGN.md section 9). Observers: first correct +10, each later correct +5. Performer: +4 per
## solver plus up to +4 for how quickly the first solver got it. Wrong guesses cost `wrong_guess_penalty` (0).
## Nobody solves: nobody scores. Pure function; numbers come from GlassRoomConfig.


## Points for one round. `round_start` is the host time the performance began.
static func score_round(config: GlassRoomConfig, book: GuessBook, performer: int, round_start: float) -> Dictionary:
	var pts := {}
	if book.is_team():
		if not book.solvers.is_empty():
			for p in book.observers:
				pts[p] = config.first_correct_points   # team mode: the shared answer counts for every observer
	else:
		for i in book.solvers.size():
			var p: int = book.solvers[i]
			pts[p] = int(pts.get(p, 0)) + (config.first_correct_points if i == 0 else config.later_correct_points)
	if config.wrong_guess_penalty != 0:
		for e in book.entries:
			if not e.correct:
				pts[e.peer] = int(pts.get(e.peer, 0)) - config.wrong_guess_penalty
	if not book.solvers.is_empty():
		var solved_count := book.solvers.size()
		if book.is_team():
			solved_count = book.observers.size()   # one team answer solves it for every observer
		var first_t: float = book.solve_times[book.solvers[0]] - round_start
		var frac := clampf(1.0 - first_t / maxf(config.performance_time, 0.001), 0.0, 1.0)
		pts[performer] = int(pts.get(performer, 0)) + config.performer_points_per_solver * solved_count + int(round(config.performer_speed_bonus_max * frac))
	return pts
