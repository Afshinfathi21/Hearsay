extends SceneTree
## Milestone M8 acceptance (DESIGN.md 6.4 and 14): the secret reaches the performer and nobody else until the reveal.
##
## The match emits every message through one signal, and the network layer sends exactly those messages to exactly their
## targets. So what an observer's client can ever receive is: every message addressed to ALL plus every message addressed
## to that observer. This test records them over many full matches (several seeds, every guess mode and ticker setting,
## a modifier in every round) and looks in all of them, field by field, for the secret's text, id and accepted answers.
## It also checks that the network script only has the three RPCs it is meant to have.
## Run with: godot --headless --path . --script res://tests/glass_room_secrecy_test.gd

const S := GlassRoomMatch.State
const REVEAL_KINDS := ["reveal", "scores", "match_summary"]
const FORBIDDEN_KEYS := ["secret", "secret_id", "answer", "answers", "text", "length", "letters", "hash", "id", "groups"]

var passed := 0
var failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var lib := GlassSecretLibrary.load_default()
	var configs := {
		"default": func(c: GlassRoomConfig) -> void: pass,
		"team guesses": func(c: GlassRoomConfig) -> void: c.guess_mode = GlassRoomConfig.GuessMode.TEAM,
		"ticker off": func(c: GlassRoomConfig) -> void: c.performer_feedback = GlassRoomConfig.PerformerFeedback.NONE,
		"ticker count only": func(c: GlassRoomConfig) -> void: c.performer_feedback = GlassRoomConfig.PerformerFeedback.COUNT_ONLY,
		"no early end": func(c: GlassRoomConfig) -> void: c.early_end = GlassRoomConfig.EarlyEnd.OFF,
		"performer confirm": func(c: GlassRoomConfig) -> void: c.allow_performer_confirm = true,
	}
	for name in configs:
		var leaks := 0
		var rounds := 0
		var routing_bad := 0
		for seed_value in range(1, 9):
			var cfg := (load("res://Levels/Glass Room/Data/glass_room_config.tres") as GlassRoomConfig).duplicate() as GlassRoomConfig
			cfg.modifier_chance = 1.0
			configs[name].call(cfg)
			var res := _play(cfg, lib, seed_value, 4)
			rounds += res.rounds
			leaks += res.leaks.size()
			routing_bad += res.routing_bad.size()
			if not res.leaks.is_empty():
				print("    leak: ", res.leaks.slice(0, 3))
			if not res.routing_bad.is_empty():
				print("    routing: ", res.routing_bad.slice(0, 3))
		_check(rounds >= 8 * 4 and leaks == 0, "%s: %d rounds in 8 matches, nothing secret in any message an observer can receive (%d leaks)" % [name, rounds, leaks])
		_check(routing_bad == 0, "%s: private messages go only to the person they are for (%d wrong)" % [name, routing_bad])
	var two := _play((load("res://Levels/Glass Room/Data/glass_room_config.tres") as GlassRoomConfig).duplicate(), lib, 3, 2)
	_check(two.rounds == 2 and two.leaks.is_empty(), "two players: the one observer learns nothing before the reveal")
	_test_network_script()
	print("\nglass_room_secrecy_test: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


## Plays a whole match with bots and returns what was leaked.
func _play(cfg: GlassRoomConfig, lib: GlassSecretLibrary, seed_value: int, players: int) -> Dictionary:
	var ids: Array[int] = []
	for i in players:
		ids.append(i + 1)
	var m := GlassRoomMatch.new(cfg, lib, ids, seed_value)
	var log: Array = []
	m.message.connect(func(t, k, d): log.append([t, k, d.duplicate(true), m.round_index]))
	for p in ids:
		m.set_ready(p)
	var bots := []
	for p in ids:
		bots.append(GlassRoomBot.new(p, 0.35, seed_value))
	var t := 0.0
	while m.state != S.MATCH_SUMMARY and t < 4000.0:
		for b in bots:
			b.update(m)
		m.advance(0.1)
		t += 0.1

	var result := {"rounds": m.round_index, "leaks": [], "routing_bad": []}
	var performer_of := {}       # round -> performer
	var secret_of := {}          # round -> GlassSecret
	var revealed := {}           # round -> true once the reveal message went out
	for e in log:
		if e[1] == "secret_assigned":
			performer_of[e[3]] = e[0]
			secret_of[e[3]] = lib.secrets.filter(func(s: GlassSecret) -> bool: return s.text == e[2]["secret"])[0]
	for e in log:
		var target: int = e[0]
		var kind: String = e[1]
		var data: Dictionary = e[2]
		var round: int = e[3]
		if kind == "reveal":
			revealed[round] = true
		# who is this message for? ALL, or one peer
		match kind:
			"secret_assigned", "guess_ticker", "idle_nudge":
				if target != performer_of.get(round, -2):
					result.routing_bad.append("%s went to %d, performer is %s" % [kind, target, performer_of.get(round)])
			"guess_result":
				if target == GlassRoomMatch.ALL or target == performer_of.get(round, -2) and data.get("left", 0) != 0:
					result.routing_bad.append("guess_result went to %d" % target)
				if data.keys() != ["result", "left"]:
					result.routing_bad.append("guess_result has fields %s" % [data.keys()])
		var reaches_observer: bool = target == GlassRoomMatch.ALL or target != int(performer_of.get(round, -2))
		if kind == "secret_assigned" or not reaches_observer or revealed.has(round) or kind in REVEAL_KINDS or not secret_of.has(round):
			continue
		var secret: GlassSecret = secret_of[round]
		for key in data:
			if str(key) in FORBIDDEN_KEYS and not (kind == "round_state" and key == "id"):
				result.leaks.append("%s has the field '%s'" % [kind, key])
		if _mentions(data, secret):
			result.leaks.append("%s to %d, round %d, secret '%s'" % [kind, target, round, secret.text])
	return result


## Does any string or number in this message contain the secret, its id or any accepted answer?
func _mentions(value: Variant, secret: GlassSecret) -> bool:
	if value is Dictionary:
		for k in value:
			if _mentions(k, secret) or _mentions(value[k], secret):
				return true
		return false
	if value is Array:
		return value.any(func(v): return _mentions(v, secret))
	if not value is String and not value is StringName:
		return false
	var text := str(value)
	if text.to_lower().contains(secret.id.to_lower()):
		return true
	var plain := GuessMatcher.normalize(text)
	for answer in secret.answers:
		var a := GuessMatcher.normalize(answer)
		if a.length() >= 3 and (" " + plain + " ").contains(" " + a + " "):
			return true
	return false


func _test_network_script() -> void:
	var src := FileAccess.get_file_as_string("res://Levels/Glass Room/Scripts/glass_room_net.gd")
	var rx := RegEx.new()
	rx.compile("(\\w+)\\.rpc(?:_id)?\\(")
	var calls := {}
	for m in rx.search_all(src):
		calls[m.get_string(1)] = true
	var names := calls.keys()
	names.sort()
	_check(names == ["_c_msg", "_h_guess", "_pose"], "the network script makes exactly three kinds of RPC call %s" % [names])
	_check(src.contains("@rpc(\"authority\", \"call_local\", \"reliable\")\nfunc _c_msg"), "only the host can send the public/private messages (authority RPC)")
	_check(src.contains("if sender != performer:\n\t\treturn"), "a pose is only accepted from the current performer")
	_check(src.contains("target == 1:\n\t\t_handle(kind, data)") and src.contains("_c_msg.rpc_id(target, kind, data)"), "a private message is sent to one peer with rpc_id, never broadcast")
	var secret_writes := 0
	for line in src.split("\n"):
		if line.strip_edges().begins_with("secret_text =") or line.strip_edges().begins_with("secret_text :="):
			secret_writes += 1
	_check(secret_writes == 2, "the client stores the secret in exactly one place and clears it in one (%d writes)" % secret_writes)


func _check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", what)
	else:
		failed += 1
		print("  FAIL ", what)
