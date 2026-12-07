extends Node3D
## A small test room for the gesture system: one real Player, the gesture layer on its character, distance markers
## on the floor to judge how readable hands and fingers are from 2 to 5 m, and a front camera (Tab) to see yourself.
## Not a game level; it exists so the controls and the poses can be tried by hand.
##
## Run this scene (F6). Tab: front camera.  The controls are listed on screen (Gameplay/Gestures/Controllers/gesture_input.gd).

const PLAYER_SCENE := "res://Player/player.tscn"

var player: Node3D
var gestures: GestureController
var gesture_input: GestureInput
var _front_camera: Camera3D
var _front_view := false


func _ready() -> void:
	_build_environment()
	_build_floor()
	var packed := load(PLAYER_SCENE) as PackedScene
	player = packed.instantiate() as Node3D
	player.position = Vector3(0.0, 1.0, 0.0)
	add_child(player)

	gestures = GestureController.new()
	player.add_child(gestures)
	gestures.setup(player.get("model"))
	gesture_input = GestureInput.new()
	gesture_input.controller = gestures
	add_child(gesture_input)

	_front_camera = Camera3D.new()
	_front_camera.fov = 50.0
	add_child(_front_camera)
	_build_help()


func _process(_delta: float) -> void:
	if _front_view and player != null:
		var model := player.get("model") as Node3D
		var forward := model.global_transform.basis.z.normalized()
		_front_camera.global_position = player.global_position + forward * 2.8 + Vector3(0.0, 0.7, 0.0)
		_front_camera.look_at(player.global_position + Vector3(0.0, 0.5, 0.0))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		_front_view = not _front_view
		_front_camera.current = _front_view
		if not _front_view:
			var cam := player.find_child("Camera3D", true, false) as Camera3D
			if cam != null:
				cam.current = true
		get_viewport().set_input_as_handled()


func _build_environment() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.10, 0.11, 0.14)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.75, 0.9)
	env.environment.ambient_light_energy = 0.6
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40.0, 150.0, 0.0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	add_child(sun)


func _build_floor() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 0.2, 60.0)
	shape.shape = box
	shape.position = Vector3(0.0, -0.1, 0.0)
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.17, 0.2)
	mesh.material_override = mat
	body.add_child(mesh)
	add_child(body)
	# distance markers straight ahead of the starting direction (the character looks along +Z)
	for metres in [2, 3, 4, 5]:
		var tag := Label3D.new()
		tag.text = "%d m" % metres
		tag.font_size = 96
		tag.pixel_size = 0.004
		tag.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		tag.position = Vector3(0.0, 0.01, float(metres))
		add_child(tag)
		var line := MeshInstance3D.new()
		var strip := BoxMesh.new()
		strip.size = Vector3(1.6, 0.01, 0.03)
		line.mesh = strip
		line.position = Vector3(0.0, 0.005, float(metres) - 0.25)
		add_child(line)


func _build_help() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var label := Label.new()
	label.text = "GESTURE SANDBOX   (Tab = front camera)\n" + GestureInput.help_text()
	label.position = Vector2(16.0, 12.0)
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	layer.add_child(label)
