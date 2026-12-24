class_name PhotoCard
extends PanelContainer
## Shows a photo that was just taken, for a few seconds while the game goes on. A new animal
## is in the album at once. For one that is there already, the player may exchange the photo.

const WIDTH := 460.0
const NEW_TIME := 5.0
const ASK_TIME := 7.0
const FADE_TIME := 0.4
const GOLD := Color(1.0, 0.82, 0.25)

## Set by the HUD: whether to name the key that presses the button.
var show_key := true

var _kind := ""
var _picture: Image
var _open := false
var _tween: Tween
var _photo := TextureRect.new()
var _name := Label.new()
var _news := Label.new()
var _progress := Label.new()
var _bar := ProgressBar.new()
var _button := Button.new()


func _ready() -> void:
	hide()
	custom_minimum_size.x = WIDTH
	# Everything but the button lets touches through to the controls below.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := _make_box(Color(0.06, 0.08, 0.11, 0.82), 14.0)
	add_theme_stylebox_override("panel", back)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	add_child(row)
	var paper := PanelContainer.new()
	paper.add_theme_stylebox_override("panel", _make_box(Color(0.98, 0.97, 0.94), 6.0, 3))
	paper.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(paper)
	_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_photo.custom_minimum_size = Vector2(176, 110)
	paper.add_child(_photo)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(rows)
	_name.add_theme_font_size_override("font_size", 26)
	_news.add_theme_font_size_override("font_size", 18)
	_progress.add_theme_font_size_override("font_size", 16)
	for label: Label in [_name, _news, _progress]:
		rows.add_child(label)
	_bar.show_percentage = false
	_bar.custom_minimum_size.y = 10.0
	_bar.add_theme_stylebox_override("background", _make_box(Color(1, 1, 1, 0.2), 0.0, 5))
	_bar.add_theme_stylebox_override("fill", _make_box(GOLD, 0.0, 5))
	rows.add_child(_bar)
	_button.custom_minimum_size.y = 46.0
	_button.focus_mode = Control.FOCUS_NONE
	_button.add_theme_font_size_override("font_size", 18)
	_button.add_theme_stylebox_override("normal", _make_box(PhotoMode.GREEN, 6.0))
	_button.add_theme_stylebox_override("hover", _make_box(PhotoMode.GREEN.lightened(0.12), 6.0))
	_button.add_theme_stylebox_override("pressed", _make_box(PhotoMode.GREEN.lightened(0.25), 6.0))
	_button.pressed.connect(_exchange)
	rows.add_child(_button)
	for part in find_children("*", "Control", true, false):
		if part != _button:
			(part as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


## Called when a photo was taken. `level` is the path of the level's scene.
func show_photo(kind: String, picture: Image, level: String) -> void:
	_kind = kind
	_picture = picture
	_photo.texture = ImageTexture.create_from_image(picture)
	_name.text = PhotoAlbum.get_spec(kind).display_name
	var known := PhotoAlbum.has(kind)
	var secret := kind in PhotoAlbum.SECRET
	var stored := known or PhotoAlbum.save(kind, picture) == OK
	_news.text = "Schon im Tieralbum" if known else "Geheimes Tier entdeckt!" if secret else "Neu im Tieralbum!"
	if not stored:
		_news.text = "Konnte nicht gespeichert werden"
	_news.add_theme_color_override("font_color", Color.WHITE if known or not stored else GOLD)
	var page: Array = PhotoAlbum.PAGES.get(level, [])
	var count := PhotoAlbum.count(page)
	_progress.visible = not known and not secret and not page.is_empty()
	_progress.text = "%d von %d Tieren" % [count, page.size()] if count < page.size() else "Alle %d Tiere entdeckt!" % count
	_bar.visible = _progress.visible
	_bar.max_value = maxi(page.size(), 1)
	_bar.value = count
	_button.visible = known
	_button.text = "Neues Foto nehmen" + (" (Enter)" if show_key else "")
	_open = true
	reset_size()
	modulate.a = 1.0
	show()
	_fade_after(ASK_TIME if known else NEW_TIME)


func is_open() -> bool:
	return _open


func close() -> void:
	_open = false
	if _tween:
		_tween.kill()
	hide()


func _exchange() -> void:
	if not _open or not _button.visible:
		return
	_button.hide()
	_news.text = "Neues Foto im Tieralbum" if PhotoAlbum.save(_kind, _picture) == OK else "Konnte nicht gespeichert werden"
	_fade_after(1.8)


func _fade_after(time: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_interval(time)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	_tween.tween_callback(close)


## Fingers directly: buttons only hear the first one, which may be on the gas.
func _input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if _open and _button.is_visible_in_tree() and touch and touch.pressed \
			and _button.get_global_rect().grow(4.0).has_point(touch.position):
		get_viewport().set_input_as_handled()
		_exchange()


func _unhandled_input(event: InputEvent) -> void:
	if _open and _button.is_visible_in_tree() and event.is_action_pressed("restart_run"):
		get_viewport().set_input_as_handled()
		_exchange()


static func _make_box(color: Color, inside: float, corner := 8) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(corner)
	box.set_content_margin_all(inside)
	return box
