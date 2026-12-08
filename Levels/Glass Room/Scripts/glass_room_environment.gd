class_name GlassRoomEnvironment
extends Node3D
## The Glass Room greybox (milestone M5): observation room, glass wall, performer room, lighting, doors, audio buses.
## Built in code from the constants below (all greybox targets from DESIGN.md 1.1, tunable in one place).
##
## Coordinates: the glass is the plane z = 0. The performer room is z < 0, the observation room z > 0.
## The performer faces +Z (toward the observers).
##
## No gameplay here: later milestones read the markers (spawns, transit points, zone bounds) and the audio buses.
## Run this scene (F6) to walk around the observation room with a mannequin standing in the performer zone.

# --- dimensions (metres) ---------------------------------------------------------------------------------------
const OBS_SIZE := Vector3(8.0, 3.2, 6.0)       # observation room: x width, height, z depth
const PERF_SIZE := Vector3(6.0, 3.2, 5.0)      # performer room
const GLASS_WIDTH := 6.0
const GLASS_HEIGHT := 2.9
const SILL_HEIGHT := 0.05
const GLASS_THICKNESS := 0.04
const FRAME_BAR_WIDTH := 0.08
const WALL_THICKNESS := 0.2
const ZONE_SIZE := Vector2(4.0, 3.5)           # performer zone, x by z
const ZONE_GLASS_GAP := 0.5                    # free floor between the glass and the zone
const OBSERVER_MIN_DIST := 1.0                 # standing zone, distance from the glass
const OBSERVER_MAX_DIST := 5.0
const OBSERVER_EYE_HEIGHT := 1.6

## Collision layer for the glass (in addition to layer 1, which blocks bodies and the camera arm).
const GLASS_LAYER_BIT := 1 << 9   # layer 10

@export var spawn_preview_player := true

var glass_body: StaticBody3D
var performer_zone_rect: Rect2            # in x/z, performer room
var observer_zone_rect: Rect2             # in x/z, observation room
var performer_spawn: Transform3D
var observer_spawns: Array[Transform3D] = []
var performer_transit_out: Transform3D     # outside the observation room door (fade point)
var performer_transit_in: Transform3D      # inside the performer room door
var preview_player: Node3D

var _wall_mat: Material
var _obs_mat: StandardMaterial3D


func _ready() -> void:
	GlassRoomAudio.ensure_buses()
	_make_materials()
	_build_environment()
	_build_observation_room()
	_build_glass_wall()
	_build_performer_room()
	_build_lights()
	_build_doors()
	_build_markers()
	if spawn_preview_player:
		_spawn_preview()
	if NetPlayers.is_online():
		var net := GlassRoomNet.new()
		net.name = "GlassRoomNet"   # RPCs find it by path, so every machine must use the same name
		add_child(net)


## Observer standing points used by the visibility test: a grid over the standing zone.
func observer_sample_points(step: float = 1.0) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var r := observer_zone_rect
	var x := r.position.x
	while x <= r.end.x + 0.001:
		var z := r.position.y
		while z <= r.end.y + 0.001:
			out.append(Vector3(x, OBSERVER_EYE_HEIGHT, z))
			z += step
		x += step
	return out


func is_in_performer_zone(p: Vector3) -> bool:
	return performer_zone_rect.has_point(Vector2(p.x, p.z))


# --- construction ----------------------------------------------------------------------------------------------

func _make_materials() -> void:
	var sm := ShaderMaterial.new()
	sm.shader = load("res://assets/glass_room/materials/grid_wall.gdshader")
	_wall_mat = sm
	_obs_mat = StandardMaterial3D.new()
	_obs_mat.albedo_color = Color(0.16, 0.17, 0.19)
	_obs_mat.roughness = 0.9


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.01, 0.015)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.ambient_light_energy = 0.08
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	we.name = "WorldEnvironment"
	add_child(we)


func _build_observation_room() -> void:
	var root := _group("ObservationRoom")
	var w := OBS_SIZE.x
	var h := OBS_SIZE.y
	var d := OBS_SIZE.z
	_box(root, "Floor", Vector3(w, 0.1, d), Vector3(0, -0.05, d * 0.5), _obs_mat)
	_box(root, "Ceiling", Vector3(w, 0.1, d), Vector3(0, h + 0.05, d * 0.5), _obs_mat)
	_box(root, "BackWall", Vector3(w, h, WALL_THICKNESS), Vector3(0, h * 0.5, d + WALL_THICKNESS * 0.5), _obs_mat)
	_box(root, "WallLeft", Vector3(WALL_THICKNESS, h, d), Vector3(-w * 0.5 - WALL_THICKNESS * 0.5, h * 0.5, d * 0.5), _obs_mat)
	_box(root, "WallRight", Vector3(WALL_THICKNESS, h, d), Vector3(w * 0.5 + WALL_THICKNESS * 0.5, h * 0.5, d * 0.5), _obs_mat)
	# front wall pieces beside the glass (observation room is wider than the glass)
	var side := (w - GLASS_WIDTH) * 0.5
	for s in [-1.0, 1.0]:
		_box(root, "FrontWall%s" % ("L" if s < 0 else "R"), Vector3(side, h, WALL_THICKNESS),
			Vector3(s * (GLASS_WIDTH * 0.5 + side * 0.5), h * 0.5, 0.0), _obs_mat)
	# The standing zone spans the glass width: from the room's side strips beside the glass (x beyond +-3 m) the side
	# walls of the performer room hide the far corners of the performer zone at close range (measured in the M5 test).
	observer_zone_rect = Rect2(-GLASS_WIDTH * 0.5, OBSERVER_MIN_DIST, GLASS_WIDTH, OBSERVER_MAX_DIST - OBSERVER_MIN_DIST)


