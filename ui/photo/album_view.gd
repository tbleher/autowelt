class_name AlbumView
extends PanelContainer
## The animal album in the menu: a page for each level, with the player's own photos and
## the silhouettes of the animals that are still missing. A tap on a photo shows it large.
## Below, players who share a device can empty the album and start afresh, after a question.

## All photos are gone.
signal emptied

const PAPER := Color(0.95, 0.9, 0.79)
const EMPTY := Color(0.88, 0.82, 0.69)
const LINE := Color(0.72, 0.63, 0.48)
const INK := Color(0.25, 0.18, 0.12)
const SHADOW := Color(0.42, 0.38, 0.32)
const GOLD := Color(0.85, 0.62, 0.12)
const BROWN := Color(0.6, 0.5, 0.37)
const RED := Color(0.72, 0.2, 0.14)
const SECRET_PAGE := "Geheime Tiere"
const CELL := Vector2(230, 144)

static var _silhouettes: Dictionary[String, ImageTexture] = {}

## Title and kinds of each page.
var _pages: Array[Array] = []
var _page := 0
var _rows := VBoxContainer.new()
## Kinds whose silhouette is still to be drawn, with the picture it goes to.
var _waiting: Array[Array] = []
var _drawing := false


## `game` knows the levels of this build; the page of `level` (its scene) opens first.
func setup(game: Game, level: String) -> void:
	for path in PhotoAlbum.PAGES:
		var index := game.levels.map(game._to_path).find(path)
		if index < 0:
			continue
		if path == level:
			_page = _pages.size()
		_pages.append([game.get_level_name(index), PhotoAlbum.PAGES[path]])
	var secret := PhotoAlbum.SECRET.filter(PhotoAlbum.has)
	if secret:
		_pages.append([SECRET_PAGE, secret])


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	_rows.add_theme_constant_override("separation", 16)
	add_child(_rows)
	_show_page(_page)


func _show_page(index: int) -> void:
	_page = index
	_clear()
	var kinds: Array = _pages[index][1]
	var count := PhotoAlbum.count(kinds)
	# A full page gets a golden frame.
	var paper := PhotoCard._make_box(PAPER, 20.0, 12)
	if count == kinds.size():
		paper.border_color = GOLD
		paper.set_border_width_all(8)
	add_theme_stylebox_override("panel", paper)
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 12)
	tabs.add_theme_constant_override("v_separation", 12)
	_rows.add_child(tabs)
	for i in _pages.size():
		var text: String = _pages[i][0]
		if text != SECRET_PAGE:
			text += "  %d von %d" % [PhotoAlbum.count(_pages[i][1]), _pages[i][1].size()]
		var tab := _make_button(text, _show_page.bind(i), PhotoMode.GREEN if i == index else BROWN)
		tabs.add_child(tab)
	var grid := HFlowContainer.new()
	grid.alignment = FlowContainer.ALIGNMENT_CENTER
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 18)
	grid.mouse_filter = Control.MOUSE_FILTER_PASS
	_rows.add_child(grid)
	for kind: String in kinds:
		grid.add_child(_make_cell(kind))
	if PhotoAlbum.count_all() > 0:
		var afresh := _make_button("Album leeren und neu anfangen …", _ask_to_empty, BROWN)
		afresh.size_flags_horizontal = Control.SIZE_SHRINK_END
		_rows.add_child(afresh)
	_draw_silhouettes()


func _make_cell(kind: String) -> Control:
	var spec := PhotoAlbum.get_spec(kind)
	var cell := VBoxContainer.new()
	cell.custom_minimum_size.x = CELL.x
	cell.mouse_filter = Control.MOUSE_FILTER_PASS
	var known := PhotoAlbum.has(kind)
	var frame := Button.new()
	frame.custom_minimum_size = CELL
	frame.mouse_filter = Control.MOUSE_FILTER_PASS
	frame.focus_mode = Control.FOCUS_ALL if known else Control.FOCUS_NONE
	frame.disabled = not known
	var box := PhotoCard._make_box(Color(0.99, 0.98, 0.95) if known else EMPTY, 7.0, 4)
	if not known:
		box.border_color = LINE
		box.set_border_width_all(2)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		frame.add_theme_stylebox_override(state, box)
	cell.add_child(frame)
	var picture := TextureRect.new()
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	var gap := 7.0 if known else 16.0
	picture.offset_left = gap
	picture.offset_top = gap
	picture.offset_right = -gap
	picture.offset_bottom = -gap
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if known else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(picture)
	if known:
		picture.texture = PhotoAlbum.get_picture(kind)
		frame.pressed.connect(_show_photo.bind(kind))
	elif _silhouettes.has(kind):
		picture.texture = _silhouettes[kind]
	else:
		_waiting.append([kind, picture])
	cell.add_child(_make_label(spec.display_name if known else spec.hint, 20 if known else 16, INK if known else Color(INK, 0.8)))
	return cell


