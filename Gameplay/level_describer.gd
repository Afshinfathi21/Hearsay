class_name LevelDescriber
extends Node3D
## A framed board on a wall: the level's name, what it is about, and a top-down floor plan.
## The plan is drawn from the level's own colliders, so it also works for the generated Exit Room:
##   dark = nothing, grey = floor, white = wall/door, green dot = where you started.
## The board is only a local visual: every player hangs their own.

const GRID := 64
const PLAN_PIXELS := 384
const PLAN_METERS := 1.5
const WALL_RAY_HEIGHT := 1.0

const COLOR_VOID := Color(0.06, 0.07, 0.09)
const COLOR_FLOOR := Color(0.32, 0.36, 0.43)
const COLOR_WALL := Color(0.96, 0.96, 0.99)
const COLOR_YOU := Color(0.2, 1.0, 0.35)


func build(level: Node3D, title: String, body: String, layout := "text") -> void:
	if layout == "map":
		# The footprint comes straight from the generator's room list: no raycasts, so EVERY room is
		# on the plan, wherever the player is looking. Wait until the building exists.
		var waited := 0.0
		var generator := _find_generator(level)
		while generator == null and waited < 20.0:
			await get_tree().create_timer(0.25).timeout
			waited += 0.25
			if not is_instance_valid(level):
				return
			generator = _find_generator(level)
		if generator != null:
			_make_building_map(generator, title, body)
		return
	# let the physics server register the level's colliders first
	for i in 3:
		await get_tree().physics_frame
	var cam := get_viewport().get_camera_3d()
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if cam == null or player == null:
		return
	var space := level.get_world_3d().direct_space_state
	var exclude := _body_rids()

	var placement := _pick_wall(space, cam, exclude)
	var plan := _draw_plan(space, level, player.global_position, exclude)
	_make_board(placement, plan, title, body)


# ------------------------------------------------------------------ where to hang it

func _pick_wall(space: PhysicsDirectSpaceState3D, cam: Camera3D, exclude: Array[RID]) -> Transform3D:
	var origin := cam.global_position
	var forward := -cam.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD

	var best_score := -1.0
	var best_pos := Vector3.ZERO
	var best_normal := Vector3.ZERO
	for k in 32:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 32.0)
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 14.0)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty() or absf(hit["normal"].y) > 0.4:
			continue
		if "door" in String((hit["collider"] as Node).name).to_lower():
			continue   # never hang a board on a door
		var dist: float = origin.distance_to(hit["position"])
		if dist < 1.8:
			continue
		var score := minf(dist, 9.0) + 4.0 * maxf(dir.dot(forward), 0.0)
		if score > best_score:
			best_score = score
			best_pos = hit["position"]
			best_normal = hit["normal"]

	if best_score < 0.0:
		# no suitable wall: a free-standing board in front of the player, turned towards them
		best_normal = -forward
		best_pos = origin + forward * 3.0
	best_normal.y = 0.0
	best_normal = best_normal.normalized()
	var basis := Basis.looking_at(-best_normal, Vector3.UP)   # the board's front (+Z) faces away from the wall
	return Transform3D(basis, best_pos + best_normal * 0.04)


func _body_rids() -> Array[RID]:
	var rids: Array[RID] = []
	for group in ["player", "remote_player"]:
		for n in get_tree().get_nodes_in_group(group):
			if n is CollisionObject3D:
				rids.append((n as CollisionObject3D).get_rid())
	return rids


# ------------------------------------------------------------------ the floor plan

func _draw_plan(space: PhysicsDirectSpaceState3D, level: Node3D, you: Vector3, exclude: Array[RID]) -> ImageTexture:
	var area := _level_area(level, you)
	var cell := maxf(area.size.x, area.size.y) / GRID
	var img := Image.create_empty(GRID, GRID, false, Image.FORMAT_RGBA8)
	img.fill(COLOR_VOID)

	for gz in GRID:
		for gx in GRID:
			var x := area.position.x + (gx + 0.5) * cell
			var z := area.position.y + (gz + 0.5) * cell
			var color := COLOR_VOID
			var down := PhysicsRayQueryParameters3D.create(Vector3(x, 1.2, z), Vector3(x, -1.8, z))
			down.exclude = exclude
			if not space.intersect_ray(down).is_empty():
				color = COLOR_FLOOR
			if _wall_in_cell(space, x, z, cell, exclude):
				color = COLOR_WALL
			img.set_pixel(gx, gz, color)

	var yx := clampi(int((you.x - area.position.x) / cell), 1, GRID - 2)
	var yz := clampi(int((you.z - area.position.y) / cell), 1, GRID - 2)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			img.set_pixel(yx + dx, yz + dz, COLOR_YOU)

	img.resize(PLAN_PIXELS, PLAN_PIXELS, Image.INTERPOLATE_NEAREST)
	return ImageTexture.create_from_image(img)


