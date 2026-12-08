class_name GuessMatcher
extends RefCounted
## Free-text guess matching (DESIGN.md 8.1, decision D5): normalising, accepted phrases with a small typo tolerance,
## and concept groups for situations and scenarios. Pure functions; the host is the only caller.

const ACCENTS := {
	"à": "a", "á": "a", "â": "a", "ã": "a", "ä": "a", "å": "a", "æ": "ae", "ç": "c",
	"è": "e", "é": "e", "ê": "e", "ë": "e", "ì": "i", "í": "i", "î": "i", "ï": "i",
	"ñ": "n", "ò": "o", "ó": "o", "ô": "o", "õ": "o", "ö": "o", "ø": "o", "œ": "oe",
	"ù": "u", "ú": "u", "û": "u", "ü": "u", "ý": "y", "ÿ": "y", "ß": "ss",
}
## Words ignored on both sides ("it's a hammer" == "hammer").
const FILLER: Array[String] = ["a", "an", "the", "is", "its", "it", "s", "of", "to", "my", "his", "her", "their"]
## A guess may hold at most this many words more than the answer it is matched against (blocks list-spamming).
const EXTRA_WORDS_ALLOWED := 3


## Lower case, accents removed, punctuation to spaces, filler words dropped, single spaces.
static func normalize(s: String) -> String:
	return " ".join(tokens(s))


static func tokens(s: String) -> PackedStringArray:
	var low := s.to_lower()
	var clean := ""
	for ch in low:
		if ACCENTS.has(ch):
			clean += ACCENTS[ch]
		elif (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			clean += ch
		elif ch == "'" or ch == "’":
			pass   # "it's" -> "its", "don't" -> "dont"
		else:
			clean += " "
	var out := PackedStringArray()
	for w in clean.split(" ", false):
		if not FILLER.has(w):
			out.append(stem(w))
	return out


## Letters and digits only, accents removed: "Steering-Wheel" -> "steeringwheel".
static func compact(s: String) -> String:
	var out := ""
	for ch in s.to_lower():
		if ACCENTS.has(ch):
			out += ACCENTS[ch]
		elif (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out


## Very small English stemmer: enough to accept plurals and -ing/-ed forms ("dogs" == "dog", "running" == "run").
static func stem(w: String) -> String:
	if w.length() <= 3:
		return w
	if w.ends_with("ies") and w.length() > 4:
		return w.substr(0, w.length() - 3) + "y"
	if w.ends_with("ing") and w.length() > 5:
		w = w.substr(0, w.length() - 3)
		if w.length() > 2 and w[w.length() - 1] == w[w.length() - 2]:
			w = w.substr(0, w.length() - 1)   # running -> run
		return w
	if w.ends_with("ed") and w.length() > 4:
		w = w.substr(0, w.length() - 2)
		if w.length() > 2 and w[w.length() - 1] == w[w.length() - 2]:
			w = w.substr(0, w.length() - 1)
		return w
	if w.ends_with("es") and (w.ends_with("ches") or w.ends_with("shes") or w.ends_with("xes") or w.ends_with("sses")):
		return w.substr(0, w.length() - 2)
	if w.ends_with("s") and not w.ends_with("ss") and not w.ends_with("us"):
		return w.substr(0, w.length() - 1)
	return w


## Allowed typos for a word or phrase of this length: none up to 3 letters, 1 up to 7, 2 above.
static func tolerance(length: int) -> int:
	if length <= 3:
		return 0
	if length <= 7:
		return 1
	return 2


static func edit_distance(a: String, b: String) -> int:
	var n := a.length()
	var m := b.length()
	if n == 0:
		return m
	if m == 0:
		return n
	var prev := PackedInt32Array()
	prev.resize(m + 1)
	for j in m + 1:
		prev[j] = j
	for i in range(1, n + 1):
		var cur := PackedInt32Array()
		cur.resize(m + 1)
		cur[0] = i
		for j in range(1, m + 1):
			var cost := 0 if a[i - 1] == b[j - 1] else 1
			cur[j] = mini(mini(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + cost)
		prev = cur
	return prev[m]


static func words_close(a: String, b: String) -> bool:
	if a == b:
		return true
	return edit_distance(a, b) <= tolerance(mini(a.length(), b.length()))


## True when `phrase` (already tokenised) appears in `guess` as consecutive words, each within typo tolerance.
static func contains_phrase(guess: PackedStringArray, phrase: PackedStringArray) -> bool:
	if phrase.is_empty() or phrase.size() > guess.size():
		return false
	for start in guess.size() - phrase.size() + 1:
		var ok := true
		for k in phrase.size():
			if not words_close(guess[start + k], phrase[k]):
				ok = false
				break
		if ok:
			return true
	# also accept the phrase typed without spaces ("icecream" for "ice cream")
	var joined := "".join(phrase)
	for w in guess:
		if phrase.size() > 1 and words_close(w, joined):
			return true
	return false


## Does this guess match the secret?
static func matches(guess: String, secret: GlassSecret) -> bool:
	var g := tokens(guess)
	if g.is_empty():
		return false
	for a in secret.answers:
		var at := tokens(a)
		if at.is_empty() or g.size() > at.size() + EXTRA_WORDS_ALLOWED:
			continue
		if contains_phrase(g, at):
			return true
		var ca := compact(a)
		if (at.size() > 1 or g.size() > 1) and ca.length() >= 4 and words_close(compact(guess), ca):
			return true   # spacing differences such as steeringwheel
	if not secret.groups.is_empty():
		var hit := 0
		for group in secret.groups:
			for alt in group:
				if contains_phrase(g, tokens(alt)):
					hit += 1
					break
		if hit >= secret.groups_required:
			return true
	return false