## One photo large, with its fact.
func _show_photo(kind: String) -> void:
	_clear()
	var spec := PhotoAlbum.get_spec(kind)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 20)
	_rows.add_child(top)
	var back := _make_button("Zurück zum Album", _show_page.bind(_page), BROWN)
	top.add_child(back)
	var title := _make_label(spec.display_name, 28, INK)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(title)
	var picture := TextureRect.new()
	picture.texture = PhotoAlbum.get_picture(kind)
	picture.custom_minimum_size = Vector2(0, 300)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_child(picture)
	_rows.add_child(_make_label(spec.fact, 20, INK))
	back.grab_focus()


## Asks before everything is deleted; the harmless answer comes first and has the focus.
func _ask_to_empty() -> void:
	_clear()
	_rows.add_child(_make_label("Album wirklich leeren?", 28, INK))
	var photos := PhotoAlbum.count_all()
	_rows.add_child(_make_label("Dann %s gelöscht. Das lässt sich nicht rückgängig machen. Bauwerke und Bestzeiten bleiben."
			% ("wird 1 Foto" if photos == 1 else "werden %d Fotos" % photos), 20, INK))
	var buttons := HFlowContainer.new()
	buttons.alignment = FlowContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("h_separation", 40)
	buttons.add_theme_constant_override("v_separation", 18)
	_rows.add_child(buttons)
	var keep := _make_button("Nein, alles behalten", _show_page.bind(_page), PhotoMode.GREEN)
	buttons.add_child(keep)
	buttons.add_child(_make_button("Ja, alle Fotos löschen", _empty, RED))
	keep.grab_focus()


func _empty() -> void:
	if PhotoAlbum.clear():
		emptied.emit()
		return
	_clear()
	_rows.add_child(_make_label("Einige Fotos konnten nicht gelöscht werden.", 24, INK))
	_rows.add_child(_make_button("Zurück zum Album", _show_page.bind(_page), BROWN))


func _clear() -> void:
	_waiting.clear()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()


func _make_button(text: String, action: Callable, color: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 50.0
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	for state: Array in [["normal", 0.0], ["hover", 0.08], ["pressed", 0.18]]:
		var box := PhotoCard._make_box(color.lightened(state[1]), 6.0)
		box.content_margin_left = 16.0
		box.content_margin_right = 16.0
		button.add_theme_stylebox_override(state[0], box)
	button.pressed.connect(action)
	return button


func _make_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


## One after the other from the models themselves; kept until the game ends.
func _draw_silhouettes() -> void:
	if _drawing or DisplayServer.get_name() == "headless":
		return
	_drawing = true
	while not _waiting.is_empty() and is_inside_tree():
		var next: Array = _waiting.pop_front()
		var kind: String = next[0]
		if not _silhouettes.has(kind):
			var image: Image = await _draw_silhouette(PhotoAlbum.get_spec(kind))
			if image:
				_silhouettes[kind] = ImageTexture.create_from_image(image)
		if is_instance_valid(next[1]) and _silhouettes.has(kind):
			(next[1] as TextureRect).texture = _silhouettes[kind]
	_drawing = false


func _draw_silhouette(spec: AnimalSpec) -> Image:
	var view := SubViewport.new()
	view.size = Vector2i(300, 180)
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# The menu pauses the game.
	view.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(view)
	var model := spec.model.instantiate() as Node3D
	model.rotation.y = 1.15
	view.add_child(model)
	var player: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	player.play("Idle")
	player.advance(0.1)
	player.pause()
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.albedo_color = SHADOW
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = dark
	# The pose reaches the skin only with the next frame.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return null
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		# Some parts are only fastened to a bone, such as the stag's antlers.
		var posed: Mesh = mesh.bake_mesh_from_current_skeleton_pose() if mesh.skin else null
		var part := mesh.global_transform * (posed if posed else mesh.mesh).get_aabb()
		box = part if first else box.merge(part)
		first = false
	if SoftSkin.broken:
		SoftSkin.convert_model(model)
		for soft: SoftSkin in model.find_children("*", "SoftSkin", true, false):
			soft.show_only(SHADOW)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(box.size.y, box.size.x * view.size.y / view.size.x) * 1.05
	camera.far = 500.0
	view.add_child(camera)
	camera.position = box.get_center() + Vector3(0, 0, 100)
	camera.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return null
	var image := view.get_texture().get_image()
	view.queue_free()
	return image
