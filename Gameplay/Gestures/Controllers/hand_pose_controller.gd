class_name HandPoseController
extends RefCounted
## Shows the right hand shape for each hand and morphs smoothly between shapes.
## character_base.glb has no finger bones, so each hand is one mesh whose shapes (relaxed, open, fist, point, two...five
## fingers, thumbs up) are Godot blend shapes (see Data/hand_shape_data.gd), attached to the Hand bone. Changing the shape
## moves the blend weights with a critically damped spring, so fingers curl and open instead of popping. The baked-in
## mitten hands of the character mesh are hidden at runtime by collapsing their vertices to the wrist; the character file
## itself is never changed.

## GesturePose.Hand value -> shape name (ONE shares the POINT shape).
const SHAPE := ["Relaxed", "Open", "Fist", "Point", "Point", "Two", "Three", "Four", "Five", "ThumbsUp"]
## Seconds a hand takes to change shape (spring smooth time).
const MORPH_TIME := 0.09

var skel: Skeleton3D
var valid := false
var data: HandShapeData
var _instances: Array = [null, null]               # side -> MeshInstance3D
var _target: Array[int] = [0, 0]                   # side -> shape index (0 = base shape "Relaxed")
var _weights: Array = [PackedFloat32Array(), PackedFloat32Array()]
var _velocity: Array = [PackedFloat32Array(), PackedFloat32Array()]
var _scale := 1.0
var _collapsed_vertices := 0
var _chosen := [-1, -1]


func _init(skeleton: Skeleton3D, body: MeshInstance3D) -> void:
	skel = skeleton
	data = HandShapeData.load_file()
	if not data.valid:
		push_warning("HandPoseController: hand shapes are missing; hands will keep the character's own mesh.")
		return
	var material: Material = body.get_active_material(0) if body != null else null
	for side in 2:
		var prefix := "Left" if side == GesturePose.LEFT else "Right"
		var attach := BoneAttachment3D.new()
		attach.name = prefix + "HandPoses"
		attach.bone_name = prefix + "Hand"
		skel.add_child(attach)
		var inst := MeshInstance3D.new()
		inst.name = prefix + "Hand"
		inst.mesh = data.build_mesh(side)
		inst.material_override = material
		attach.add_child(inst)
		_instances[side] = inst
		_weights[side].resize(data.shapes.size() - 1)
		_velocity[side].resize(data.shapes.size() - 1)
	if body != null:
		_collapsed_vertices = _hide_original_hands(body)
	valid = true


## Choose the shape (a GesturePose.Hand value) a hand should show. The morph happens over the next frames.
func set_hand(side: int, preset: int) -> void:
	if not valid:
		return
	var idx := data.shapes.find(SHAPE[clampi(preset, 0, SHAPE.size() - 1)])
	_chosen[side] = preset
	_target[side] = maxi(idx, 0)


## Advance the morph by `delta` seconds and push the weights to the mesh.
func step(delta: float) -> void:
	if not valid:
		return
	for side in 2:
		var w: PackedFloat32Array = _weights[side]
		var v: PackedFloat32Array = _velocity[side]
		for i in w.size():
			var goal := 1.0 if (i + 1) == _target[side] else 0.0
			var r := Spring.damp(w[i], goal, v[i], MORPH_TIME, delta)
			w[i] = r.x
			v[i] = r.y
		_weights[side] = w
		_velocity[side] = v
	_push()


## Jump straight to the chosen shapes (tests, snapshots).
func snap() -> void:
	if not valid:
		return
	for side in 2:
		for i in _weights[side].size():
			_weights[side][i] = 1.0 if (i + 1) == _target[side] else 0.0
			_velocity[side][i] = 0.0
	_push()


func _push() -> void:
	for side in 2:
		var inst: MeshInstance3D = _instances[side]
		for i in _weights[side].size():
			inst.set_blend_shape_value(i, _weights[side][i])


