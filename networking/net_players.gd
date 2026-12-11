extends Node
## Puts every connected person into the current level.
##
## Idea: each level already contains ONE player (the local one, in group "player").
## We keep it as "my" player and only add REMOTE copies for the other people, so HUDs
## and level scripts that point at the existing Player keep working.
##
## Flow (all automatic once SteamSession has a connection):
##   1. A level finishes loading on a machine -> it tells the host "loaded".
##   2. When everyone has loaded, the host picks a spawn point for each person
##      and sends the list to everybody.
##   3. Everyone moves their own player to its spawn and creates remote copies of the others.
##   4. While playing, each machine sends its own position ~20 times per second.

const PLAYER_SCENE := preload("res://Player/player.tscn")
const SEND_INTERVAL := 1.0 / 20.0
const SMOOTHING := 18.0

signal players_ready  ## everyone is placed; level game logic can start now
signal announcement(text: String)  ## a short message from another player (e.g. "X REACHED THE EXIT")

var remotes: Dictionary = {}  # peer_id -> Player (remote copy)
var names: Dictionary = {}    # peer_id -> display name (Steam name)
var slots: Dictionary = {}    # peer_id -> index in the spawn list (same on every machine)
var spawn_names: Array = []   # names of the spawn markers, e.g. "Spawn_East" (empty if none)

var _level: Node
var _reports: Dictionary = {}  # host only: level serial -> {peer_id -> display name}
var _pending_report := false
var _spawn_names: Array = []
var _begun := false
var _send_timer := 0.0
var _targets: Dictionary = {}  # peer_id -> {pos, yaw}


func is_online() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer \
			and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func local_player() -> CharacterBody3D:
	return get_tree().get_first_node_in_group("player") as CharacterBody3D


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	SteamSession.session_closed.connect(_reset)


func _process(delta: float) -> void:
	if not is_online():
		return
	var scene := get_tree().current_scene
	if scene != _level:
		_level = scene
		_reset()
		_pending_report = scene != null and local_player() != null
	if _pending_report and not Campaign.intro_blocking:
		_pending_report = false
		_report_loaded()   # the player clicked "start" on the intro screen

	if not _begun:
		return
	_send_timer += delta
	if _send_timer >= SEND_INTERVAL:
		_send_timer = 0.0
		_send_my_state()
	_apply_remote_states(delta)


func _reset() -> void:
	for r in remotes.values():
		if is_instance_valid(r):
			r.queue_free()
	remotes.clear()
	_targets.clear()
	names.clear()
	slots.clear()
	spawn_names.clear()
	_begun = false


func _report_loaded() -> void:
	var my_name := SteamManager.persona_name
	if my_name == "":
		my_name = LocalLobby.my_name if LocalLobby.my_name != "" else "Player"
	if multiplayer.is_server():
		_mark_loaded(1, my_name, Campaign.level_serial)
	else:
		_client_loaded.rpc_id(1, my_name, Campaign.level_serial)


@rpc("any_peer", "reliable")
func _client_loaded(display_name: String, serial: int) -> void:
	if multiplayer.is_server():
		_mark_loaded(multiplayer.get_remote_sender_id(), display_name, serial)


func _mark_loaded(peer_id: int, display_name: String, serial: int) -> void:
	# A fast client can report before the host has even switched level: keep reports per level.
	if not _reports.has(serial):
		_reports[serial] = {}
	_reports[serial][peer_id] = display_name
	_check_everyone_loaded()


func _check_everyone_loaded() -> void:
	if _level == null or _begun:
		return
	var serial := Campaign.level_serial
	var loaded: Dictionary = _reports.get(serial, {})
	if not loaded.has(1):
		return   # the host itself has not clicked yet
	var everyone: Array[int] = [1]
	for peer in multiplayer.get_peers():
		everyone.append(peer)
	for id in everyone:
		if not loaded.has(id):
			return
	if _begun:
		return
	# Everyone is in the level: hand out spawn points in a fixed order.
	everyone.sort()
	var spawns := _spawn_points()
	var assignments: Dictionary = {}
	var slot_map: Dictionary = {}
	for i in everyone.size():
		assignments[everyone[i]] = spawns[i % spawns.size()]
		slot_map[everyone[i]] = i % spawns.size()
	_begin.rpc(assignments, loaded, slot_map, _spawn_names)


