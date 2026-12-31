extends SceneTree
## Tests photographing animals and the album: every kind can be photographed, the offer comes
## and goes as it should, and photos are kept.
##   $G --headless --fixed-fps 60 --path . -s tools/photo_test.gd -- hills
##   ... -- savanna
## Add "offer", "kinds" or "album" to test only that part, to run them at once.
## With "pictures=<folder>" (needs a GPU, without --headless) it also saves what is shown.

var _good := true
var _pictures := ""
var _parts: PackedStringArray = []
var _game: Game
var _car: Car
var _touch: TouchControls
var _mode: PhotoMode
var _card: PhotoCard


func _initialize() -> void:
	_run()


func _run() -> void:
	var level := "hills_world"
	for arg in OS.get_cmdline_user_args():
		if arg == "savanna":
			level = "savanna"
		elif arg.begins_with("pictures="):
			_pictures = arg.get_slice("=", 1)
		elif arg in ["offer", "kinds", "album"]:
			_parts.append(arg)
	PhotoAlbum.tools_folder = "user://tieralbum_test_%d" % OS.get_process_id()
	var main := (load("res://root.tscn") as PackedScene).instantiate()
	_touch = main.find_child("TouchControls", true, false) as TouchControls
	_touch.mode = TouchControls.Mode.ALWAYS
	root.add_child(main)
	current_scene = main
	await create_timer(0.5).timeout
	_game = main as Game
	_mode = main.find_children("*", "PhotoMode", true, false)[0]
	_card = main.find_children("*", "PhotoCard", true, false)[0]
	_car = get_first_node_in_group("player")
	_empty_album()
	if level != "hills_world":
		await _game.change_level(_game.levels.find_custom(func(path: String) -> bool:
			return _game._to_path(path).get_file() == level + ".tscn"))
	await create_timer(1.0).timeout
	_check_pages()
	if _wants("offer"):
		if level == "hills_world":
			await _test_hills()
		else:
			await _test_offer("elephant")
	if _wants("kinds"):
		await _photograph_all()
	if _wants("album"):
		if not _wants("kinds"):
			for kind: String in _page():
				PhotoAlbum.save(kind, Image.create_empty(PhotoAlbum.SIZE.x, PhotoAlbum.SIZE.y, false, Image.FORMAT_RGB8))
		await _test_album()
	_empty_album()
	DirAccess.remove_absolute(PhotoAlbum.get_folder())
	print("PASS photo" if _good else "FAIL photo")
	quit(0 if _good else 1)


func _empty_album() -> void:
	# Only ever this test's own album.
	if PhotoAlbum.get_folder().begins_with("user://tieralbum_test_") and DirAccess.dir_exists_absolute(PhotoAlbum.get_folder()):
		for file in DirAccess.get_files_at(PhotoAlbum.get_folder()):
			DirAccess.remove_absolute(PhotoAlbum.get_folder().path_join(file))
	PhotoAlbum.forget()


func _wants(part: String) -> bool:
	return _parts.is_empty() or part in _parts


func _page() -> Array:
	return PhotoAlbum.PAGES[_game.get_level_path()]


## The album lists what really lives in the level, and each kind has its texts.
func _check_pages() -> void:
	var here: Array[String] = []
	for herd: AnimalHerd in _game.find_children("*", "AnimalHerd", true, false):
		var kind := PhotoAlbum.get_kind(herd.species)
		if kind not in here:
			here.append(kind)
	var listed := _page() + PhotoAlbum.SECRET.filter(func(kind: String) -> bool: return kind in here)
	here.sort()
	listed.sort()
	_check("the album lists the animals of the level", here == Array(listed, TYPE_STRING, "", null))
	for kind in here:
		var spec := PhotoAlbum.get_spec(kind)
		if spec.display_name.is_empty() or spec.fact.is_empty() or (spec.hint.is_empty() != (kind in PhotoAlbum.SECRET)):
			_check("%s has name, fact and hint (secret ones no hint)" % kind, false)


