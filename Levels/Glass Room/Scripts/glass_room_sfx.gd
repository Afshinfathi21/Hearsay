class_name GlassRoomSfx
extends Sfx
## The Glass Room's sounds, synthesised like the Balance Scale's (no audio files in the project; replace with real
## samples later by changing `_stream`). Unknown names fall through to the shared `Sfx` set.
##
##   tick / tick_hurry   last 10 s of a performance (hurry: last 3 s), and the 3 s before it starts
##   go                  the performance starts
##   round               a new round is announced
##   correct / wrong     your own guess        reject: the guess was not accepted (closed, no guesses left, ...)
##   solved              somebody else got it   lock: guessing closes soon   nudge: the performer is standing still
##   reveal / score      the answer / the points   cancel: round cancelled   win: match over

const EFFECTS: Array[String] = ["tick", "tick_hurry", "go", "round", "correct", "wrong", "reject", "solved", "lock", "nudge", "reveal", "score", "cancel", "win"]


func _stream(effect: String) -> AudioStreamWAV:
	if _cache.has(effect):
		return _cache[effect]
	var notes: Array = []
	match effect:
		"tick":       notes = [[900.0, 0.03, 0.30, "square", 1.0]]
		"tick_hurry": notes = [[1300.0, 0.05, 0.45, "square", 1.0]]
		"go":         notes = [[523.0, 0.08, 0.5, "sine", 1.0], [784.0, 0.20, 0.5, "sine", 1.0]]
		"round":      notes = [[392.0, 0.10, 0.5, "sine", 1.0], [494.0, 0.10, 0.5, "sine", 1.0], [587.0, 0.20, 0.5, "sine", 1.0]]
		"correct":    notes = [[784.0, 0.08, 0.55, "sine", 1.0], [1175.0, 0.24, 0.55, "sine", 1.0]]
		"wrong":      notes = [[247.0, 0.16, 0.5, "square", 0.8]]
		"reject":     notes = [[330.0, 0.05, 0.35, "square", 1.0], [330.0, 0.05, 0.35, "square", 1.0]]
		"solved":     notes = [[660.0, 0.06, 0.4, "sine", 1.0], [880.0, 0.12, 0.4, "sine", 1.0]]
		"lock":       notes = [[880.0, 0.06, 0.5, "sine", 1.0], [1320.0, 0.10, 0.5, "sine", 1.0]]
		"nudge":      notes = [[440.0, 0.10, 0.45, "sine", 1.0], [440.0, 0.10, 0.45, "sine", 1.0]]
		"reveal":     notes = [[196.0, 0.40, 0.6, "sine", 1.0], [294.0, 0.40, 0.45, "sine", 1.0], [392.0, 0.50, 0.4, "sine", 1.0]]
		"score":      notes = [[523.0, 0.07, 0.45, "sine", 1.0], [659.0, 0.07, 0.45, "sine", 1.0], [784.0, 0.14, 0.45, "sine", 1.0]]
		"cancel":     notes = [[392.0, 0.15, 0.45, "saw", 0.7], [262.0, 0.30, 0.45, "saw", 0.7]]
		"win":        notes = [[523.0, 0.10, 0.5, "sine", 1.0], [659.0, 0.10, 0.5, "sine", 1.0], [784.0, 0.10, 0.5, "sine", 1.0], [1046.0, 0.40, 0.5, "sine", 1.0]]
		_:
			return super._stream(effect)
	var wav := _synth(notes)
	_cache[effect] = wav
	return wav
