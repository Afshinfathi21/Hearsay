extends Node
## LAN / same-PC test lobby: the same job as SteamLobby, but over a plain ENet connection,
## so you can test networking with two game windows and NO Steam, GodotSteam or extension.
##   Host:  press Host.            (the room shows "LAN  /  <port>")
##   Join:  type the host's IP in the lobby box (empty = 127.0.0.1, this PC) and press Join.
## Everything after "Start" (NetPlayers, the three levels) is identical to the Steam path.

signal lobby_changed(players: Array, lobby_id: String, is_host: bool)
signal lobby_failed(reason: String)
signal lobby_left
signal match_starting(level_path: String)

const PORT := 24565
const MAX_PLAYERS := 4

var active := false
var my_name := ""
var _players: Dictionary = {}   # peer_id -> {name, ready}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(func() -> void:
		if active:
			leave()
			lobby_failed.emit("THE HOST LEFT"))


func host(player_name: String) -> void:
	leave()
	my_name = player_name
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		lobby_failed.emit("COULD NOT HOST ON PORT %d (ERROR %d)" % [PORT, err])
		return
	SteamSession.peer = peer         # so SteamSession.close() shuts it down too
	multiplayer.multiplayer_peer = peer
	active = true
	_players = {1: {"name": player_name, "ready": false}}
	_broadcast()


func join(player_name: String, address: String) -> void:
	leave()
	my_name = player_name
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address if address != "" else "127.0.0.1", PORT)
	if err != OK:
		lobby_failed.emit("COULD NOT CONNECT (ERROR %d)" % err)
		return
	SteamSession.peer = peer
	multiplayer.multiplayer_peer = peer
	active = true


func leave() -> void:
	if not active:
		return
	active = false
	_players.clear()
	SteamSession.close()
	lobby_left.emit()


func player_count() -> int:
	return _players.size()


func is_host() -> bool:
	return active and multiplayer.multiplayer_peer != null and multiplayer.is_server()


func set_ready(value: bool) -> void:
	if not active:
		return
	if multiplayer.is_server():
		_players[1]["ready"] = value
		_broadcast()
	else:
		_h_ready.rpc_id(1, value)


## Host only. Every machine (host included) then emits match_starting with the same level and seed.
func start_match(level_path: String) -> void:
	if is_host():
		_c_start.rpc(level_path, randi())


# ------------------------------------------------------------------ host side

func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server() and active:
		_players[id] = {"name": "Player %d" % (id % 1000), "ready": false}
		_broadcast()


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server() and active:
		_players.erase(id)
		_broadcast()


@rpc("any_peer", "reliable")
func _h_hello(player_name: String) -> void:
	if multiplayer.is_server() and _players.has(multiplayer.get_remote_sender_id()):
		_players[multiplayer.get_remote_sender_id()]["name"] = player_name
		_broadcast()


@rpc("any_peer", "reliable")
func _h_ready(value: bool) -> void:
	if multiplayer.is_server() and _players.has(multiplayer.get_remote_sender_id()):
		_players[multiplayer.get_remote_sender_id()]["ready"] = value
		_broadcast()


func _broadcast() -> void:
	var list: Array = []
	for id: int in _players:
		list.append({"id": id, "name": str(_players[id]["name"]).to_upper(), "ready": _players[id]["ready"],
			"host": id == 1, "ping": -1})
	_c_lobby.rpc(list)   # call_local: the host updates its own screen too


# ------------------------------------------------------------------ everyone

@rpc("authority", "call_local", "reliable")
func _c_lobby(list: Array) -> void:
	lobby_changed.emit(list, "LAN  /  PORT %d" % PORT, multiplayer.is_server())


@rpc("authority", "call_local", "reliable")
func _c_start(level_path: String, seed_value: int) -> void:
	SteamLobby.level_seed = seed_value   # the Exit Room reads its seed from here
	match_starting.emit(level_path)


func _on_connected_to_server() -> void:
	if active:
		_h_hello.rpc_id(1, my_name)


func _on_connection_failed() -> void:
	if active:
		active = false
		SteamSession.close()
		lobby_failed.emit("COULD NOT REACH THE HOST")
