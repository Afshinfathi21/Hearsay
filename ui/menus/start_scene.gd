extends Node
## Main menu entry point.
## Uses a real Steam lobby when the Steam extension is ready; otherwise falls back
## to a one-player local test lobby so the menu still works without Steam.

## Fallback level (used for "The Exit Room" in the picker).
@export_file("*.tscn") var level_path := ""
@export var menus: MenuRoot

var _players: Array[Dictionary] = []  # local test lobby only
var _level_index := 0

## Balance Scale and Glass Room have full online rules; The Exit Room is a race through the same building.
const LEVELS := [
	{"name": "BALANCE SCALE", "path": "res://Levels/Balance Scale/auction_chamber.tscn"},
	{"name": "GLASS ROOM", "path": "res://Levels/Glass Room/Scenes/glass_room.tscn"},
	{"name": "THE EXIT ROOM (RACE)", "path": ""},  # uses level_path
]


func _ready() -> void:
	menus.host_requested.connect(_on_host)
	menus.join_requested.connect(_on_join)
	menus.ready_toggled.connect(_on_ready_toggled)
	menus.start_requested.connect(_on_start)
	menus.leave_lobby_requested.connect(_on_leave_lobby)
	menus.quit_requested.connect(func() -> void: get_tree().quit())
	menus.lobby_menu.set_level_choices(LEVELS.map(func(l: Dictionary) -> String: return l["name"]), _level_index)
	menus.lobby_menu.level_chosen.connect(func(i: int) -> void: _level_index = i)

	SteamLobby.lobby_changed.connect(_on_lobby_changed)
	SteamLobby.lobby_failed.connect(_on_lobby_failed)
	SteamLobby.lobby_left.connect(menus.show_lobby_connect)
	SteamLobby.match_starting.connect(_on_match_starting)
	SteamSession.session_failed.connect(_on_lobby_failed)


func _selected_level() -> String:
	var path: String = LEVELS[_level_index]["path"]
	return path if path != "" else level_path


func _use_steam() -> bool:
	return SteamManager.available


func _on_host(player_name: String) -> void:
	if _use_steam():
		menus.set_lobby_busy(true)
		menus.set_lobby_status("CREATING STEAM LOBBY...")
		SteamLobby.host()
		return
	_players = [{"id": 1, "name": player_name, "ready": false, "host": true, "ping": -1}]
	_show_local_room()
	menus.set_lobby_status("LOCAL TEST LOBBY — STEAM IS NOT REQUIRED")


func _on_join(_player_name: String, lobby_id: String) -> void:
	if not _use_steam():
		menus.set_lobby_status("STEAM EXTENSION NOT FOUND, CANNOT JOIN", true)
		return
	menus.set_lobby_busy(true)
	menus.set_lobby_status("JOINING STEAM LOBBY...")
	SteamLobby.join(lobby_id.to_int())


func _on_ready_toggled(is_ready: bool) -> void:
	if _use_steam():
		SteamLobby.set_ready(is_ready)
		return
	if _players.is_empty():
		return
	_players[0]["ready"] = is_ready
	_show_local_room()


func _on_start() -> void:
	if _use_steam():
		# Host only (the button is hidden for clients). The host opens the game
		# connection FIRST so clients have something to connect to, then announces
		# the level through the lobby.
		if SteamSession.host_match():
			SteamLobby.start_match(_selected_level())
		return
	if _players.is_empty() or not _players[0].get("ready", false):
		return
	_load_level(_selected_level())


func _on_match_starting(path: String) -> void:
	if SteamLobby.is_host():
		_load_level(path)
		return
	menus.show_loading("CONNECTING TO HOST")
	if await SteamSession.join_match(SteamLobby.get_owner_id()):
		_load_level(path)
	else:
		menus.show_lobby_connect()


func _on_leave_lobby() -> void:
	if _use_steam():
		SteamLobby.leave()
		return
	_players.clear()
	menus.show_lobby_connect()


func _on_lobby_changed(players: Array, lobby_id: String, is_host: bool) -> void:
	menus.set_lobby_busy(false)
	menus.show_lobby_room(players, SteamManager.steam_id, is_host, lobby_id)


func _on_lobby_failed(reason: String) -> void:
	menus.set_lobby_busy(false)
	menus.set_lobby_status(reason, true)


func _show_local_room() -> void:
	menus.show_lobby_room(_players, 1, true, "LOCAL TEST")


func _load_level(path: String) -> void:
	if path == "":
		push_error("StartScene: set Level Path in the Inspector.")
		return
	menus.show_loading("LOADING")
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file(path)