func _build_glass_wall() -> void:
	var root := _group("GlassWall")
	var h := OBS_SIZE.y
	# header above the glass
	_box(root, "Header", Vector3(GLASS_WIDTH, h - GLASS_HEIGHT, WALL_THICKNESS), Vector3(0, (GLASS_HEIGHT + h) * 0.5, 0), _obs_mat)
	# sill
	var sill_mat := StandardMaterial3D.new()
	sill_mat.albedo_color = Color(0.08, 0.08, 0.09)
	sill_mat.metallic = 0.6
	sill_mat.roughness = 0.4
	_box(root, "Sill", Vector3(GLASS_WIDTH, SILL_HEIGHT, WALL_THICKNESS), Vector3(0, SILL_HEIGHT * 0.5, 0), sill_mat)
	# frame bars only at the far left and right; nothing crosses the performer zone
	for s in [-1.0, 1.0]:
		_box(root, "FrameBar%s" % ("L" if s < 0 else "R"), Vector3(FRAME_BAR_WIDTH, GLASS_HEIGHT, WALL_THICKNESS),
			Vector3(s * (GLASS_WIDTH * 0.5 - FRAME_BAR_WIDTH * 0.5), GLASS_HEIGHT * 0.5, 0), sill_mat)
	# the glass pane: nearly clear, slight edge tint, very low reflectivity
	var glass_mat := StandardMaterial3D.new()
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.albedo_color = Color(0.75, 0.88, 0.9, 0.06)
	glass_mat.roughness = 0.05
	glass_mat.metallic_specular = 0.08
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass_mat.rim_enabled = true
	glass_mat.rim = 0.15
	glass_mat.rim_tint = 0.8
	var pane_w := GLASS_WIDTH - FRAME_BAR_WIDTH * 2.0
	var pane_h := GLASS_HEIGHT - SILL_HEIGHT
	glass_body = StaticBody3D.new()
	glass_body.name = "Glass"
	glass_body.collision_layer = 1 | GLASS_LAYER_BIT
	glass_body.position = Vector3(0, SILL_HEIGHT + pane_h * 0.5, 0)
	glass_body.add_to_group(&"glass_room_glass")
	root.add_child(glass_body)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(pane_w, pane_h, GLASS_THICKNESS)
	mi.mesh = bm
	mi.material_override = glass_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass_body.add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = bm.size
	cs.shape = shape
	glass_body.add_child(cs)


func _build_performer_room() -> void:
	var root := _group("PerformerRoom")
	var w := PERF_SIZE.x
	var h := PERF_SIZE.y
	var d := PERF_SIZE.z
	_box(root, "Floor", Vector3(w, 0.1, d), Vector3(0, -0.05, -d * 0.5), _wall_mat)
	_box(root, "Ceiling", Vector3(w, 0.1, d), Vector3(0, h + 0.05, -d * 0.5), _wall_mat)
	_box(root, "BackWall", Vector3(w, h, WALL_THICKNESS), Vector3(0, h * 0.5, -d - WALL_THICKNESS * 0.5), _wall_mat)
	_box(root, "WallLeft", Vector3(WALL_THICKNESS, h, d), Vector3(-w * 0.5 - WALL_THICKNESS * 0.5, h * 0.5, -d * 0.5), _wall_mat)
	_box(root, "WallRight", Vector3(WALL_THICKNESS, h, d), Vector3(w * 0.5 + WALL_THICKNESS * 0.5, h * 0.5, -d * 0.5), _wall_mat)
	# performer zone and its subtle floor line
	var zx := ZONE_SIZE.x
	var zz := ZONE_SIZE.y
	var z0 := -ZONE_GLASS_GAP - zz
	performer_zone_rect = Rect2(-zx * 0.5, z0, zx, zz)
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.62, 0.6, 0.52)
	line_mat.roughness = 0.9
	var t := 0.03
	var cz := z0 + zz * 0.5
	_mesh_only(root, "ZoneLineFront", Vector3(zx, 0.004, t), Vector3(0, 0.002, -ZONE_GLASS_GAP), line_mat)
	_mesh_only(root, "ZoneLineBack", Vector3(zx, 0.004, t), Vector3(0, 0.002, z0), line_mat)
	_mesh_only(root, "ZoneLineL", Vector3(t, 0.004, zz), Vector3(-zx * 0.5, 0.002, cz), line_mat)
	_mesh_only(root, "ZoneLineR", Vector3(t, 0.004, zz), Vector3(zx * 0.5, 0.002, cz), line_mat)