func _test_hills() -> void:
	_put(Vector3(-60, 0, 330), Vector3(-60, 0, 340))
	await create_timer(1.5).timeout
	_check("no offer where there are no animals", _mode.offer == PhotoMode.Offer.NONE and not _touch._photo_button.visible)
	_key("photo")
	await create_timer(0.2).timeout
	_check("the key does nothing there", not _mode.active)
	await _test_offer("cow")

	# A timed run is not disturbed.
	var run: LapTimer = _game.find_children("*", "LapTimer", true, false)[0]
	await _visit("cow")
	_check("offer beside the cows", _mode.offer != PhotoMode.Offer.NONE)
	var hud := _mode.get_parent()
	hud.set_process(false)
	_mode.blocked = true
	await create_timer(0.4).timeout
	_check("none while something else goes on", _mode.offer == PhotoMode.Offer.NONE)
	hud.set_process(true)
	_check("there is a timed run to protect", run != null)


func _test_offer(kind: String) -> void:
	await _visit(kind)
	_check("a missing animal is offered loudly", _mode.offer == PhotoMode.Offer.LOUD and _touch._photo_button.visible)
	await _picture("offer")
	var usual := root.size
	root.size = Vector2i(414, 757)
	root.content_scale_factor = 1.67
	await create_timer(0.3).timeout
	_check("the button is clear of the others on an upright phone", _is_button_clear())
	await _picture("offer_upright")
	root.size = usual
	root.content_scale_factor = 1.0
	await create_timer(0.3).timeout
	_check("and on a wide screen", _is_button_clear())
	var viewed := root.get_camera_3d()
	_tap(0, _touch._rects[TouchControls.PHOTO].get_center())
	await create_timer(0.4).timeout
	_check("a touch raises the camera", _mode.active and _car.held and not _touch.visible and root.get_camera_3d() != viewed)
	_check("it is aimed at a good picture (%s)" % _mode._verdict, _mode.is_good())
	await _picture("viewfinder")
	root.size = Vector2i(414, 757)
	root.content_scale_factor = 1.67
	await create_timer(0.3).timeout
	await _picture("viewfinder_upright")
	root.size = usual
	root.content_scale_factor = 1.0
	await create_timer(0.3).timeout

	# Aiming at the sky: nothing to photograph, and pressing takes nothing.
	_drag(0, Vector2(500, 200), Vector2(500, 640))
	_drag(0, Vector2(500, 200), Vector2(500, 640))
	await create_timer(0.3).timeout
	_check("nothing in the picture (%s)" % _mode._verdict, not _mode.is_good())
	_tap(0, _mode.get_shutter())
	await create_timer(0.3).timeout
	_check("so nothing is taken", _mode.active and not PhotoAlbum.has(kind))
	_tap(0, _mode.get_back_rect().get_center())
	await create_timer(0.3).timeout
	_check("the car can be seen again", _car.find_children("*", "GeometryInstance3D", true, false).all(func(part: GeometryInstance3D) -> bool:
		return part.layers != PhotoMode.OWN_CAR_LAYER))
	_check("back to driving", not _mode.active and not _car.held and _touch.visible and root.get_camera_3d() == viewed)

	# The accelerator leads back, too, but not when it was held down all the time.
	await _visit(kind)
	_key("accelerate")
	_key("photo")
	await create_timer(0.2).timeout
	_check("the gas held down does not lower the camera", _mode.active)
	_key("accelerate", false)
	await create_timer(0.1).timeout
	_key("accelerate")
	await create_timer(0.1).timeout
	_check("pressed again it does", not _mode.active)
	_key("accelerate", false)

	# So near that only skin would be in the picture.
	await _visit(kind)
	_key("photo")
	await create_timer(0.2).timeout
	var seen := _mode._animal
	var place := seen.global_transform
	seen.set_physics_process(false)
	seen.global_position = _car.global_position + _car.global_basis.z * 0.3
	await create_timer(0.2).timeout
	_check("too near (%s)" % _mode._verdict, _mode._verdict == "Zu nah")
	seen.global_transform = place
	seen.set_physics_process(true)
	_mode.leave()

	# A wall in between.
	await _visit(kind)
	_key("photo")
	await create_timer(0.2).timeout
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(20, 20, 0.5)
	wall.add_child(shape)
	_game.add_child(wall)
	var camera := root.get_camera_3d()
	wall.global_transform = camera.global_transform.translated_local(Vector3(0, 0, -4))
	await create_timer(0.2).timeout
	_check("hidden behind a wall (%s)" % _mode._verdict, _mode._verdict == "Versteckt")
	wall.free()
	await create_timer(0.2).timeout

	var saved: Array = []
	_mode.taken.connect(func(which: String, _image: Image) -> void: saved.append(which), CONNECT_ONE_SHOT)
	_tap(0, _mode.get_shutter())
	await create_timer(0.4).timeout
	_check("a picture is taken", saved.size() == 1 and PhotoAlbum.has(saved[0]) and not _mode.active)
	_check("the card says so", _card.is_open() and _card._news.text == "Neu im Tieralbum!" and _card._progress.text.begins_with("1 von"))
	await _picture("card")
	await create_timer(6.0).timeout
	_check("the card goes by itself", not _card.is_open() and not _card.visible)
	if saved.is_empty():
		return

	# The same animal again: quiet, and the old photo stays unless exchanged.
	await _visit(saved[0])
	_check("a known animal is offered quietly", _mode.offer == PhotoMode.Offer.QUIET)
	var path := PhotoAlbum._path(saved[0])
	var before := FileAccess.get_modified_time(path)
	OS.delay_msec(1100)
	_key("photo")
	await create_timer(0.2).timeout
	_key("photo")
	await create_timer(0.4).timeout
	_check("the old photo is kept", _card.is_open() and _card._button.visible and FileAccess.get_modified_time(path) == before)
	await _picture("card_known")
	_touch_down(0, _touch._rects[0].get_center(), true)
	_tap(1, _card._button.get_global_rect().get_center())
	await create_timer(0.2).timeout
	_touch_down(0, _touch._rects[0].get_center(), false)
	_check("until exchanged, also with a finger on the gas", FileAccess.get_modified_time(path) > before and not _card._button.visible)
	_card.close()


