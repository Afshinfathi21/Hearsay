class_name GlassRoomNet
extends Node
## Online Glass Room: runs on every machine as a child of the GlassRoomEnvironment (same path everywhere).
##
## HOST:   owns the GlassRoomMatch (M7), ticks it, and sends its `message` signal to the right people:
##         target ALL -> everybody, target <peer> -> only that peer (so only the performer gets the secret).
## CLIENT: shows what it is told, sends guesses to the host, and moves ITS OWN player between rooms.
## PERFORMER: gestures (GestureInput) drive the pose; the 17-byte pose is sent ~15 times a second and
##         every other machine applies it to that player's copy.
##
## UI is built in code: a status line, the performer's secret card, a guess box (press Enter to type),
## and a centre message for reveal / scores / summary.

const S := GlassRoomMatch.State
const POSE_INTERVAL := 1.0 / 15.0
const RESULT_TEXT := {
	GuessBook.Result.CORRECT: "CORRECT!",
	GuessBook.Result.WRONG: "WRONG",
	GuessBook.Result.REJECTED_CLOSED: "GUESSING IS CLOSED",
	GuessBook.Result.REJECTED_LIMIT: "NO GUESSES LEFT",
	GuessBook.Result.REJECTED_ALREADY_CORRECT: "YOU ALREADY GOT IT",
	GuessBook.Result.REJECTED_NOT_OBSERVER: "YOU CANNOT GUESS",
	GuessBook.Result.REJECTED_EMPTY: "TYPE A GUESS FIRST",
	GuessBook.Result.REJECTED_DUPLICATE: "ALREADY GUESSED THAT",
}

var env: GlassRoomEnvironment
var match_node: GlassRoomMatch       # host only

var state := -1
var performer := -1
var round_number := 0
var category := ""
var time_left := 0.0
var secret_text := ""                # only ever set on the performer's machine
var guesses_left := -1

var _stand_y := 1.0
var _gestures: GestureController
var _gesture_input: GestureInput
var _remote_gestures: Dictionary = {}
var _pose_timer := 0.0
var _last_sent := PackedByteArray()
var _typing := false

var _status: Label
var _card: Label
var _center: Label
var _feedback: Label
var _guess_row: HBoxContainer
var _guess_edit: LineEdit
var _back_button: Button


func _ready() -> void:
	name = "GlassRoomNet"
	env = get_parent() as GlassRoomEnvironment
	var mannequin := env.find_child("PerformerMannequin", false, false)
	if mannequin != null:
		mannequin.queue_free()   # a real performer takes its place
	_build_ui()
	NetPlayers.players_ready.connect(_on_players_ready, CONNECT_ONE_SHOT)


func _on_players_ready() -> void:
	var me := NetPlayers.local_player()
	if me != null:
		_stand_y = me.global_position.y
	if not multiplayer.is_server():
		return
	var ids: Array[int] = [1]
	for peer in multiplayer.get_peers():
		ids.append(peer)
	ids.sort()
	var cfg := (load("res://Levels/Glass Room/Data/glass_room_config.tres") as GlassRoomConfig).duplicate() as GlassRoomConfig
	match_node = GlassRoomMatch.new(cfg, GlassSecretLibrary.load_default(cfg), ids, randi())
	match_node.message.connect(_route)
	multiplayer.peer_disconnected.connect(func(id: int) -> void:
		if match_node != null:
			match_node.player_left(id))
	for id in ids:
		match_node.set_ready(id)   # everybody is already in the level


func _process(delta: float) -> void:
	if match_node != null:
		match_node.advance(delta)
	time_left = maxf(0.0, time_left - delta)
	_update_ui()
	if performer == multiplayer.get_unique_id() and _gesture_input != null and _gesture_input.enabled:
		_pose_timer += delta
		if _pose_timer >= POSE_INTERVAL:
			_pose_timer = 0.0
			_send_pose()


# ------------------------------------------------------------------ host: routing

func _route(target: int, kind: String, data: Dictionary) -> void:
	if target == GlassRoomMatch.ALL:
		_c_msg.rpc(kind, data)             # call_local: the host handles it too
	elif target == 1:
		_handle(kind, data)
	else:
		_c_msg.rpc_id(target, kind, data)


@rpc("authority", "call_local", "reliable")
func _c_msg(kind: String, data: Dictionary) -> void:
	_handle(kind, data)


@rpc("any_peer", "reliable")
func _h_guess(text: String) -> void:
	if match_node != null:
		match_node.submit_guess(multiplayer.get_remote_sender_id(), text)