func _build_lights() -> void:
	var root := _group("Lights")
	var zone_center := Vector3(0, 0.9, performer_zone_rect.get_center().y)
	# stage key: soft, even, above-front (on the performer side of the glass), no hard shadows over the hands
	var key := SpotLight3D.new()
	key.name = "StageKey"
	key.light_color = Color(1.0, 0.96, 0.9)
	key.light_energy = 6.0
	key.spot_range = 7.0
	key.spot_angle = 55.0
	key.spot_angle_attenuation = 0.6
	key.light_size = 0.6
	key.shadow_enabled = true
	key.shadow_blur = 3.0
	root.add_child(key)
	key.position = Vector3(0, 3.05, -0.35)
	key.look_at_from_position(key.position, zone_center)
	var fill := OmniLight3D.new()
	fill.name = "StageFill"
	fill.light_color = Color(0.9, 0.92, 1.0)
	fill.light_energy = 0.6
	fill.omni_range = 5.0
	fill.position = Vector3(0, 2.6, -1.0)
	root.add_child(fill)
	# two cool rim lights from behind to separate the silhouette
	for s in [-1.0, 1.0]:
		var rim := SpotLight3D.new()
		rim.name = "StageRim%s" % ("L" if s < 0 else "R")
		rim.light_color = Color(0.55, 0.72, 1.0)
		rim.light_energy = 4.0
		rim.spot_range = 6.0
		rim.spot_angle = 35.0
		root.add_child(rim)
		rim.position = Vector3(s * 2.7, 2.9, -PERF_SIZE.z + 0.3)
		rim.look_at_from_position(rim.position, zone_center + Vector3(0, 0.4, 0))
	# observation room: dim, cold, low practicals
	for i in 3:
		var p := OmniLight3D.new()
		p.name = "ObsPractical%d" % i
		p.light_color = Color(0.55, 0.65, 0.8)
		p.light_energy = 0.25
		p.omni_range = 3.0
		p.position = Vector3(-3.0 + i * 3.0, 2.9, OBS_SIZE.z - 0.5)
		root.add_child(p)


func _build_doors() -> void:
	# D14: fade/teleport first; the doors are closed set dressing that marks where the performer leaves and enters.
	var root := _group("Doors")
	var door_scene := load("res://assets/the_exit_room/doors/door_standard.glb") as PackedScene
	var obs_door := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(OBS_SIZE.x * 0.5, 0.0, OBS_SIZE.z - 1.2))
	var perf_door := Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(PERF_SIZE.x * 0.5, 0.0, -PERF_SIZE.z + 0.9))
	for pair in [["ObservationDoor", obs_door], ["PerformerDoor", perf_door]]:
		var holder := Node3D.new()
		holder.name = pair[0]
		holder.transform = pair[1]
		root.add_child(holder)
		if door_scene != null:
			holder.add_child(door_scene.instantiate())
	# where the performer is placed while out of sight, and where they appear in the performer room
	performer_transit_out = Transform3D(Basis(), obs_door.origin + Vector3(-0.8, 0, 0))
	performer_transit_in = Transform3D(Basis(), perf_door.origin + Vector3(-0.8, 0, 0))


func _build_markers() -> void:
	var c := performer_zone_rect.get_center()
	performer_spawn = Transform3D(Basis(), Vector3(c.x, 0.0, c.y))   # identity basis faces +Z: toward the glass
	observer_spawns.clear()
	var facing := Basis(Vector3.UP, PI)   # observers face -Z, toward the glass
	for x in [-1.5, -0.5, 0.5, 1.5]:
		observer_spawns.append(Transform3D(facing, Vector3(x, 0.0, 3.5)))


func _spawn_preview() -> void:
	var mannequin := (load("res://Player/character_base.tscn") as PackedScene).instantiate() as Node3D
	mannequin.name = "PerformerMannequin"
	mannequin.transform = performer_spawn
	add_child(mannequin)
	preview_player = (load("res://Player/player.tscn") as PackedScene).instantiate() as Node3D
	preview_player.transform = observer_spawns[1]
	preview_player.position.y = 1.0
	add_child(preview_player)


# --- helpers ---------------------------------------------------------------------------------------------------

func _group(n: String) -> Node3D:
	var g := Node3D.new()
	g.name = n
	add_child(g)
	return g


func _box(parent: Node3D, n: String, size: Vector3, pos: Vector3, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = n
	body.position = pos
	parent.add_child(body)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	return body


func _mesh_only(parent: Node3D, n: String, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
