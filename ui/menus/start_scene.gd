extends Node
## Main menu entry point.
## Uses a real Steam lobby when the Steam extension is ready; otherwise falls back
## to a one-player local test lobby so the menu still works without Steam.

## Fallback level (used for "The Exit Room" in the picker).
@export_file("*.tscn") var level_path := ""
@export var menus: MenuRoot

var _level_index := 0

## Balance Scale and Glass Room have full online rules; The Exit Room is a race through the same building.
const LEVELS := [
	{"name": "BALANCE SCALE", "path": "res://Levels/Balance Scale/auction_chamber.tscn"},
	{"name": "GLASS ROOM (2+ PLAYERS)", "path": "res://Levels/Glass Room/Scenes/glass_room.tscn"},
	{"name": "THE EXIT ROOM", "path": "res://Levels/The Exit Room/BaseLevel.tscn"},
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
	LocalLobby.lobby_changed.connect(_on_lobby_changed)
	LocalLobby.lobby_failed.connect(_on_lobby_failed)
	LocalLobby.lobby_left.connect(menus.show_lobby_connect)
	LocalLobby.match_starting.connect(_on_match_starting)
	SteamSession.session_failed.connect(_on_lobby_failed)


func _selected_level() -> String:
	var path: String = LEVELS[_level_index]["path"]
	return path if path != "" else level_path


## Decides the level order and returns the level to start with (the Glass Room needs 2+ players).
func _first_level(player_count: int) -> String:
	var wanted := _selected_level()
	var first := Campaign.host_begin(wanted, player_count)
	if first != wanted:
		menus.set_lobby_status("THE GLASS ROOM NEEDS 2+ PLAYERS. STARTING WITH THE BALANCE SCALE.")
	return first


func _use_steam() -> bool:
	return SteamManager.available


func _on_host(player_name: String) -> void:
	if _use_steam():
		menus.set_lobby_busy(true)
		menus.set_lobby_status("CREATING STEAM LOBBY...")
		SteamLobby.host()
		return
	# No Steam: host a LAN / same-PC test lobby (also fine for playing alone).
	LocalLobby.host(player_name)


func _on_join(player_name: String, lobby_id: String) -> void:
	if _use_steam():
		if not lobby_id.is_valid_int():
			menus.set_lobby_status("ENTER A STEAM LOBBY ID", true)
			return
		menus.set_lobby_busy(true)
		menus.set_lobby_status("JOINING STEAM LOBBY...")
		SteamLobby.join(lobby_id.to_int())
		return
	menus.set_lobby_busy(true)
	menus.set_lobby_status("CONNECTING...")
	LocalLobby.join(player_name, lobby_id)   # empty = this PC


func _on_ready_toggled(is_ready: bool) -> void:
	if _use_steam():
		SteamLobby.set_ready(is_ready)
	else:
		LocalLobby.set_ready(is_ready)


func _on_start() -> void:
	if _use_steam():
		# Host only (the button is hidden for clients). The host opens the game
		# connection FIRST so clients have something to connect to, then announces
		# the level through the lobby.
		if SteamSession.host_match():
			SteamLobby.start_match(_first_level(SteamLobby.get_players().size()))
	else:
		LocalLobby.start_match(_first_level(LocalLobby.player_count()))


func _on_match_starting(path: String) -> void:
	Campaign.join()
	# One screen for the rules AND the loading: it stays up while the level loads, then asks for a click.
	Campaign.open_intro(path, true)
	if LocalLobby.active or SteamLobby.is_host():
		Campaign.load_level(path)
		return
	Campaign.set_intro_status("CONNECTING TO THE HOST...")
	if await SteamSession.join_match(SteamLobby.get_owner_id()):
		Campaign.set_intro_status("LOADING...")
		Campaign.load_level(path)
	else:
		Campaign.close_intro()
		menus.show_lobby_connect()


func _on_leave_lobby() -> void:
	if _use_steam():
		SteamLobby.leave()
	else:
		LocalLobby.leave()
		menus.show_lobby_connect()


func _on_lobby_changed(players: Array, lobby_id: String, is_host: bool) -> void:
	menus.set_lobby_busy(false)
	var my_id := multiplayer.get_unique_id() if LocalLobby.active else SteamManager.steam_id
	menus.show_lobby_room(players, my_id, is_host, lobby_id)


func _on_lobby_failed(reason: String) -> void:
	menus.set_lobby_busy(false)
	menus.set_lobby_status(reason, true)


func _load_level(path: String) -> void:
	if path == "":
		push_error("StartScene: set Level Path in the Inspector.")
		return
	menus.show_loading("LOADING")
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().change_scene_to_file(path)
