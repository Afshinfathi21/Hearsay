class_name ScreenDisplay
extends Node
## Turns a quad in the level (a table bid screen, the wall display) into a small screen that
## shows up to three lines of text. It renders a SubViewport and uses it as the quad's texture.

var viewport: SubViewport
var _top: Label
var _big: Label
var _bottom: Label
var _bg: ColorRect
var _content_w := 0.0
var _slot_h := 0.0
var _max_sizes: Array[int] = [0, 0, 0]


## `quarter_turns`: rotate the content by 90 degrees steps (clockwise, negative = anticlockwise),
## for quads whose UVs run sideways. `size` is the texture size (the quad's UV rectangle);
## the text is laid out in a rotated rectangle so it reads upright on the quad.
func attach(mesh: MeshInstance3D, size: Vector2i, quarter_turns: int = 0) -> void:
	viewport = SubViewport.new()
	viewport.size = size
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	_bg = ColorRect.new()
	_bg.color = Color(0.02, 0.03, 0.04)
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(_bg)

	# The content is laid out as a normal landscape page and then turned.
	var turned := absi(quarter_turns) % 2 == 1
	var content_size := Vector2(size.y, size.x) if turned else Vector2(size)
	var content := Control.new()
	content.size = content_size
	content.pivot_offset = content_size * 0.5
	content.rotation = quarter_turns * PI * 0.5
	content.position = (Vector2(size) - content_size) * 0.5
	viewport.add_child(content)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(box)
	var h := content_size.y
	_content_w = content_size.x * 0.94
	_slot_h = h / 3.0 * 0.96          # the three labels share the height equally
	_max_sizes = [int(h * 0.16), int(h * 0.30), int(h * 0.16)]
	_top = _label(box, _max_sizes[0])
	_big = _label(box, _max_sizes[1])
	_bottom = _label(box, _max_sizes[2])

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = viewport.get_texture()
	mesh.material_override = mat


func show_text(top: String, big: String, bottom: String, color: Color = Color(0.9, 0.95, 1.0), background: Color = Color(0.02, 0.03, 0.04)) -> void:
	_fit(_top, top, _max_sizes[0])
	_fit(_big, big, _max_sizes[1])
	_fit(_bottom, bottom, _max_sizes[2])
	_big.add_theme_color_override("font_color", color)
	_top.add_theme_color_override("font_color", color.darkened(0.25))
	_bottom.add_theme_color_override("font_color", color.darkened(0.25))
	_bg.color = background


## Wraps the text and shrinks the font until it fits its slot completely.
func _fit(label: Label, text: String, max_size: int) -> void:
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(_content_w, 0.0)
	var font := label.get_theme_default_font()
	var size := maxi(max_size, 10)
	while size > 8 and text != "":
		var area := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, _content_w, size)
		if area.y <= _slot_h and area.x <= _content_w + 1.0:
			break
		size -= 2
	label.add_theme_font_size_override("font_size", size)


## All text currently on the screen (used by tests to prove nothing secret is shown).
func get_text() -> String:
	return "%s %s %s" % [_top.text, _big.text, _bottom.text]


func _label(parent: Control, font_size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	parent.add_child(l)
	return l
