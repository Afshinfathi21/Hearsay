extends Node
## The whole game, start to finish: 3 levels in a random order, one shared points budget.
##
##  * Everybody starts with START_POINTS. Points are money: they carry from level to level.
##  * The host picks the level order (the lobby's choice first, then the others shuffled).
##  * Every level calls Campaign.report_done(points, eliminated) when THIS player is finished with it.
##    When every player is done the host waits a few seconds and sends everybody to the next level.
##  * An eliminated player restarts the next level with REVIVE_POINTS, so nobody has to leave.
##  * After the last level the final ranking is shown.
## Also here: the overall-rules screen shown before the game starts, and the framed
## level describer that is hung in each level (see Gameplay/level_describer.gd).
## Levels opened directly from the editor (Campaign.active == false) behave exactly as before.

signal rules_closed

const START_POINTS := 100
const REVIVE_POINTS := 10
const GLASS_ROOM_POINT_VALUE := 2     # Glass Room score x this = points gained
const NEXT_LEVEL_DELAY := 6.0
## Winning a level pays a bonus (points, so it carries on like all other points).
const WIN_BONUS := {
	"res://Levels/Balance Scale/auction_chamber.tscn": 40,   # last player standing
	"res://Levels/Glass Room/Scenes/glass_room.tscn": 30,    # highest score (ties share it)
	"res://Levels/The Exit Room/BaseLevel.tscn": 30,         # first player to reach the exit
}

const BALANCE_SCALE := "res://Levels/Balance Scale/auction_chamber.tscn"
const GLASS_ROOM := "res://Levels/Glass Room/Scenes/glass_room.tscn"
const EXIT_ROOM := "res://Levels/The Exit Room/BaseLevel.tscn"
const ALL_LEVELS: Array[String] = [BALANCE_SCALE, GLASS_ROOM, EXIT_ROOM]
const LEVEL_NAMES := {
	BALANCE_SCALE: "THE BALANCE SCALE",
	GLASS_ROOM: "THE GLASS ROOM",
	EXIT_ROOM: "THE EXIT ROOM",
}

const RULES_TEXT := """You and every other player start with 100 POINTS. Points are your money for the whole game.

You will play all 3 levels, in a random order: THE BALANCE SCALE, THE GLASS ROOM and THE EXIT ROOM.

Points carry over from one level to the next. What you spend or lose stays spent, and what you earn stays yours.

A level ends when every player has finished it. The next level then starts by itself.

If you are eliminated in a level, you are not out of the game: you start the next level with only 10 points.

After the last level, the player with the most points wins.

Every level has a framed board on the wall that explains it and shows the floor plan. Read it first!"""

const LEVEL_INFO := {
	BALANCE_SCALE: {
		"title": "THE BALANCE SCALE",
		"body": "Every round all players secretly bid points on the screen at their seat.\n\nThe HIGHEST UNIQUE bid wins the round and pays that bid. Everyone else pays the round's penalty, which grows each round, and their acid pot fills by the gap between the winning bid and their own bid.\n\nIf two players tie for the highest bid, nobody wins and everybody pays the penalty.\n\nYou are eliminated when your points drop below zero or your acid pot overflows. The points you keep carry on to the next level.",
	},
	GLASS_ROOM: {
		"title": "THE GLASS ROOM",
		"body": "One player at a time is the PERFORMER. They see a secret and walk into the glass room, where they must act it out with gestures. No talking, no writing.\n\nEveryone else watches through the glass and types guesses: press ENTER to type, ENTER again to send. You only get a few guesses each round.\n\nCorrect guesses score points, and the performer scores for every observer who solves it. Everybody takes a turn as performer.\n\nYour score is turned into points that carry on to the next level. Needs at least 2 players.",
	},
	EXIT_ROOM: {
		"title": "THE EXIT ROOM",
		"layout": "map",   # the board in the level is the building footprint with almost no text
		"rules": "You are inside a building of rooms joined by doors. Find the EXIT.\n\nEvery door you pass costs points, and the price is different for every door. Some rooms cost extra points or lock you in for a while. Rooms with a mini-game give a reward item if you win.\n\nNot every route is affordable, so plan your way with the map in the start room.\n\nYou finish the level when you reach the exit. The level ends when every player has finished. Points you have left carry on.",
		"body": "",   # the wall board is only the building's footprint; the explanation is the tutorial
	},
}