func _wall_in_cell(space: PhysicsDirectSpaceState3D, x: float, z: float, cell: float, exclude: Array[RID]) -> bool:
	var h := cell * 0.5
	for ends in [[Vector3(x - h, WALL_RAY_HEIGHT, z), Vector3(x + h, WALL_RAY_HEIGHT, z)],
			[Vector3(x, WALL_RAY_HEIGHT, z - h), Vector3(x, WALL_RAY_HEIGHT, z + h)]]:
		var q := PhysicsRayQueryParameters3D.create(ends[0], ends[1])
		q.exclude = exclude
		if not space.intersect_ray(q).is_empty():
			return true
	return false


## Square area (x, z) covering the level's geometry; falls back to 40 m around the player.
func _level_area(level: Node3D, you: Vector3) -> Rect2:
	var have := false
	var box := AABB()
	for n in level.find_children("*", "VisualInstance3D", true, false):
		var vi := n as VisualInstance3D
		if vi is Light3D or not vi.is_visible_in_tree():
			continue
		var a := vi.global_transform * vi.get_aabb()
		if a.size.x > 150.0 or a.size.z > 150.0 or a.size.x < 0.01:
			continue   # skip huge ground planes and empty boxes
		box = a if not have else box.merge(a)
		have = true
	var centre := Vector2(you.x, you.z)
	var half := 20.0
	if have:
		centre = Vector2(box.get_center().x, box.get_center().z)
		half = clampf(maxf(box.size.x, box.size.z) * 0.5 + 2.0, 12.0, 70.0)
	return Rect2(centre - Vector2(half, half), Vector2(half, half) * 2.0)


# ------------------------------------------------------------------ the Exit Room: building footprint

const MAP_PIXELS := 512
const MAP_METERS := 2.0

const COLOR_ROOM := Color(0.36, 0.42, 0.52)
const COLOR_COURTYARD := Color(0.12, 0.14, 0.17)
const COLOR_MAP_BG := Color(0.05, 0.06, 0.08)

const BOARD_SIZE := Vector2(2.6, 2.85)   # frame size before scaling
const BOARD_SCALE := 0.85                # 2.21 x 2.42 m: fits the 3 m interior with a stand under it
const STAND_HEIGHT := 0.45               # gap between the floor and the bottom of the board
const POST_SIZE := 0.12


func _find_generator(level: Node) -> Node:
	for n in level.find_children("*", "Node3D", true, false):
		if "room_list" in n and "rooms_per_side" in n and not (n.get("room_list") as Array).is_empty():
			return n
	return null


## A free-standing, two-sided billboard in the middle of the start room, so nothing is cut off by a wall.
## One square per room (the courtyard hole left empty). The start room is NOT marked, and doors, traps and
## the exit are NOT shown: the map is the building's shape and the room names, nothing that gives the way out away.
func _make_building_map(gen: Node, title: String, hint: String) -> void:
	var n: int = gen.get("rooms_per_side")
	var px := float(MAP_PIXELS) / n
	var img := Image.create_empty(MAP_PIXELS, MAP_PIXELS, false, Image.FORMAT_RGBA8)
	img.fill(COLOR_MAP_BG)
	var start: Vector2i = gen.get("start_room")
	var labels: Array[Dictionary] = []
	for rd in gen.get("room_list"):
		var c: Vector2i = rd.coord
		var x0 := int(c.x * px) + 4
		var y0 := int(c.y * px) + 4
		img.fill_rect(Rect2i(x0, y0, int(px) - 8, int(px) - 8), COLOR_ROOM)
		labels.append({"text": rd.label, "col": c.x, "row": c.y})
	if bool(gen.get("has_hole")):
		var h: Vector2i = gen.get("hole_room")
		if h.x >= 0:
			img.fill_rect(Rect2i(int(h.x * px) + 4, int(h.y * px) + 4, int(px) - 8, int(px) - 8), COLOR_COURTYARD)
	var tex := ImageTexture.create_from_image(img)

	# the middle of the start room's floor
	var centre: Vector3 = gen.call("get_room_floor_center", (gen.get("rooms") as Dictionary)[start])

	var root := Node3D.new()
	root.name = "Board"
	add_child(root)
	root.global_position = centre

	# the stand: two posts and a base
	var post_mat_color := Color(0.18, 0.19, 0.22)
	for sx in [-0.8, 0.8]:
		var post := MeshInstance3D.new()
		post.mesh = _box(Vector3(POST_SIZE, STAND_HEIGHT + 0.3, POST_SIZE), post_mat_color)
		post.position = Vector3(sx * BOARD_SCALE, (STAND_HEIGHT + 0.3) * 0.5, 0.0)
		root.add_child(post)
	var base := MeshInstance3D.new()
	base.mesh = _box(Vector3(2.4 * BOARD_SCALE, 0.06, 0.7), post_mat_color)
	base.position = Vector3(0, 0.03, 0)
	root.add_child(base)

	# the board itself, scaled to fit under the ceiling
	var board := Node3D.new()
	board.name = "Panel"
	board.scale = Vector3.ONE * BOARD_SCALE
	board.position = Vector3(0, STAND_HEIGHT + BOARD_SIZE.y * BOARD_SCALE * 0.5, 0)
	root.add_child(board)

	var frame := MeshInstance3D.new()
	frame.mesh = _box(Vector3(BOARD_SIZE.x, BOARD_SIZE.y, 0.12), Color(0.30, 0.20, 0.12))
	board.add_child(frame)

	# the same face on both sides, so it reads from anywhere in the room
	for side in 2:
		var face := Node3D.new()
		face.name = "Face%d" % side
		face.rotation.y = PI * side
		board.add_child(face)
		_fill_map_face(face, tex, n, labels, title, hint)


