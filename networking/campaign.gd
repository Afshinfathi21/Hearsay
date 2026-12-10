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
		"body": "You are inside a building of rooms joined by doors. Find the EXIT.\n\nEvery door you pass costs points, and some rooms cost more points or lock you in for a while. Rooms with a mini-game give a reward item if you win.\n\nNot every route is affordable, so plan your way with the floor plan.\n\nYou finish the level when you reach the exit. The level ends when every player has finished. Points you have left carry on.",
	},
}

var active := false
var points := START_POINTS          # this machine's own carried points
var order: Array[String] = []       # host only
var index := 0                      # host only
var all_points: Dictionary = {}     # host only: peer_id -> points
var names: Dictionary = {}

var _done: Dictionary = {}          # host only: peer_id -> true
var _advancing := false
var _last_scene: Node
var _overlay: CanvasLayer
var _notice: Label


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_gone)
	SteamSession.session_closed.connect(_stop)


func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if scene != _last_scene:
		_last_scene = scene
		if active and scene != null and LEVEL_INFO.has(scene.scene_file_path):
			_hang_board(scene)


# ------------------------------------------------------------------ starting

## Host only: choose the level order. `first` is the level picked in the lobby.
func host_begin(first: String) -> void:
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


## Everybody (host included) when the game starts.
func join() -> void:
	active = true
	points = START_POINTS


func points_of(peer_id: int) -> int:
	return int(all_points.get(peer_id, START_POINTS))


func _stop() -> void:
	active = false
	_advancing = false


# ------------------------------------------------------------------ level finished

## A level calls this when THIS player is finished with it.
## `final_points`: what they have left (or earned). `eliminated`: they were knocked out.
func report_done(final_points: int, eliminated: bool) -> void:
	if not active:
		return
	points = REVIVE_POINTS if eliminated else maxi(final_points, 0)
	if multiplayer.is_server():
		_mark_done(1, points)
	else:
		_h_done.rpc_id(1, points)


@rpc("any_peer", "reliable")
func _h_done(pts: int) -> void:
	if multiplayer.is_server():
		_mark_done(multiplayer.get_remote_sender_id(), pts)


func _mark_done(peer: int, pts: int) -> void:
	all_points[peer] = pts
	_done[peer] = true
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
	var next_name := _peek_next_name(everyone.size())
	_c_notice.rpc("EVERYONE IS DONE.\n%s" % ("NEXT: " + next_name if next_name != "" else "FINAL RESULTS COMING UP"))
	await get_tree().create_timer(NEXT_LEVEL_DELAY).timeout
	_advance(everyone.size())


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
	_c_goto.rpc(order[i], randi())


@rpc("authority", "call_local", "reliable")
func _c_goto(path: String, seed_value: int) -> void:
	SteamLobby.level_seed = seed_value   # a fresh Exit Room building for every visit
	_clear_overlay()
	get_tree().change_scene_to_file(path)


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


# ------------------------------------------------------------------ rules screen

## Shows the overall rules and waits until the player presses the button.
func show_rules() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.05, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 120.0
	box.offset_right = -120.0
	box.offset_top = 60.0
	box.offset_bottom = -60.0
	box.add_theme_constant_override("separation", 24)
	layer.add_child(box)

	var title := Label.new()
	title.text = "HOW THE GAME WORKS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	box.add_child(title)

	var body := RichTextLabel.new()
	body.text = RULES_TEXT
	body.fit_content = false
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", 26)
	box.add_child(body)

	var button := Button.new()
	button.text = "I UNDERSTAND - START"
	button.custom_minimum_size = Vector2(0, 60)
	box.add_child(button)

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await button.pressed
	layer.queue_free()


# ------------------------------------------------------------------ level board

func _hang_board(scene: Node) -> void:
	await get_tree().create_timer(2.0).timeout   # the level (and the Exit Room building) must exist first
	if get_tree().current_scene != scene or not is_instance_valid(scene):
		return
	var info: Dictionary = LEVEL_INFO[scene.scene_file_path]
	var board := LevelDescriber.new()
	board.name = "LevelBoard"
	scene.add_child(board)
	board.build(scene, info["title"], info["body"])