## The quick tutorial shown after "CLICK TO START", one step per click (it can be skipped).
const TUTORIAL := {
	"res://Levels/Balance Scale/auction_chamber.tscn": [
		{"title": "YOUR SEAT", "text": "You are seated at your own table automatically. Look around with the mouse.\n\nYour POINTS are private. The pot in front of you shows your ACID: it fills when you lose a round, and if it overflows you are out."},
		{"title": "BID IN SECRET", "text": "When a round starts the bid panel opens.\n\nType an amount with the number keys, or use UP / DOWN (10 at a time) and LEFT / RIGHT (1 at a time).\nM bids all your points, Z bids 0.\nPress ENTER to lock your bid in."},
		{"title": "WHO WINS THE ROUND", "text": "The highest bid that nobody else matched wins and pays that bid.\n\nEveryone else pays the round's penalty and gains acid. If two players tie for the highest bid, nobody wins and everybody pays."},
		{"title": "WINNING THE LEVEL", "text": "You are out when your points go below zero or your acid overflows.\n\nThe last player standing wins the level and earns a BONUS of 40 points."},
	],
	"res://Levels/Glass Room/Scenes/glass_room.tscn": [
		{"title": "ONE PERFORMER AT A TIME", "text": "Each round one player is the PERFORMER. They get a secret and walk into the glass room. Everyone else watches through the glass."},
		{"title": "PERFORMER: ACT IT OUT", "text": "No talking, no writing.\n\nHold the LEFT or RIGHT mouse button and move the mouse to move that hand.\nF fist, G open hand, X point, Y thumbs up, 1 to 5 fingers.\nC crouch, Z kneel, F5 resets your pose."},
		{"title": "OBSERVERS: GUESS", "text": "Press ENTER, type your guess, press ENTER again to send it. ESC cancels.\n\nYou only get a few guesses each round, so think before you type."},
		{"title": "SCORING", "text": "A correct guess scores points, and the performer scores for every observer who solves it. Everybody takes a turn.\n\nThe player with the highest score wins the level and earns a BONUS of 30 points."},
	],
	"res://Levels/The Exit Room/BaseLevel.tscn": [
		{"title": "MOVE", "text": "WASD to walk, SPACE to jump, the mouse to look around. V changes the camera."},
		{"title": "DOORS COST POINTS", "text": "Walk up to a door and press E to pay and open it. Every door has its own price, shown on the door.\n\nPress E again to cancel; the price is not refunded."},
		{"title": "ROOMS", "text": "Some rooms take extra points from you or lock you in for a while. Rooms with a mini-game give a reward item if you win."},
		{"title": "FIND THE EXIT", "text": "The board in the start room shows the shape of the building and the room names. Reach the exit before your points run out.\n\nThe FIRST player to reach the exit wins the level and earns a BONUS of 30 points."},
	],
}

var active := false
var points := START_POINTS          # this machine's own carried points
var order: Array[String] = []       # host only
var index := 0                      # host only
var all_points: Dictionary = {}     # host only: peer_id -> points
var names: Dictionary = {}

var _done: Dictionary = {}          # host only: peer_id -> true
var _winners_in_order: Array[int] = []   # host only: players who reported `won`, first to last
var _advancing := false
var _last_scene: Node
var _overlay: CanvasLayer
var _notice: Label


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	SteamSession.session_closed.connect(_stop)
	NetPlayers.players_ready.connect(_on_players_ready)


func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if scene != _last_scene:
		_last_scene = scene
		# Only the Exit Room keeps a wall board (the building footprint). The other levels teach with the tutorial.
		if active and scene != null and LEVEL_INFO.has(scene.scene_file_path) \
				and LEVEL_INFO[scene.scene_file_path].get("layout", "") == "map":
			_hang_board(scene)
	if _intro_state != Intro.NONE:
		# The player script grabs the mouse when a level loads; the screen needs it free to be clicked,
		# and nobody should walk around behind it.
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var p := get_tree().get_first_node_in_group("player")
		if p != null:
			p.set("input_blocked", true)
	if _intro_state == Intro.LOADING:
		_check_intro_ready(scene)


# ------------------------------------------------------------------ starting

## Host only: choose the level order. `first` is the level picked in the lobby.
## The Glass Room needs a performer and an observer: with fewer than 2 players another level goes first.
## Returns the level that really starts.
func host_begin(first: String, player_count := 2) -> String:
	if first == GLASS_ROOM and player_count < 2:
		first = BALANCE_SCALE
	var rest: Array[String] = []
	for l in ALL_LEVELS:
		if l != first:
			rest.append(l)
	rest.shuffle()
	order = [first]
	order.append_array(rest)
	index = 0
	all_points.clear()
	_done.clear()
	_advancing = false
	return first


