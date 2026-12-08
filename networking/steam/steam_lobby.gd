extends Node
## Steam lobby lifecycle: create, join, leave, ready state, and "start match".
## This only manages the LOBBY (who is in the room). Game traffic comes later,
## once the SteamMultiplayerPeer is created (see README, step 5).
##
## Steam is reached through SteamManager's singleton with call()/connect(), the
## same way SteamManager does it, so the project still loads without the extension.

signal lobby_changed(players: Array, lobby_id: String, is_host: bool)
signal lobby_failed(reason: String)
signal lobby_left
## Emitted on every machine (host included) when the host presses Start.
signal match_starting(level_path: String)

const MAX_PLAYERS := 4
const LOBBY_TYPE_FRIENDS_ONLY := 1  # Steam's ELobbyType: 0 private, 1 friends only, 2 public
const ENTER_RESPONSE_SUCCESS := 1   # Steam's EChatRoomEnterResponse
const KEY_READY := "ready"
const KEY_START := "start_level"
const KEY_SEED := "level_seed"

## Shared random seed for the chosen level (the Exit Room builds the same building from it).
var level_seed: int = 0
var lobby_id: int = 0
var in_lobby: bool:
	get: return lobby_id != 0

var _steam: Object
var _start_sent := false


func _ready() -> void:
	if not Engine.has_singleton("Steam"):
		return
	_steam = Engine.get_singleton("Steam")
	_steam.connect("lobby_created", _on_lobby_created)
	_steam.connect("lobby_joined", _on_lobby_joined)
	_steam.connect("lobby_chat_update", _on_lobby_chat_update)
	_steam.connect("lobby_data_update", _on_lobby_data_update)
	# Fires when the player accepts a Steam invite or uses "Join Game" on a friend.
	_steam.connect("join_requested", _on_join_requested)


func is_available() -> bool:
	return SteamManager.is_ready_for_multiplayer()


func is_host() -> bool:
	return in_lobby and int(_steam.call("getLobbyOwner", lobby_id)) == SteamManager.steam_id


func get_owner_id() -> int:
	return int(_steam.call("getLobbyOwner", lobby_id)) if in_lobby else 0


func host() -> void:
	if not _ensure_steam():
		return
	_steam.call("createLobby", LOBBY_TYPE_FRIENDS_ONLY, MAX_PLAYERS)


func join(id: int) -> void:
	if not _ensure_steam():
		return
	_steam.call("joinLobby", id)


func leave() -> void:
	SteamSession.close()
	if in_lobby:
		_steam.call("leaveLobby", lobby_id)
	lobby_id = 0
	_start_sent = false
	lobby_left.emit()


func set_ready(value: bool) -> void:
	if in_lobby:
		_steam.call("setLobbyMemberData", lobby_id, KEY_READY, "1" if value else "0")


## Host only. Writes the chosen level into the lobby; every member (host too)
## then receives it through lobby_data_update and emits match_starting.
func start_match(level_path: String) -> void:
	if is_host():
		level_seed = randi()
		_steam.call("setLobbyData", lobby_id, KEY_SEED, str(level_seed))  # before the level, so it is there first
		_steam.call("setLobbyData", lobby_id, KEY_START, level_path)


func get_players() -> Array:
	var players: Array = []
	if not in_lobby:
		return players
	var owner_id := int(_steam.call("getLobbyOwner", lobby_id))
	for i in int(_steam.call("getNumLobbyMembers", lobby_id)):
		var member_id := int(_steam.call("getLobbyMemberByIndex", lobby_id, i))
		players.append({
			"id": member_id,
			"name": str(_steam.call("getFriendPersonaName", member_id)),
			"ready": str(_steam.call("getLobbyMemberData", lobby_id, member_id, KEY_READY)) == "1",
			"host": member_id == owner_id,
			"ping": -1,
		})
	return players


func _ensure_steam() -> bool:
	if not SteamManager.initialized and not SteamManager.initialize():
		lobby_failed.emit("STEAM IS NOT RUNNING OR THE EXTENSION IS MISSING")
		return false
	if not SteamManager.is_ready_for_multiplayer():
		lobby_failed.emit("STEAM MULTIPLAYER PEER EXTENSION IS MISSING")
		return false
	return true


func _on_lobby_created(result: int, id: int) -> void:
	if result != 1:  # k_EResultOK
		lobby_failed.emit("COULD NOT CREATE LOBBY (STEAM ERROR %d)" % result)
		return
	lobby_id = id
	_start_sent = false
	_steam.call("setLobbyData", id, "game", "Hearsay")
	set_ready(false)
	_emit_changed()


func _on_lobby_joined(id: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != ENTER_RESPONSE_SUCCESS:
		lobby_failed.emit("COULD NOT JOIN LOBBY (STEAM RESPONSE %d)" % response)
		return
	lobby_id = id
	_start_sent = false
	set_ready(false)
	_emit_changed()


func _on_join_requested(id: int, _friend_id: int) -> void:
	join(id)


func _on_lobby_chat_update(id: int, _changed_id: int, _making_change_id: int, _state: int) -> void:
	if id == lobby_id:
		_emit_changed()  # someone joined, left, or disconnected


func _on_lobby_data_update(_success: int, id: int, _member_id: int) -> void:
	if id != lobby_id:
		return
	_emit_changed()
	var level := str(_steam.call("getLobbyData", lobby_id, KEY_START))
	if level != "" and not _start_sent:
		_start_sent = true
		level_seed = str(_steam.call("getLobbyData", lobby_id, KEY_SEED)).to_int()
		match_starting.emit(level)


func _emit_changed() -> void:
	lobby_changed.emit(get_players(), str(lobby_id), is_host())
