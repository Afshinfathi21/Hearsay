class_name AuctionNet
extends Node
## Carries the Balance Scale match between the host and everybody else.
## It must be a child of the presenter named exactly "AuctionNet" on every machine
## (RPCs find their target by node path).
##
## HOST:   owns the real AuctionMatch. Sends every event plus the public view, and each
##         human their OWN private view. Receives bids.
## CLIENT: owns an AuctionMirror. Receives events and forwards its bid to the host.
##
## Points and bids never leave the host except to their owner (points) or at the reveal.

signal everyone_ready          ## host only: every connected client created its AuctionNet
signal setup_received(player_list: Array)  ## client only: the host started the match

const SYNC_INTERVAL := 0.5

var match_node: AuctionMatch   ## the real match (host) or the mirror (client)
var _ready_peers: Dictionary = {}
var _sync_timer := 0.0


func _ready() -> void:
	name = "AuctionNet"
	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_gone)
	else:
		_client_ready.rpc_id(1)


# ------------------------------------------------------------------ host side

@rpc("any_peer", "reliable")
func _client_ready() -> void:
	if not multiplayer.is_server():
		return
	_ready_peers[multiplayer.get_remote_sender_id()] = true
	check_everyone_ready()


func check_everyone_ready() -> void:
	for id in multiplayer.get_peers():
		if not _ready_peers.has(id):
			return
	everyone_ready.emit()


## Host: start mirroring. Sends the player list to the clients and hooks the match signals.
func start_host(real_match: AuctionMatch, player_list: Array[Dictionary]) -> void:
	match_node = real_match
	for id in multiplayer.get_peers():
		_c_setup.rpc_id(id, player_list)
	real_match.state_changed.connect(func(_s: int, _r: int) -> void: _broadcast("state", {}))
	real_match.bid_locked.connect(func(id: int, auto: bool) -> void: _broadcast("bid_locked", {"id": id, "auto": auto}))
	real_match.round_revealed.connect(func(res: Dictionary) -> void: _broadcast("revealed", res))
	real_match.winner_announced.connect(func(res: Dictionary) -> void: _broadcast("winner", res))
	real_match.acid_applied.connect(func(res: Dictionary) -> void: _broadcast("acid", res))
	real_match.player_eliminated.connect(func(id: int, reason: String) -> void: _broadcast("eliminated", {"id": id, "reason": reason}))
	real_match.game_finished.connect(func(w: int) -> void: _broadcast("finished", {"winner": w}))


func _process(delta: float) -> void:
	if not multiplayer.is_server() or match_node == null or match_node.game == null:
		return
	_sync_timer += delta
	if _sync_timer >= SYNC_INTERVAL:
		_sync_timer = 0.0
		_broadcast("sync", {})


func _broadcast(kind: String, payload: Dictionary) -> void:
	var view := match_node.public_view()
	for id in multiplayer.get_peers():
		_c_event.rpc_id(id, kind, payload, view, match_node.private_view(id))


@rpc("any_peer", "reliable")
func _h_bid(amount: int) -> void:
	if multiplayer.is_server() and match_node != null:
		match_node.submit_bid(multiplayer.get_remote_sender_id(), amount)


func _on_peer_gone(id: int) -> void:
	if match_node != null and match_node.game != null:
		match_node.player_disconnected(id)


# ------------------------------------------------------------------ client side

func send_bid(amount: int) -> void:
	_h_bid.rpc_id(1, amount)


@rpc("authority", "reliable")
func _c_setup(player_list: Array) -> void:
	setup_received.emit(player_list)


@rpc("authority", "reliable")
func _c_event(kind: String, payload: Dictionary, view: Dictionary, priv: Dictionary) -> void:
	if match_node is AuctionMirror:
		(match_node as AuctionMirror).apply_event(kind, payload, view, priv)