## Everybody (host included) when the game starts.
func join() -> void:
	active = true
	points = START_POINTS
	level_number = 1
	level_serial = 0


func points_of(peer_id: int) -> int:
	return int(all_points.get(peer_id, START_POINTS))


func _stop() -> void:
	active = false
	_advancing = false


# ------------------------------------------------------------------ level finished

## A level calls this when THIS player is finished with it.
## `final_points`: what they have left (or earned). `eliminated`: they were knocked out.
## `won`: this player won the level (Balance Scale: last standing; Glass Room: top score; Exit Room: reached the exit).
func report_done(final_points: int, eliminated: bool, won := false) -> void:
	if not active:
		return
	points = REVIVE_POINTS if eliminated else maxi(final_points, 0)
	if multiplayer.is_server():
		_mark_done(1, points, won and not eliminated)
	else:
		_h_done.rpc_id(1, points, won and not eliminated)


@rpc("any_peer", "reliable")
func _h_done(pts: int, won: bool) -> void:
	if multiplayer.is_server():
		_mark_done(multiplayer.get_remote_sender_id(), pts, won)


func _mark_done(peer: int, pts: int, won: bool) -> void:
	all_points[peer] = pts
	_done[peer] = true
	if won and not _winners_in_order.has(peer):
		_winners_in_order.append(peer)   # arrival order: the Exit Room pays only the first
	_check_all_done()


func _on_peer_gone(peer: int) -> void:
	if multiplayer.is_server() and active:
		_done.erase(peer)
		all_points.erase(peer)
		_check_all_done()


func _check_all_done() -> void:
	if _advancing or not multiplayer.is_server():
		return
	var everyone: Array[int] = [1]
	for p in multiplayer.get_peers():
		everyone.append(p)
	for id in everyone:
		if not _done.has(id):
			return
	_advancing = true
	var reward_text := _pay_winners()
	var next_name := _peek_next_name(everyone.size())
	_c_notice.rpc("EVERYONE IS DONE.\n%s%s" % [reward_text, "NEXT: " + next_name if next_name != "" else "FINAL RESULTS COMING UP"])
	await get_tree().create_timer(NEXT_LEVEL_DELAY).timeout
	_advance(everyone.size())


## Pays the level's win bonus (host). Returns the text for the screen.
func _pay_winners() -> String:
	var path := order[index] if index < order.size() else ""
	var bonus := int(WIN_BONUS.get(path, 0))
	var winners: Array[int] = []
	if path == EXIT_ROOM:
		if not _winners_in_order.is_empty():
			winners.append(_winners_in_order[0])   # only the first to the exit
	else:
		winners = _winners_in_order.duplicate()
	_winners_in_order.clear()
	if winners.is_empty() or bonus <= 0:
		return ""
	var who: Array[String] = []
	for w in winners:
		all_points[w] = int(all_points.get(w, 0)) + bonus
		who.append(str(NetPlayers.names.get(w, "PLAYER")).to_upper())
	_c_award.rpc(winners, bonus)
	return "WINNER: %s   +%d POINTS\n" % [" & ".join(who), bonus]


@rpc("authority", "call_local", "reliable")
func _c_award(winners: Array, bonus: int) -> void:
	if winners.has(multiplayer.get_unique_id()):
		points += bonus


func _next_index(player_count: int) -> int:
	var i := index + 1
	while i < order.size():
		if order[i] == GLASS_ROOM and player_count < 2:
			i += 1   # the Glass Room needs a performer and at least one observer
			continue
		return i
	return -1


func _peek_next_name(player_count: int) -> String:
	var i := _next_index(player_count)
	return String(LEVEL_NAMES[order[i]]) if i >= 0 else ""


func _advance(player_count: int) -> void:
	var i := _next_index(player_count)
	_done.clear()
	_advancing = false
	if i < 0:
		_c_end.rpc(all_points)
		return
	index = i
	_c_goto.rpc(order[i], randi(), index + 1)


@rpc("authority", "call_local", "reliable")
func _c_goto(path: String, seed_value: int, number: int) -> void:
	SteamLobby.level_seed = seed_value   # a fresh Exit Room building for every visit
	level_number = number
	_clear_overlay()
	open_intro(path, false)
	load_level(path)


