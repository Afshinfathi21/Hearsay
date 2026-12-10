class_name AuctionMirror
extends AuctionMatch
## A CLIENT's read-only copy of the host's AuctionMatch.
## It has the same signals and getters as AuctionMatch, so AuctionPresenter works with it
## unchanged. It never runs rules, bots or timers: it only shows what the host tells it
## (through AuctionNet) and counts the clock down between updates.
## Bids are never stored here; submit_bid() just asks the host.

var local_id := 0
var net: Node  ## AuctionNet, set by the presenter

var _public: Dictionary = {}
var _private: Dictionary = {}


func setup_mirror(player_list: Array[Dictionary], cfg: BalanceScaleConfig, my_id: int) -> void:
	config = cfg
	local_id = my_id
	players = player_list.duplicate()
	game = BalanceScaleGame.new()
	game.config = cfg
	game.round_number = 0
	for p in players:
		var id: int = p["id"]
		game.points[id] = int(p.get("points", cfg.start_points))
		game.acid[id] = 0
		game.eliminated[id] = false
	state = S.SEATING


func _process(delta: float) -> void:
	time_left = maxf(0.0, time_left - delta)  # display only; the host decides everything


func advance(_delta: float) -> void:
	pass


func submit_bid(player_id: int, amount: Variant) -> bool:
	if player_id != local_id or not is_bidding() or typeof(amount) != TYPE_INT:
		return false
	var mine := private_view(local_id)
	if mine.is_empty() or bool(mine.get("bid_locked", false)) or bool(mine.get("eliminated", false)):
		return false
	if int(amount) < 0 or int(amount) > int(mine["points"]):
		return false
	net.call("send_bid", int(amount))
	return true


func public_view() -> Dictionary:
	return _public


func private_view(player_id: int) -> Dictionary:
	return _private if player_id == local_id else {}


func apply_event(kind: String, payload: Dictionary, view: Dictionary, priv: Dictionary) -> void:
	_apply_views(view, priv)
	match kind:
		"state":
			state_changed.emit(state, int(view["round"]))
		"bid_locked":
			bid_locked.emit(int(payload["id"]), bool(payload["auto"]))
		"revealed":
			last_result = payload
			round_revealed.emit(payload)
		"winner":
			last_result = payload
			winner_announced.emit(payload)
		"acid":
			last_result = payload
			acid_applied.emit(payload)
		"eliminated":
			player_eliminated.emit(int(payload["id"]), str(payload["reason"]))
		"finished":
			game_finished.emit(int(payload["winner"]))


func _apply_views(view: Dictionary, priv: Dictionary) -> void:
	_public = view
	_private = priv
	state = int(view["state"])
	time_left = float(view["time_left"])
	time_total = float(view["time_total"])
	game.round_number = int(view["round"])
	for p: Dictionary in view["players"]:
		var id: int = p["id"]
		game.acid[id] = int(p["acid"])
		game.eliminated[id] = not bool(p["alive"])
	if not priv.is_empty():
		game.points[local_id] = int(priv["points"])
		game.eliminated[local_id] = bool(priv["eliminated"])