## Exaggerates the hands (1.0 = the generated size, about 18 cm, a real adult hand).
func set_hand_scale(factor: float) -> void:
	_scale = clampf(factor, 0.5, 3.0)
	for side in 2:
		if _instances[side] != null:
			(_instances[side] as MeshInstance3D).scale = Vector3.ONE * _scale


func hand_scale() -> float:
	return _scale


## Name of the shape this hand is heading for (or showing), "" before any was chosen.
func shape_name(side: int) -> String:
	return data.shapes[_target[side]] if valid and _chosen[side] >= 0 else ""


## How much of `name` the hand currently shows, 0..1. The base shape ("Relaxed") is whatever the others leave over.
func shape_weight(side: int, shape: String) -> float:
	var idx := data.shapes.find(shape)
	if idx < 0:
		return 0.0
	if idx == 0:
		var sum := 0.0
		for w in _weights[side]:
			sum += w
		return 1.0 - sum
	return _weights[side][idx - 1]


func is_settled(side: int) -> bool:
	for i in _weights[side].size():
		var goal := 1.0 if (i + 1) == _target[side] else 0.0
		if absf(_weights[side][i] - goal) > 0.002 or absf(_velocity[side][i]) > 0.01:
			return false
	return true


func hand_mesh(side: int) -> MeshInstance3D:
	return _instances[side]


## The hand's transform in the world, computed from the skeleton pose (the mesh node itself lags the bone by a frame).
func hand_transform(side: int) -> Transform3D:
	var bone := skel.find_bone("LeftHand" if side == GesturePose.LEFT else "RightHand")
	var t := skel.global_transform * skel.get_bone_global_pose(bone)
	t.basis = t.basis.orthonormalized() * Basis.from_scale(Vector3.ONE * _scale)
	return t


## World position of the highest fingertip of the shape this hand is heading for (the tip of the longest raised finger).
func finger_tip(side: int) -> Vector3:
	var verts := data.shape_vertices(_target[side], side)
	var best := verts[0]
	for v in verts:
		if v.y > best.y:
			best = v
	return hand_transform(side) * best


## World direction the palm faces.
func palm_normal(side: int) -> Vector3:
	return (hand_transform(side).basis.orthonormalized() * Vector3(0, 0, -1)).normalized()


## World direction the thumb points (from the wrist to the outermost point of the thumb side).
func thumb_direction(side: int) -> Vector3:
	var verts := data.shape_vertices(_target[side], side)
	var sign := 1.0 if side == GesturePose.LEFT else -1.0
	var best := verts[0]
	for v in verts:
		if v.x * sign > best.x * sign:
			best = v
	var t := hand_transform(side)
	return (t * best - t.origin).normalized()


func hidden_vertex_count() -> int:
	return _collapsed_vertices


## Collapses every vertex that is mainly weighted to a Hand bone onto that bone's origin (the wrist), which makes the
## baked-in hands vanish inside the sleeves. Returns how many vertices were moved.
func _hide_original_hands(body: MeshInstance3D) -> int:
	var mesh := body.mesh as ArrayMesh
	if mesh == null or mesh.get_surface_count() < 1:
		return 0
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	if verts.is_empty() or bones.is_empty():
		return 0
	var per := bones.size() / verts.size()
	var hands := [skel.find_bone("LeftHand"), skel.find_bone("RightHand")]
	var wrist := [skel.get_bone_global_rest(hands[0]).origin, skel.get_bone_global_rest(hands[1]).origin]
	var moved := 0
	for i in verts.size():
		for side in 2:
			var w := 0.0
			for k in per:
				if bones[i * per + k] == hands[side]:
					w += weights[i * per + k]
			if w > 0.5:
				verts[i] = wrist[side]
				moved += 1
				break
	arrays[Mesh.ARRAY_VERTEX] = verts
	var material := mesh.surface_get_material(0)
	var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0
	var replaced := ArrayMesh.new()
	replaced.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	replaced.surface_set_material(0, material)
	body.mesh = replaced
	return moved