## Every kind, the secret ones as well, from where the offer appears.
func _photograph_all() -> void:
	var missed: PackedStringArray = []
	var kinds := _page().duplicate()
	if _game.get_level_path().contains("hills"):
		kinds.append("purple_cow")
		kinds.append("unicorn")
	else:
		kinds.append("dragon")
		kinds.append("winged_horse")
	for kind: String in kinds:
		if PhotoAlbum.has(kind) and not _pictures:
			continue
		if kind == "unicorn":
			# Only there at night.
			_game.time_of_day.hour = 23.0
			await create_timer(1.0).timeout
		var done := false
		for attempt in 4:
			await _visit(kind, attempt)
			if _mode.offer == PhotoMode.Offer.NONE:
				continue
			_key("photo")
			# Dogs run around the car: wait for the moment, like a player.
			for i in 10:
				await create_timer(0.15).timeout
				if _mode.is_good():
					break
			if _mode.active and _mode.is_good() and PhotoAlbum.get_kind(_mode._animal.spec) == kind:
				_key("photo")
				await create_timer(0.3).timeout
				if PhotoAlbum.has(kind):
					if kind in ["purple_cow", "dragon", "winged_horse"]:
						_check("the secret one is announced", _card._news.text == "Geheimes Tier entdeckt!" and not _card._progress.visible)
					if _card._button.visible:
						_card._exchange()
					done = true
					break
			_mode.leave()
		if not done:
			missed.append(kind)
	_check("every kind can be photographed %s" % ("(missed: %s)" % ", ".join(missed) if missed else ""), missed.is_empty())