func send_guess(text: String) -> void:
	if multiplayer.is_server():
		if match_node != null:
			match_node.submit_guess(1, text)
	else:
		_h_guess.rpc_id(1, text)


# ------------------------------------------------------------------ messages from the match

func _handle(kind: String, data: Dictionary) -> void:
	match kind:
		"secret_assigned":
			secret_text = str(data["secret"])
		"round_state":
			_on_round_state(data)
		"guess_result":
			guesses_left = int(data.get("left", guesses_left))
			_feedback.text = "%s   (%d LEFT)" % [RESULT_TEXT.get(int(data["result"]), "?"), guesses_left]
		"guess_ticker":
			if data.has("text"):
				_feedback.text = "%s GUESSED \"%s\"  %s" % [_name(int(data["peer"])), str(data["text"]).to_upper(), "✔" if bool(data["correct"]) else "✘"]
			else:
				_feedback.text = "GUESSES SO FAR: %d" % int(data["count"])
		"observer_solved":
			_flash("%s GOT IT" % _name(int(data["peer"])))
		"box_locking":
			_flash("GUESSING CLOSES SOON")
		"idle_nudge":
			_flash("MOVE! SHOW THEM SOMETHING")
		"reveal":
			_center.text = "THE ANSWER WAS\n%s" % str(data["secret"]).to_upper()
			_center.visible = true
		"scores":
			_center.text = _scores_text("SCORES", data["total"])
			_center.visible = true
		"round_aborted":
			_flash("ROUND CANCELLED")
		"player_left":
			_flash("%s LEFT" % _name(int(data["peer"])))
		"match_summary":
			_center.text = _scores_text("FINAL SCORES", data["total"])
			_center.visible = true
			if Campaign.active:
				var gained := int(data["total"].get(multiplayer.get_unique_id(), 0)) * Campaign.GLASS_ROOM_POINT_VALUE
				_center.text += "\n\nYOU GAIN %d POINTS" % gained
				Campaign.report_done(Campaign.points + gained, false)
			else:
				_back_button.visible = true
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				var me := NetPlayers.local_player()
				if me != null:
					me.input_blocked = true


func _on_round_state(data: Dictionary) -> void:
	state = int(data["state"])
	performer = int(data["performer"])
	round_number = int(data["round"])
	category = str(data["category"])
	time_left = float(data["time_left"])
	if state == S.ROUND_SETUP:
		guesses_left = -1
		_feedback.text = ""
		_center.visible = false
	if state != S.REVEAL and state != S.SCORING:
		_center.visible = false
	var me := multiplayer.get_unique_id()
	match state:
		S.TRANSIT_OUT:
			if performer == me:
				_teleport(env.performer_spawn)
				_enable_gestures(true)
			else:
				_teleport(_my_observer_spot())
		S.TRANSIT_BACK, S.NEXT_PERFORMER, S.MATCH_SUMMARY:
			# The performer walks back (also when the round was cancelled).
			if _gesture_input != null and _gesture_input.enabled:
				_enable_gestures(false)
				_teleport(_my_observer_spot())
			if state != S.TRANSIT_BACK:
				secret_text = ""


func _my_observer_spot() -> Transform3D:
	var spots := env.observer_spawns
	var slot := int(NetPlayers.slots.get(multiplayer.get_unique_id(), 0))
	return spots[slot % spots.size()]


func _teleport(t: Transform3D) -> void:
	var p := NetPlayers.local_player()
	if p == null:
		return
	t.origin.y = _stand_y
	p.global_transform = t
	p.velocity = Vector3.ZERO


# ------------------------------------------------------------------ gestures

func _enable_gestures(on: bool) -> void:
	var p := NetPlayers.local_player()
	if p == null:
		return
	if _gestures == null:
		_gestures = GestureController.new()
		p.add_child(_gestures)
		_gestures.setup(p.get("model"))
		_gesture_input = GestureInput.new()
		_gesture_input.controller = _gestures
		add_child(_gesture_input)
	_gesture_input.enabled = on
	if not on:
		_gesture_input.reset_all()
		_gestures.set_target_pose(GesturePose.new())


func _send_pose() -> void:
	var bytes := _gesture_input.pose.pack()
	if bytes == _last_sent:
		return
	_last_sent = bytes
	if multiplayer.is_server() and match_node != null:
		match_node.report_pose_change(1)
	_pose.rpc(bytes)


