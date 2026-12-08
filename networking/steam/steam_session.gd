extends Node
## Game-traffic connection, created after the lobby is full and the host presses Start.
## Host:   SteamSession.host_match()          -> becomes multiplayer server (peer id 1)
## Client: SteamSession.join_match(host_id)   -> awaits the connection, returns true/false
## Gameplay code then uses Godot's normal multiplayer API (RPCs, spawners, etc).
##
## The peer is created with ClassDB so the project still loads when the extension is absent.
## create_host(0, []) / create_client(steam_id, 0, []) = (virtual port, options).

signal session_failed(reason: String)
signal session_closed

const CONNECT_TIMEOUT := 15.0

var peer: MultiplayerPeer


func host_match() -> bool:
	if not _make_peer():
		return false
	var err: int = peer.call("create_host", 0, [])
	if err != OK:
		return _fail("COULD NOT START HOST (ERROR %d)" % err)
	multiplayer.multiplayer_peer = peer
	_watch_connection()
	return true


## Returns true once connected to the host, false on failure or timeout.
func join_match(host_steam_id: int) -> bool:
	if not _make_peer():
		return false
	var err: int = peer.call("create_client", host_steam_id, 0, [])
	if err != OK:
		return _fail("COULD NOT CONNECT TO HOST (ERROR %d)" % err)
	multiplayer.multiplayer_peer = peer
	_watch_connection()

	var timer := get_tree().create_timer(CONNECT_TIMEOUT)
	while multiplayer.multiplayer_peer == peer \
			and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING \
			and timer.time_left > 0.0:
		await get_tree().process_frame
	if peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		close()
		return _fail("CONNECTION TO HOST TIMED OUT")
	return true


func close() -> void:
	if peer != null:
		peer.close()
	multiplayer.multiplayer_peer = null
	peer = null
	session_closed.emit()


func _make_peer() -> bool:
	if not ClassDB.class_exists("SteamMultiplayerPeer"):
		return _fail("STEAM MULTIPLAYER PEER EXTENSION IS MISSING")
	close()
	peer = ClassDB.instantiate("SteamMultiplayerPeer")
	return true


func _watch_connection() -> void:
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)


func _on_server_disconnected() -> void:
	close()
	session_failed.emit("THE HOST LEFT THE GAME")


func _fail(reason: String) -> bool:
	push_warning(reason)
	session_failed.emit(reason)
	return false