func _test_album() -> void:
	PhotoAlbum.forget()
	var first: String = _page()[0]
	var photo := PhotoAlbum.get_picture(first)
	_check("photos can be read again", photo != null and Vector2i(photo.get_size()) == PhotoAlbum.SIZE)
	_check("photos are WebP", PictureFile.get_format(FileAccess.get_file_as_bytes(PhotoAlbum._path(first))) == "webp")
	# Encoders have failed on iPhones: the next one takes over, and without any the old photo stays.
	var other := Image.create_empty(PhotoAlbum.SIZE.x, PhotoAlbum.SIZE.y, false, Image.FORMAT_RGB8)
	other.fill(Color.RED)
	PictureFile.broken_for_test = ["webp", "jpg", "png"]
	var before := FileAccess.get_file_as_bytes(PhotoAlbum._path(first))
	_check("a photo that cannot be stored is refused, the old one stays", PhotoAlbum.save(first, other) != OK
			and FileAccess.get_file_as_bytes(PhotoAlbum._path(first)) == before and PhotoAlbum.get_picture(first) != null)
	for format: String in ["jpg", "png"]:
		PictureFile.broken_for_test.erase(format)
		_check("%s takes over" % format, PhotoAlbum.save(first, other) == OK
				and PhotoAlbum.get_picture(first).get_image().get_pixel(9, 9).r > 0.9
				and PictureFile.get_format(FileAccess.get_file_as_bytes(PhotoAlbum._path(first))) == format)
		PictureFile.broken_for_test.append(format)
	PictureFile.broken_for_test.clear()
	# Such empty files are on players' devices: the animal counts as missing.
	FileAccess.open(PhotoAlbum._path(first), FileAccess.WRITE).close()
	PhotoAlbum.forget()
	_check("an empty photo counts as missing", not PhotoAlbum.has(first) and PhotoAlbum.get_picture(first) == null)
	PhotoAlbum.save(first, photo.get_image())
	# Some missing again, for their silhouettes.
	const MISSING := 4
	var lost: String = _page()[-1]
	for kind: String in _page().slice(-MISSING):
		DirAccess.remove_absolute(PhotoAlbum._path(kind))
	PhotoAlbum.forget()
	_card.close()
	var menu := _game.find_children("*", "GameMenu", true, false)[0] as GameMenu
	menu.open()
	await process_frame
	var count := "%d von %d" % [_page().size() - MISSING, _page().size()]
	_check("the menu shows how many", menu.find_children("*", "Button", true, false).any(func(button: Button) -> bool:
		return button.text == "Tieralbum  " + count))
	await _picture("menu")
	menu._show_page(GameMenu.Page.ALBUM)
	await create_timer(2.0).timeout
	var album := menu.find_children("*", "AlbumView", true, false)[0] as AlbumView
	var labels := album.find_children("*", "Label", true, false).map(func(label: Label) -> String: return label.text)
	_check("the missing one shows only its hint", PhotoAlbum.get_spec(lost).hint in labels and PhotoAlbum.get_spec(lost).display_name not in labels)
	var secret := album._pages.any(func(page: Array) -> bool: return page[0] == AlbumView.SECRET_PAGE)
	_check("the secret page is there only with a secret photo", secret == PhotoAlbum.SECRET.any(PhotoAlbum.has))
	if DisplayServer.get_name() != "headless":
		_check("silhouettes are drawn", AlbumView._silhouettes.has(lost))
		var drawer := AlbumView.new()
		drawer.setup(_game, _game.get_level_path())
		menu.add_child(drawer)
		await create_timer(0.5).timeout
		var missing: PackedStringArray = []
		for kind: String in _page() + PhotoAlbum.SECRET:
			if await drawer._draw_silhouette(PhotoAlbum.get_spec(kind)) == null:
				missing.append(kind)
		_check("every kind has a silhouette %s" % ", ".join(missing), missing.is_empty())
		drawer.queue_free()
	await _picture("album")
	# A full page has a golden frame.
	for kind: String in _page():
		if not PhotoAlbum.has(kind):
			PhotoAlbum.save(kind, photo.get_image())
	album._show_page(album._page)
	_check("a full page has a golden frame", (album.get_theme_stylebox("panel") as StyleBoxFlat).border_width_top > 0)
	await _picture("album_full")
	album._show_photo(first)
	await create_timer(0.2).timeout
	await _picture("album_photo")
	await _test_emptying(menu, photo.get_image())
	menu.close()