@rpc("authority", "call_local", "reliable")
func _c_notice(text: String) -> void:
	_clear_overlay()
	_overlay = CanvasLayer.new()
	_overlay.layer = 90
	add_child(_overlay)
	_notice = Label.new()
	_notice.text = text
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE)
	_notice.anchor_left = 0.0
	_notice.anchor_right = 1.0
	_notice.offset_top = 90.0
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_theme_font_size_override("font_size", 28)
	_notice.add_theme_color_override("font_outline_color", Color.BLACK)
	_notice.add_theme_constant_override("outline_size", 10)
	_overlay.add_child(_notice)


@rpc("authority", "call_local", "reliable")
func _c_end(final_points: Dictionary) -> void:
	_clear_overlay()
	_overlay = CanvasLayer.new()
	_overlay.layer = 95
	add_child(_overlay)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.88)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(bg)

	var ids: Array = final_points.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return int(final_points[a]) > int(final_points[b]))
	var text := "GAME COMPLETE\n\n"
	for n in ids.size():
		var id: int = ids[n]
		var who := str(NetPlayers.names.get(id, "PLAYER")).to_upper()
		text += "%d.  %s    %d POINTS%s\n" % [n + 1, who, int(final_points[id]), "     WINNER" if n == 0 else ""]
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.add_theme_font_size_override("font_size", 36)
	_overlay.add_child(label)

	var button := Button.new()
	button.text = "BACK TO MENU"
	button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	button.offset_top = -120.0
	button.pressed.connect(_back_to_menu)
	_overlay.add_child(button)

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var p := NetPlayers.local_player()
	if p != null:
		p.input_blocked = true


func _back_to_menu() -> void:
	_clear_overlay()
	if LocalLobby.active:
		LocalLobby.leave()
	if SteamLobby.in_lobby:
		SteamLobby.leave()
	SteamSession.close()
	active = false
	get_tree().change_scene_to_file("res://ui/menus/start_scene.tscn")


func _clear_overlay() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null


# ------------------------------------------------------------------ intro / loading screen
##
## ONE screen is used for "the rules" and for "loading": it opens before a level starts, shows the
## rules (and the overall rules before the first level) with a picture while the level loads, then
## asks the player to click. Nobody is placed in the level until EVERY player has clicked.

const RULES_IMAGE := "res://ui/images/rules_cover.png"
const LEVEL_IMAGES := {
	BALANCE_SCALE: "res://ui/images/level_balance_scale.png",
	GLASS_ROOM: "res://ui/images/level_glass_room.png",
	EXIT_ROOM: "res://ui/images/level_exit_room.png",
}

enum Intro { NONE, LOADING, READY, TUTORIAL, CLICKED }

var level_number := 1                # 1-based position of the current level in the game
var level_serial := 0                # same on every machine; NetPlayers uses it to match "loaded" reports
var intro_blocking := false          # true until THIS player has clicked "start"
var _intro_state := Intro.NONE
var _intro_layer: CanvasLayer
var _intro_button: Button
var _intro_status: Label
var _intro_round_label: Label
var _intro_text: RichTextLabel
var _intro_skip: Button
var _tut_steps: Array = []
var _tut_index := 0
var _target_path := ""


