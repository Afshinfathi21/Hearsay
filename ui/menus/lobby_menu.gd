class_name LobbyMenu
extends Control
## Steam lobby entry and room presentation.
## Steam networking is handled outside this UI.

signal host_requested(player_name: String)
signal join_requested(player_name: String, lobby_id: String)
signal ready_toggled(ready: bool)
signal start_requested
signal leave_requested
signal back_requested
signal level_chosen(index: int)

@export var row_scene: PackedScene
@export var min_players_to_start := 2

@onready var connect_panel: Control = %ConnectPanel
@onready var room_panel: Control = %RoomPanel
@onready var name_edit: LineEdit = %NameEdit
@onready var lobby_id_edit: LineEdit = %LobbyIdEdit
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var status_label: Label = %StatusLabel
@onready var room_info_label: Label = %RoomInfoLabel
@onready var rows: VBoxContainer = %PlayerRows
@onready var ready_button: Button = %ReadyButton
@onready var start_button: Button = %StartButton
@onready var hint_label: Label = %HintLabel
@onready var back_button: Button = %BackButton

var level_option: OptionButton  # host only; built in code so the scene file is untouched
var _in_room := false
var _local_ready := false
var _level_choices := 0


func _ready() -> void:
	host_button.pressed.connect(func() -> void: host_requested.emit(_player_name()))
	join_button.pressed.connect(_on_join_pressed)
	ready_button.toggled.connect(_on_ready_toggled)
	start_button.pressed.connect(start_requested.emit)
	back_button.pressed.connect(_on_back)
	level_option = OptionButton.new()
	level_option.visible = false
	level_option.item_selected.connect(func(i: int) -> void: level_chosen.emit(i))
	room_panel.add_child(level_option)
	room_panel.move_child(level_option, hint_label.get_index())
	visibility_changed.connect(func() -> void:
		if visible and not _in_room:
			name_edit.text = GameSettings.get_value("player", "name"))


func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_on_back()
		get_viewport().set_input_as_handled()


## Fills the host's level picker. Pass an empty array to hide it.
func set_level_choices(names: Array, selected: int) -> void:
	level_option.clear()
	for n in names:
		level_option.add_item(str(n))
	level_option.selected = clampi(selected, 0, maxi(names.size() - 1, 0))
	_level_choices = names.size()


func show_connect(status := "") -> void:
	_in_room = false
	connect_panel.visible = true
	room_panel.visible = false
	back_button.text = "BACK"
	set_busy(false)
	set_status(status, false)


func show_room(players: Array, local_id: int, is_host: bool, lobby_id := "") -> void:
	_in_room = true
	connect_panel.visible = false
	room_panel.visible = true
	back_button.text = "LEAVE LOBBY"

	for c in rows.get_children():
		rows.remove_child(c)
		c.queue_free()
	var all_ready := true
	for p: Dictionary in players:
		var row := row_scene.instantiate() as LobbyPlayerRow
		rows.add_child(row)
		row.set_data(p, p.get("id", -2) == local_id)
		if p.get("id", -2) == local_id:
			_local_ready = p.get("ready", false)
		if not p.get("ready", false):
			all_ready = false
	ready_button.set_pressed_no_signal(_local_ready)
	room_info_label.text = "STEAM LOBBY  /  %s  /  %d PLAYER%s" % [lobby_id if lobby_id != "" else "CONNECTING", players.size(), "" if players.size() == 1 else "S"]

	start_button.visible = is_host
	level_option.visible = is_host and _level_choices > 1
	var can_start := players.size() >= min_players_to_start and all_ready
	start_button.disabled = not can_start
	if is_host:
		hint_label.text = "" if can_start else "WAITING FOR AT LEAST %d PLAYERS, ALL READY" % min_players_to_start
	else:
		hint_label.text = "WAITING FOR THE HOST TO START"


func set_busy(busy: bool) -> void:
	host_button.disabled = busy
	join_button.disabled = busy
	name_edit.editable = not busy
	lobby_id_edit.editable = not busy


func set_status(text: String, is_error := false) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", UIStyle.RED if is_error else UIStyle.TEXT_MUTED)


func _on_join_pressed() -> void:
	var lobby_id := lobby_id_edit.text.strip_edges()
	if not lobby_id.is_empty() and not lobby_id.is_valid_int() and not lobby_id.is_valid_ip_address():
		set_status("ENTER A STEAM LOBBY ID OR AN IP ADDRESS", true)
		return
	join_requested.emit(_player_name(), lobby_id)


func _on_ready_toggled(on: bool) -> void:
	_local_ready = on
	ready_toggled.emit(on)


func _on_back() -> void:
	if _in_room:
		leave_requested.emit()
	else:
		back_requested.emit()


func _player_name() -> String:
	var n := name_edit.text.strip_edges()
	if n != "":
		GameSettings.set_value("player", "name", n)
		GameSettings.save()
	return n if n != "" else "Player"
