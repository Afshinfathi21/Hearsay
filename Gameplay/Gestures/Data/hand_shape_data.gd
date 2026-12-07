class_name HandShapeData
extends RefCounted
## Loads assets/glass_room/models/hand_shapes.bin (made by assets/glass_room/build_hands.py): the hand shapes with the SAME
## vertex order, and builds one mesh per hand whose shapes are Godot blend shapes, so the hand can morph smoothly between
## any two poses instead of popping. (The shapes are read from this file rather than from a .glb because Godot's importer
## reorders the vertices of every mesh separately, which would break the morphing.)

const FILE := "res://assets/glass_room/models/hand_shapes.bin"

var valid := false
var shapes: Array[String] = []         # shape names; index 0 is the base shape
var vertex_count := 0
var _indices := PackedInt32Array()
var _vertices: Array[PackedVector3Array] = []
var _normals: Array[PackedVector3Array] = []


static func load_file(path: String = FILE) -> HandShapeData:
	var data := HandShapeData.new()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_warning("HandShapeData: cannot open %s" % path)
		return data
	var bytes := f.get_buffer(f.get_length())
	f.close()
	data._parse(bytes)
	return data


## Mesh for one hand. side: GesturePose.LEFT or RIGHT (the right hand is the exact mirror of the left).
## Blend shape i (0-based) is shape i + 1 of `shapes`; shape 0 is the mesh itself.
func build_mesh(side: int) -> ArrayMesh:
	if not valid:
		return null
	var mirror := side == GesturePose.RIGHT
	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_NORMALIZED
	for i in range(1, shapes.size()):
		mesh.add_blend_shape(shapes[i])
	var base := _arrays(0, mirror)
	var blends: Array = []
	for i in range(1, shapes.size()):
		# NORMALIZED mode: result = base * (1 - sum of weights) + sum of weight * shape, so the blend shapes hold the ABSOLUTE
		# positions and normals of each shape. (RELATIVE mode would need normal differences, which Godot packs as unit
		# vectors and so destroys: measured as dark patches on the palm.)
		var a := _arrays(i, mirror)
		var entry: Array = []
		entry.resize(Mesh.ARRAY_MAX)
		entry[Mesh.ARRAY_VERTEX] = a[Mesh.ARRAY_VERTEX]
		entry[Mesh.ARRAY_NORMAL] = a[Mesh.ARRAY_NORMAL]
		blends.append(entry)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, base, blends)
	return mesh


## Vertices of shape i as the game sees them (for tests and measurements).
func shape_vertices(i: int, side: int = GesturePose.LEFT) -> PackedVector3Array:
	return _arrays(i, side == GesturePose.RIGHT)[Mesh.ARRAY_VERTEX]


func _arrays(i: int, mirror: bool) -> Array:
	var v := _vertices[i]
	var n := _normals[i]
	# The file holds counter-clockwise triangles (trimesh / glTF). Godot wants CLOCKWISE front faces (its glTF importer
	# flips them, but this mesh is built by hand). Mirroring a mesh flips its winding by itself, so the left hand needs
	# its triangles swapped and the mirrored right hand does not.
	var idx := _indices
	if mirror:
		v = v.duplicate()
		n = n.duplicate()
		for k in v.size():
			v[k] = Vector3(-v[k].x, v[k].y, v[k].z)
			n[k] = Vector3(-n[k].x, n[k].y, n[k].z)
	else:
		idx = _indices.duplicate()
		for t in range(0, idx.size(), 3):
			var tmp := idx[t + 1]
			idx[t + 1] = idx[t + 2]
			idx[t + 2] = tmp
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_INDEX] = idx
	return a


func _parse(bytes: PackedByteArray) -> void:
	if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "HSH1":
		push_warning("HandShapeData: not a hand shape file")
		return
	var header_len := bytes.decode_u32(4)
	var header = JSON.parse_string(bytes.slice(8, 8 + header_len).get_string_from_utf8())
	if not (header is Dictionary):
		return
	var v_count := int(header["vertices"])
	var i_count := int(header["indices"])
	var names: Array = header["shapes"]
	var pos := 8 + header_len
	var expected := pos + i_count * 4 + (2 + 2 * names.size()) * v_count * 12
	if bytes.size() != expected:
		push_warning("HandShapeData: unexpected file size %d (expected %d)" % [bytes.size(), expected])
		return
	_indices = bytes.slice(pos, pos + i_count * 4).to_int32_array()
	pos += i_count * 4
	var v_bytes := v_count * 12
	var base_v := _vec3(bytes.slice(pos, pos + v_bytes))
	pos += v_bytes
	var base_n := _vec3(bytes.slice(pos, pos + v_bytes))
	pos += v_bytes
	for name in names:
		shapes.append(str(name))
		_vertices.append(_vec3(bytes.slice(pos, pos + v_bytes)))
		pos += v_bytes
		_normals.append(_vec3(bytes.slice(pos, pos + v_bytes)))
		pos += v_bytes
	vertex_count = v_count
	valid = shapes.size() >= 2 and not _vertices[0].is_empty() and base_v.size() == _vertices[0].size() and base_n.size() == base_v.size()


static func _vec3(b: PackedByteArray) -> PackedVector3Array:
	var f := b.to_float32_array()
	var out := PackedVector3Array()
	out.resize(f.size() / 3)
	for i in out.size():
		out[i] = Vector3(f[i * 3], f[i * 3 + 1], f[i * 3 + 2])
	return out