## Emptying asks first, keeps everything after "no" and leaves nothing after "yes".
func _test_emptying(menu: GameMenu, photo: Image) -> void:
	PhotoAlbum.save(PhotoAlbum.SECRET[0], photo)
	var before := PhotoAlbum.count_all()
	menu._show_page(GameMenu.Page.ALBUM)
	await process_frame
	await process_frame
	menu._scroll.scroll_vertical = 100000
	await _picture("empty_button")
	_press(menu, "Album leeren")
	await process_frame
	_check("emptying the album asks first", PhotoAlbum.count_all() == before)
	_check("the harmless answer has the focus", (root.gui_get_focus_owner() as Button).text.begins_with("Nein"))
	await _picture("empty_question")
	_press(menu, "Nein")
	_check("no: every photo stays", PhotoAlbum.count_all() == before)
	_press(menu, "Album leeren")
	_mode._ignored = 5
	_press(menu, "Ja")
	_check("yes: no photo is left", PhotoAlbum.is_empty() and DirAccess.get_files_at(PhotoAlbum.get_folder()).is_empty())
	_check("yes: the camera is offered loudly again", _mode._ignored == 0)
	_check("an empty album offers no emptying and no secret page",
			_find_button(menu, "Album leeren") == null and _find_button(menu, AlbumView.SECRET_PAGE) == null)
	await _picture("emptied")
	_check("a new photo goes into the emptied album", PhotoAlbum.save(_page()[0], photo) == OK and PhotoAlbum.has(_page()[0]))


func _find_button(menu: GameMenu, start: String) -> Button:
	for button: Button in menu._content.find_children("*", "Button", true, false):
		if button.text.begins_with(start):
			return button
	return null


func _press(menu: GameMenu, start: String) -> void:
	var button := _find_button(menu, start)
	_check("there is a button \"%s\"" % start, button != null)
	if button:
		button.pressed.emit()


## Puts the car near an animal of that kind, looking at it.
func _visit(kind: String, attempt := 0) -> void:
	_mode.leave()
	var animals := get_nodes_in_group(Animal.GROUP).filter(func(animal: Animal) -> bool:
		return PhotoAlbum.get_kind(animal.spec) == kind)
	if animals.is_empty():
		_check("there is a " + kind, false)
		return
	var animal: Animal = animals[attempt % animals.size()]
	var far := PhotoMode.get_range(animal) * 0.75
	# From a side with a free view and dry, fairly level ground, if there is one.
	var best := animal.global_position + Vector3(far, 0, 0)
	var least := INF
	for i in 12:
		var place := animal.global_position + Vector3(far, 0, 0).rotated(Vector3.UP, TAU * i / 12.0 + attempt * 0.26)
		var height := _get_height(place)
		var rise := absf(height - animal.global_position.y)
		for water: Water in get_nodes_in_group(Water.GROUP):
			var local := water.to_local(place)
			if absf(local.x) < water.size.x / 2.0 and absf(local.z) < water.size.y / 2.0 and height < water.global_position.y:
				rise += 100.0
		if rise < least:
			least = rise
			best = place
	_put(best, animal.global_position)
	await create_timer(1.3).timeout


func _put(at: Vector3, look_at: Vector3) -> void:
	at.y = _get_height(at) + 0.6
	var way := (look_at - at) * Vector3(1, 0, 1)
	_car.start_again_at(Transform3D(Basis.looking_at(way.normalized(), Vector3.UP, true), at))
	(_game.get_node("FollowCamera") as FollowCamera).snap()


func _get_height(at: Vector3) -> float:
	var terrain: Terrain3D = _game.find_children("*", "Terrain3D", true, false)[0]
	return terrain.data.get_height(at)


func _is_button_clear() -> bool:
	var button := _touch._rects[TouchControls.PHOTO].grow(6.0)
	var others := _touch._rects.slice(0, TouchControls.RESTART)
	for label: String in ["Speed", "Vehicle", "Minimap"]:
		others.append((_game.find_child(label, true, false) as Control).get_global_rect())
	return Rect2(Vector2.ZERO, _touch.size).encloses(button) \
			and not others.any(func(rect: Rect2) -> bool: return rect.intersects(button))


func _key(action: String, pressed := true) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


func _tap(index: int, at: Vector2) -> void:
	_touch_down(index, at, true)
	_touch_down(index, at, false)


func _drag(index: int, from: Vector2, to: Vector2) -> void:
	_touch_down(index, from, true)
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = root.get_final_transform() * to
	event.relative = root.get_final_transform().basis_xform(to - from)
	Input.parse_input_event(event)
	_touch_down(index, to, false)


func _touch_down(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = root.get_final_transform() * at
	event.pressed = pressed
	Input.parse_input_event(event)


func _picture(what: String) -> void:
	if _pictures:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/photo_%s.png" % [_pictures, what])


func _check(what: String, good: bool) -> void:
	print("%s %s" % ["ok  " if good else "FAIL", what])
	_good = _good and good