@rpc("authority", "call_local", "reliable")
func _begin(assignments: Dictionary, display_names: Dictionary, slot_map: Dictionary, marker_names: Array) -> void:
	names = display_names
	slots = slot_map
	spawn_names = marker_names
	var me := multiplayer.get_unique_id()
	for id: int in assignments:
		var t: Transform3D = assignments[id]
		if id == me:
			var p := local_player()
			if p != null:
				p.global_transform = t
				p.velocity = Vector3.ZERO
		else:
			_spawn_remote(id, t)
	_begun = true
	players_ready.emit()


func _spawn_remote(id: int, t: Transform3D) -> void:
	if remotes.has(id):
		return
	var p := PLAYER_SCENE.instantiate() as CharacterBody3D
	p.set("remote_controlled", true)  # must be set before it enters the tree
	p.name = "Remote_%d" % id
	_level.add_child(p)
	p.global_transform = t
	remotes[id] = p
	_targets[id] = {"pos": t.origin, "yaw": 0.0, "seated": false}


func _on_peer_disconnected(id: int) -> void:
	if remotes.has(id):
		if is_instance_valid(remotes[id]):
			remotes[id].queue_free()
		remotes.erase(id)
	_targets.erase(id)
	for serial in _reports:
		_reports[serial].erase(id)
	if multiplayer.is_server():
		_check_everyone_loaded()


# --- finished players ---------------------------------------------------------------------------

## Tell everyone this player is done with the level: their copy disappears so it can never block a doorway.
func set_finished(on: bool) -> void:
	if is_online():
		_remote_finished.rpc(on)


@rpc("any_peer", "reliable")
func _remote_finished(on: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	var p: CharacterBody3D = remotes.get(id)
	if p == null or not is_instance_valid(p):
		return
	p.visible = not on
	p.collision_layer = 0 if on else 1
	p.collision_mask = 0 if on else 1


# --- announcements -----------------------------------------------------------------------------

func announce(text: String) -> void:
	if is_online():
		_announce.rpc(text)


@rpc("any_peer", "reliable")
func _announce(text: String) -> void:
	announcement.emit(text)


# --- movement sync -----------------------------------------------------------------------------

func _send_my_state() -> void:
	var p := local_player()
	if p == null:
		return
	var model_yaw := 0.0
	var model := p.get("model") as Node3D
	if model != null:
		model_yaw = model.global_rotation.y
	_receive_state.rpc(p.global_position, model_yaw, p.velocity, bool(p.get("seated")))


@rpc("any_peer", "unreliable_ordered")
func _receive_state(pos: Vector3, model_yaw: float, vel: Vector3, seated: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not remotes.has(id):
		return
	_targets[id] = {"pos": pos, "yaw": model_yaw, "vel": vel, "seated": seated}


func _apply_remote_states(delta: float) -> void:
	var k := 1.0 - exp(-SMOOTHING * delta)
	for id: int in remotes:
		var p: CharacterBody3D = remotes[id]
		if not is_instance_valid(p) or not _targets.has(id):
			continue
		var tg: Dictionary = _targets[id]
		p.global_position = p.global_position.lerp(tg["pos"], k)
		p.velocity = tg.get("vel", Vector3.ZERO)  # drives the walk animation
		var model := p.get("model") as Node3D
		if model != null and tg.has("yaw"):
			model.global_rotation.y = lerp_angle(model.global_rotation.y, tg["yaw"], k)


# --- spawn points ------------------------------------------------------------------------------

## Order of preference: a level's own markers, then Glass Room observer seats,
## then a row next to the existing player (Exit Room).
func _spawn_points() -> Array[Transform3D]:
	var points: Array[Transform3D] = []
	_spawn_names = []
	var markers := _level.find_children("Spawn_*", "Marker3D", true, false)
	markers.sort_custom(func(a: Node, b: Node) -> bool: return a.name < b.name)
	for m in markers:
		points.append((m as Marker3D).global_transform)
		_spawn_names.append(String(m.name))

	if points.is_empty():
		for n in _level.find_children("*", "Node3D", true, false):
			if "observer_spawns" in n and not (n.get("observer_spawns") as Array).is_empty():
				var base_y := local_player().global_position.y
				for t: Transform3D in n.get("observer_spawns"):
					t.origin.y = base_y
					points.append(t)
				break

	if points.is_empty():
		# Exit Room: the generator lists 9 positions in the start room.
		for n in _level.find_children("*", "Node3D", true, false):
			if "spawn_points" in n and not (n.get("spawn_points") as Array).is_empty():
				var facing := local_player().global_transform.basis
				for v: Vector3 in n.get("spawn_points"):
					points.append(Transform3D(facing, v))
				break

	if points.is_empty():
		var base := local_player().global_transform
		for i in 4:
			var t := base
			t.origin += base.basis.x * 1.5 * i
			points.append(t)
	return points