@rpc("any_peer", "unreliable_ordered")
func _pose(bytes: PackedByteArray) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != performer:
		return
	if multiplayer.is_server() and match_node != null:
		match_node.report_pose_change(sender)
	var pose := GesturePose.unpack(bytes)
	if pose == null:
		return
	var ctrl := _remote_controller(sender)
	if ctrl != null:
		ctrl.set_target_pose(pose)


func _remote_controller(peer: int) -> GestureController:
	if _remote_gestures.has(peer) and is_instance_valid(_remote_gestures[peer]):
		return _remote_gestures[peer]
	var remote: Node = NetPlayers.remotes.get(peer)
	if remote == null:
		return null
	var ctrl := GestureController.new()
	remote.add_child(ctrl)
	ctrl.setup(remote.get("model"))
	_remote_gestures[peer] = ctrl
	return ctrl


# ------------------------------------------------------------------ UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	_status = _label(layer, 18, Control.PRESET_CENTER_TOP, 16)
	_card = _label(layer, 26, Control.PRESET_CENTER_TOP, 60)
	_card.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
	_center = _label(layer, 40, Control.PRESET_CENTER, 0)
	_center.visible = false
	_feedback = _label(layer, 20, Control.PRESET_CENTER_BOTTOM, -150)

	_guess_row = HBoxContainer.new()
	_guess_row.visible = false
	_guess_row.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	_guess_row.offset_top = -100.0
	_guess_row.offset_left = -220.0
	_guess_row.offset_right = 220.0
	layer.add_child(_guess_row)
	_guess_edit = LineEdit.new()
	_guess_edit.placeholder_text = "PRESS ENTER TO TYPE A GUESS"
	_guess_edit.custom_minimum_size = Vector2(440, 40)
	_guess_edit.text_submitted.connect(_on_guess_submitted)
	_guess_row.add_child(_guess_edit)

	_back_button = Button.new()
	_back_button.text = "BACK TO MENU"
	_back_button.visible = false
	_back_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	_back_button.offset_top = -80.0
	_back_button.pressed.connect(_leave)
	layer.add_child(_back_button)


func _label(parent: Node, size: int, preset: int, y: float) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE)
	l.anchor_left = 0.0
	l.anchor_right = 1.0
	l.offset_left = 0.0
	l.offset_right = 0.0
	l.offset_top = y
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 8)
	parent.add_child(l)
	return l


func _update_ui() -> void:
	var me := multiplayer.get_unique_id()
	var names := ["LOADING", "GET READY", "WALKING TO THE ROOMS", "PREPARE", "PERFORMING", "TIME'S UP", "REVEAL", "SCORING", "WALKING BACK", "NEXT PERFORMER", "MATCH OVER"]
	if state >= 0:
		_status.text = "ROUND %d   ·   %s   ·   %d" % [round_number, names[state], int(ceil(time_left))]
		if category != "" and performer != me:
			_status.text += "   ·   CATEGORY: %s" % category.to_upper()
	var is_performer := performer == me
	_card.visible = is_performer and secret_text != "" and state >= S.ROUND_SETUP and state <= S.CLOSED
	_card.text = "ACT OUT:  %s\n(%s)" % [secret_text.to_upper(), "YOU ARE THE PERFORMER"]
	_guess_row.visible = not is_performer and (state == S.PERFORMANCE or state == S.CLOSED) and performer != -1
	if not _guess_row.visible and _typing:
		_stop_typing()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER and _guess_row.visible and not _typing:
			_typing = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			var p := NetPlayers.local_player()
			if p != null:
				p.input_blocked = true
			_guess_edit.grab_focus()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and _typing:
			_stop_typing()
			get_viewport().set_input_as_handled()


func _on_guess_submitted(text: String) -> void:
	send_guess(text)
	_guess_edit.clear()
	_stop_typing()


func _stop_typing() -> void:
	_typing = false
	_guess_edit.release_focus()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var p := NetPlayers.local_player()
	if p != null:
		p.input_blocked = false


func _flash(text: String) -> void:
	_feedback.text = text


func _name(peer: int) -> String:
	return str(NetPlayers.names.get(peer, "PLAYER")).to_upper()


func _scores_text(title: String, totals: Dictionary) -> String:
	var ids: Array = totals.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return int(totals[a]) > int(totals[b]))
	var s := title
	for id: int in ids:
		s += "\n%s   %d" % [_name(id), int(totals[id])]
	return s


func _leave() -> void:
	SteamSession.close()
	get_tree().change_scene_to_file("res://ui/menus/start_scene.tscn")
