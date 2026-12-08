extends SceneTree
## Milestone M5: the Glass Room environment. Geometry, the glass, the visibility of the performer's hands and feet
## from every observer standing spot (rays that ignore only the glass), lights, doors, markers and audio buses.
## Run with: godot --headless --path . --script res://tests/glass_room_environment_test.gd

var passed := 0
var failed := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := (load("res://Levels/Glass Room/Scenes/glass_room.tscn") as PackedScene).instantiate() as GlassRoomEnvironment
	scene.spawn_preview_player = false
	root.add_child(scene)
	for i in 3:
		await physics_frame

	# --- layout ---
	_check(is_equal_approx(GlassRoomEnvironment.GLASS_WIDTH, 6.0) and is_equal_approx(GlassRoomEnvironment.GLASS_HEIGHT, 2.9), "glass is 6.0 x 2.9 m")
	var zr := scene.performer_zone_rect
	_check(is_equal_approx(zr.size.x, 4.0) and is_equal_approx(zr.size.y, 3.5), "performer zone is 4.0 x 3.5 m")
	_check(zr.end.y <= 0.0 and zr.position.y >= -GlassRoomEnvironment.PERF_SIZE.z and absf(zr.position.x) <= GlassRoomEnvironment.PERF_SIZE.x * 0.5, "performer zone lies inside the performer room")
	_check(absf(zr.position.x) <= GlassRoomEnvironment.GLASS_WIDTH * 0.5 - GlassRoomEnvironment.FRAME_BAR_WIDTH, "no frame bar crosses the performer zone")
	_check(scene.is_in_performer_zone(scene.performer_spawn.origin), "performer spawn is inside the zone")
	_check(scene.performer_spawn.basis.z.dot(Vector3.BACK) > 0.99, "performer spawn faces the glass (+Z)")
	_check(scene.observer_spawns.size() >= 4, "at least 4 observer spawns")
	var obs_ok := true
	for t in scene.observer_spawns:
		obs_ok = obs_ok and t.origin.z > 0.0 and scene.observer_zone_rect.has_point(Vector2(t.origin.x, t.origin.z)) and t.basis.z.dot(Vector3.FORWARD) > 0.99
	_check(obs_ok, "observer spawns are in the standing zone, facing the glass")
	_check(scene.performer_transit_out.origin.z > 0.0 and scene.performer_transit_in.origin.z < 0.0, "transit points: one beside each door, one per room")
	_check(scene.find_child("ObservationDoor", true, false) != null and scene.find_child("PerformerDoor", true, false) != null, "both doors exist")

	# --- glass ---
	var space := scene.get_world_3d().direct_space_state
	var glass := scene.glass_body
	_check(glass != null and glass.collision_layer & 1 != 0, "glass blocks bodies and the camera arm (layer 1)")
	var hit := _ray(space, Vector3(0, 1.0, 2.0), Vector3(0, 1.0, -2.0), [])
	_check(not hit.is_empty() and hit.collider == glass, "a ray from the observers to the performer hits the glass first")
	var glass_bottom := glass.position.y - (GlassRoomEnvironment.GLASS_HEIGHT - GlassRoomEnvironment.SILL_HEIGHT) * 0.5
	_check(glass_bottom <= 0.06, "the glass starts at floor level (bottom at %.3f m)" % glass_bottom)
	var gm := (glass.get_child(0) as MeshInstance3D).material_override as StandardMaterial3D
	_check(gm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and gm.albedo_color.a <= 0.1, "glass is nearly clear (alpha %.2f)" % gm.albedo_color.a)

	# --- visibility: hands and feet from every observer spot ---
	var targets: Array[Vector3] = []
	var cx := zr.get_center().x
	for zf in [0.1, 0.5, 0.9]:
		for xf in [0.1, 0.5, 0.9]:
			var base := Vector3(zr.position.x + zr.size.x * xf, 0.0, zr.position.y + zr.size.y * zf)
			targets.append(base + Vector3(0, 0.06, 0))            # feet
			targets.append(base + Vector3(-0.45, 1.0, 0.25))      # hand at the hip
			targets.append(base + Vector3(0.45, 1.5, 0.25))       # hand at the chest
			targets.append(base + Vector3(0.3, 2.15, 0.1))        # raised hand
	var spots := scene.observer_sample_points(0.5)
	var blocked := 0
	var first_block := ""
	for eye in spots:
		for tgt in targets:
			var h := _ray(space, eye, tgt, [glass.get_rid()])
			if not h.is_empty():
				blocked += 1
				if first_block == "":
					first_block = "%s -> %s blocked by %s" % [eye, tgt, h.collider.name]
	_check(blocked == 0, "hands and feet visible from all %d observer spots (%d rays, %d blocked) %s" % [spots.size(), spots.size() * targets.size(), blocked, first_block])
	# crouched observer too
	var low_blocked := 0
	for eye in scene.observer_sample_points(1.0):
		for tgt in targets:
			if not _ray(space, eye - Vector3(0, 0.6, 0), tgt, [glass.get_rid()]).is_empty():
				low_blocked += 1
	_check(low_blocked == 0, "also visible from crouched observer eyes (%d blocked)" % low_blocked)

	# --- the rooms are closed: no ray from inside escapes ---
	var escapes := 0
	for dir in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK, Vector3.UP, Vector3.DOWN]:
		for origin in [Vector3(0, 1.2, 3.0), Vector3(0, 1.2, -2.5)]:
			if _ray(space, origin, origin + dir * 30.0, []).is_empty():
				escapes += 1
	_check(escapes == 0, "both rooms are closed (no ray escapes)")
	var between := _ray(space, Vector3(3.5, 1.2, 1.0), Vector3(3.5, 1.2, -1.0), [])
	_check(not between.is_empty() and between.collider != glass, "the observation room is walled beside the glass")

	# --- lights ---
	_check(scene.find_child("StageKey", true, false) is SpotLight3D, "stage key light")
	_check(scene.find_child("StageRimL", true, false) is SpotLight3D and scene.find_child("StageRimR", true, false) is SpotLight3D, "two rim lights")
	var key := scene.find_child("StageKey", true, false) as SpotLight3D
	var aim := -key.global_transform.basis.z
	_check(key.global_position.z < 0.0 and aim.dot((Vector3(0, 0.9, zr.get_center().y) - key.global_position).normalized()) > 0.99, "key light sits on the stage side and aims at the zone")
	var stage_e := key.light_energy
	var obs_max := 0.0
	for n in scene.find_children("ObsPractical*", "OmniLight3D", true, false):
		obs_max = maxf(obs_max, (n as OmniLight3D).light_energy)
	_check(obs_max > 0.0 and obs_max < stage_e * 0.1, "observation room is dim compared with the stage")

	# --- audio buses ---
	var o := AudioServer.get_bus_index(GlassRoomAudio.OBSERVATION)
	var p := AudioServer.get_bus_index(GlassRoomAudio.PERFORMER)
	var g := AudioServer.get_bus_index(GlassRoomAudio.THROUGH_GLASS)
	_check(o != -1 and p != -1 and g != -1, "three Glass Room buses exist")
	_check(AudioServer.get_bus_send(g) == GlassRoomAudio.OBSERVATION, "through-glass bus feeds the observation bus")
	_check(AudioServer.get_bus_effect_count(g) == 1 and AudioServer.get_bus_effect(g, 0) is AudioEffectLowPassFilter, "through-glass bus is low-passed")
	_check(AudioServer.get_bus_send(p) == &"Master" and AudioServer.get_bus_send(o) == &"Master", "performer and observation buses go to Master")
	var count := AudioServer.bus_count
	GlassRoomAudio.ensure_buses()
	_check(AudioServer.bus_count == count and AudioServer.get_bus_effect_count(g) == 1, "creating the buses twice changes nothing")
	_check(GlassRoomAudio.observation_room_bus(true) == &"" and GlassRoomAudio.performer_room_bus(true) == GlassRoomAudio.PERFORMER, "the performer hears no observation-room sound")
	_check(GlassRoomAudio.performer_room_bus(false) == GlassRoomAudio.THROUGH_GLASS, "observers hear the stage through the glass")

	scene.queue_free()
	await process_frame

	# --- preview scene builds with a real player ---
	var preview := (load("res://Levels/Glass Room/Scenes/glass_room.tscn") as PackedScene).instantiate() as GlassRoomEnvironment
	root.add_child(preview)
	for i in 60:
		await physics_frame
	var pp := preview.preview_player
	_check(pp != null and pp.global_position.z > 0.0 and pp.global_position.y > -0.2 and pp.global_position.y < 1.2, "preview player stands in the observation room (y %.2f)" % (pp.global_position.y if pp else -99.0))
	_check(preview.find_child("PerformerMannequin", true, false) != null, "a mannequin stands in the performer zone")
	# walk the player into the glass and confirm it stops
	var body := pp as CharacterBody3D
	var at_glass := Transform3D(Basis(), Vector3(0, body.global_position.y, 0.6))
	_check(body.test_move(at_glass, Vector3(0, 0, -1.2)), "the player cannot walk through the glass")
	var beside := Transform3D(Basis(), Vector3(3.5, body.global_position.y, 0.6))
	_check(body.test_move(beside, Vector3(0, 0, -1.2)), "the player cannot walk through the wall beside the glass")

	print("\nglass_room_environment_test: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, exclude: Array) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = exclude
	return space.intersect_ray(q)


func _check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("  ok   ", what)
	else:
		failed += 1
		print("  FAIL ", what)