## Opens the screen. `first`: also show the overall rules (the very first level of the game).
func open_intro(path: String, first: bool) -> void:
	_close_intro_now()
	level_serial += 1
	_target_path = path
	_intro_state = Intro.LOADING
	intro_blocking = true
	var info: Dictionary = LEVEL_INFO.get(path, {})

	_intro_layer = CanvasLayer.new()
	_intro_layer.layer = 100
	add_child(_intro_layer)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.05, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro_layer.add_child(bg)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 48.0
	row.offset_right = -48.0
	row.offset_top = 40.0
	row.offset_bottom = -40.0
	row.add_theme_constant_override("separation", 40)
	_intro_layer.add_child(row)

	var picture := TextureRect.new()
	var image_path: String = RULES_IMAGE if first else str(LEVEL_IMAGES.get(path, ""))
	if image_path != "" and ResourceLoader.exists(image_path):
		picture.texture = load(image_path)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picture.size_flags_stretch_ratio = 1.1
	row.add_child(picture)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)
	row.add_child(col)

	_intro_round_label = _intro_label("ROUND %d OF %d" % [level_number, ALL_LEVELS.size()], 22, Color(0.7, 0.78, 0.9))
	col.add_child(_intro_round_label)
	col.add_child(_intro_label(str(LEVEL_NAMES.get(path, "")), 44, Color(1.0, 0.82, 0.35)))
	col.add_child(_intro_label("YOUR POINTS: %d" % points, 24, Color(0.55, 0.95, 0.65)))

	var text := RichTextLabel.new()
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("normal_font_size", 22)
	text.add_theme_font_size_override("bold_font_size", 24)
	text.bbcode_enabled = true
	var body := ""
	if first:
		body += "[b]HOW THE GAME WORKS[/b]\n" + RULES_TEXT + "\n\n"
	body += "[b]THIS ROUND[/b]\n" + str(info.get("rules", info.get("body", "")))
	text.text = body
	_intro_text = text
	col.add_child(text)

	_intro_status = _intro_label("LOADING...", 22, Color(0.8, 0.85, 0.95))
	col.add_child(_intro_status)
	_intro_button = Button.new()
	_intro_button.text = "LOADING..."
	_intro_button.disabled = true
	_intro_button.custom_minimum_size = Vector2(0, 64)
	_intro_button.pressed.connect(_on_intro_clicked)
	col.add_child(_intro_button)
	_intro_skip = Button.new()
	_intro_skip.text = "SKIP TUTORIAL"
	_intro_skip.visible = false
	_intro_skip.pressed.connect(_finish_intro)
	col.add_child(_intro_skip)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _intro_label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func set_intro_status(text: String) -> void:
	if _intro_status != null:
		_intro_status.text = text


## Starts loading the level behind the open screen.
func load_level(path: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame   # let the screen draw first: loading blocks for a moment
	get_tree().change_scene_to_file(path)


func close_intro() -> void:
	_close_intro_now()


func _close_intro_now() -> void:
	if _intro_layer != null and is_instance_valid(_intro_layer):
		_intro_layer.queue_free()
	_intro_layer = null
	_intro_state = Intro.NONE
	intro_blocking = false


func _check_intro_ready(scene: Node) -> void:
	if _intro_state != Intro.LOADING or scene == null or scene.scene_file_path != _target_path:
		return
	if get_tree().get_first_node_in_group("player") == null:
		return
	_intro_state = Intro.READY
	_intro_status.text = "READY"
	_intro_button.text = "CLICK TO START"
	_intro_button.disabled = false


func _on_intro_clicked() -> void:
	match _intro_state:
		Intro.READY:
			_tut_steps = TUTORIAL.get(_target_path, [])
			if _tut_steps.is_empty():
				_finish_intro()
				return
			_intro_state = Intro.TUTORIAL
			_tut_index = 0
			_intro_skip.visible = true
			_intro_status.text = ""
			_show_tutorial_step()
		Intro.TUTORIAL:
			_tut_index += 1
			if _tut_index >= _tut_steps.size():
				_finish_intro()
			else:
				_show_tutorial_step()


func _show_tutorial_step() -> void:
	var step: Dictionary = _tut_steps[_tut_index]
	_intro_round_label.text = "QUICK TUTORIAL   %d / %d" % [_tut_index + 1, _tut_steps.size()]
	_intro_text.text = "[b]%s[/b]\n\n%s" % [step["title"], step["text"]]
	_intro_button.text = "START" if _tut_index == _tut_steps.size() - 1 else "NEXT"


func _finish_intro() -> void:
	if _intro_state != Intro.READY and _intro_state != Intro.TUTORIAL:
		return
	_intro_state = Intro.CLICKED
	intro_blocking = false    # NetPlayers now tells the host this player is ready
	_intro_skip.visible = false
	_intro_button.disabled = true
	_intro_button.text = "WAITING FOR THE OTHER PLAYERS..."
	_intro_status.text = ""


func _on_players_ready() -> void:
	if _intro_state == Intro.CLICKED:
		_close_intro_now()
		var p := get_tree().get_first_node_in_group("player")
		if p != null:
			p.set("input_blocked", false)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ------------------------------------------------------------------ level board

func _hang_board(scene: Node) -> void:
	await get_tree().create_timer(2.0).timeout   # the level (and the Exit Room building) must exist first
	if get_tree().current_scene != scene or not is_instance_valid(scene):
		return
	var info: Dictionary = LEVEL_INFO[scene.scene_file_path]
	var board := LevelDescriber.new()
	board.name = "LevelBoard"
	scene.add_child(board)
	board.build(scene, info["title"], info["body"], str(info.get("layout", "text")))