func _fill_map_face(face: Node3D, tex: ImageTexture, n: int, labels: Array[Dictionary], title: String, hint: String) -> void:
	var backing := MeshInstance3D.new()
	backing.mesh = _box(Vector3(2.44, 2.69, 0.02), COLOR_MAP_BG)
	backing.position = Vector3(0, 0.0, 0.065)
	face.add_child(backing)

	var sprite := Sprite3D.new()
	sprite.texture = tex
	sprite.pixel_size = MAP_METERS / MAP_PIXELS
	sprite.shaded = false
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.position = Vector3(0, -0.06, 0.08)
	face.add_child(sprite)

	face.add_child(_label(title, 44, Vector3(0, 1.36, 0.08), 1400, HORIZONTAL_ALIGNMENT_CENTER, Color(1.0, 0.82, 0.35)))
	face.add_child(_label(hint, 20, Vector3(0, -1.1, 0.08), 1500, HORIZONTAL_ALIGNMENT_CENTER, Color(0.78, 0.82, 0.9)))
	face.add_child(_label("N", 30, Vector3(1.12, 1.12, 0.08), 100, HORIZONTAL_ALIGNMENT_CENTER, Color(0.9, 0.9, 1.0)))

	var cell_m := MAP_METERS / n
	for l in labels:
		var pos := Vector3(-MAP_METERS * 0.5 + (l["col"] + 0.5) * cell_m, -0.06 + MAP_METERS * 0.5 - (l["row"] + 0.5) * cell_m, 0.09)
		face.add_child(_label(str(l["text"]), 22, pos + Vector3(0, 0.05, 0), 200, HORIZONTAL_ALIGNMENT_CENTER, Color(0.97, 0.98, 1.0)))


# ------------------------------------------------------------------ the board itself

func _make_board(placement: Transform3D, plan: ImageTexture, title: String, body: String) -> void:
	var root := Node3D.new()
	root.name = "Board"
	add_child(root)
	root.global_transform = placement

	var frame := MeshInstance3D.new()
	frame.mesh = _box(Vector3(3.3, 1.95, 0.06), Color(0.30, 0.20, 0.12))
	frame.position.z = 0.03
	root.add_child(frame)
	var backing := MeshInstance3D.new()
	backing.mesh = _box(Vector3(3.14, 1.79, 0.02), Color(0.04, 0.05, 0.07))
	backing.position.z = 0.065
	root.add_child(backing)

	var sprite := Sprite3D.new()
	sprite.texture = plan
	sprite.pixel_size = PLAN_METERS / PLAN_PIXELS
	sprite.shaded = false
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.position = Vector3(-0.8, 0.02, 0.08)
	root.add_child(sprite)

	root.add_child(_label("FLOOR PLAN   (GREEN = YOU)", 20, Vector3(-0.8, -0.82, 0.08), 700, HORIZONTAL_ALIGNMENT_CENTER, Color(0.7, 0.75, 0.85)))
	root.add_child(_label(title, 52, Vector3(0.08, 0.86, 0.08), 900, HORIZONTAL_ALIGNMENT_LEFT, Color(1.0, 0.82, 0.35)))
	root.add_child(_label(body, 28, Vector3(0.08, 0.66, 0.08), 900, HORIZONTAL_ALIGNMENT_LEFT, Color(0.92, 0.94, 0.98)))


func _box(size: Vector3, color: Color) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	m.material = mat
	return m


func _label(text: String, font_size: int, pos: Vector3, width_px: int, align: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = font_size
	l.pixel_size = 0.0016
	l.width = width_px
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = align as HorizontalAlignment
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.shaded = false
	l.double_sided = false
	l.modulate = color
	l.outline_size = 4
	l.position = pos
	return l
