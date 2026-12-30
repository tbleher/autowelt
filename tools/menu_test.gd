extends SceneTree
## Tests that every page of the menu fits on the screen, on a phone held upright or sideways and on a desktop.
##   godot --headless --path . -s tools/menu_test.gd

const SIZES: Dictionary[String, Vector2i] = {
	"iPhone upright": Vector2i(650, 1164), "narrow phone": Vector2i(600, 1200),
	"sideways": Vector2i(1152, 540), "iPhone sideways": Vector2i(1250, 487), "desktop": Vector2i(1152, 648),
}

var _failed := false


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	PhotoAlbum.tools_folder = "user://tieralbum_menu_test/"
	var game: Game = load("res://root.tscn").instantiate()
	root.add_child(game)
	for level: String in ["hills_world", "circuit"]:
		var index := -1
		for i in game.levels.size():
			if game._to_path(game.levels[i]).contains(level):
				index = i
		game.change_level(index)
		await create_timer(1.0).timeout
		var menu: GameMenu = game.find_children("*", "GameMenu", true, false)[0]
		menu.open()
		for size_name in SIZES:
			root.size = SIZES[size_name]
			root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
			for page: GameMenu.Page in GameMenu.Page.values():
				menu._show_page(page)
				for i in 4:
					await process_frame
				_check_page(menu, "%s, %s, %s" % [level, size_name, GameMenu.Page.keys()[page]])
				if page == GameMenu.Page.TOGETHER:
					await _check_together(game, menu, "%s, %s, together" % [level, size_name])
				for album: AlbumView in menu.find_children("*", "AlbumView", true, false):
					album._show_photo("parasaurolophus")
					for i in 4:
						await process_frame
					_check_page(menu, "%s, %s, a photo" % [level, size_name])
					album._ask_to_empty()
					for i in 4:
						await process_frame
					_check_page(menu, "%s, %s, emptying the album" % [level, size_name])
		menu.close()
	print("FAIL menu" if _failed else "PASS menu")
	quit(1 if _failed else 0)


## Every state of the page for playing together.
func _check_together(game: Game, menu: GameMenu, where: String) -> void:
	var together := game.together
	together.set_physics_process(false)  # there is no connection
	together.code = "4821"
	for phase: Together.Phase in Together.Phase.values():
		together.phase = phase
		for typed: Variant in [null, "48"]:
			menu._typed_code = typed
			together.problem = WebLink.FAILED
			menu._show_page(GameMenu.Page.TOGETHER)
			for i in 4:
				await process_frame
			_check_page(menu, "%s %s %s" % [where, Together.Phase.keys()[phase], typed])
			for key: Button in menu.find_children("*", "Button", true, false):
				if key.is_visible_in_tree() and key.text.length() == 1 \
						and key.get_global_rect().end.y > menu._scroll.get_global_rect().end.y:
					_failed = true
					print("FAIL %s: key %s is out of sight" % [where, key.text])
	# With three others, and with two while a code is shown.
	together.number = 0
	for i in 3:
		var partner := Partner.new(PeerLink.new(), Partner.Role.INVITED, i + 1)
		partner.slot = i
		partner.greeted = true
		partner.level = game.get_level_path()
		together.partners.append(partner)
	together.phase = Together.Phase.CONNECTED
	menu._typed_code = null
	for count: int in [3, 2]:
		if count == 2:
			together.partners.pop_back().link.free()
			together._link = PeerLink.new()
		menu._show_page(GameMenu.Page.TOGETHER)
		for i in 4:
			await process_frame
		_check_page(menu, "%s with %d others" % [where, count])
	together._link.free()
	together._link = null
	for partner in together.partners:
		partner.link.free()
	together.partners.clear()
	together.phase = Together.Phase.OFF
	together.number = -1
	together.set_physics_process(true)
	menu._typed_code = null


func _check_page(menu: GameMenu, where: String) -> void:
	var width := root.get_visible_rect().size.x
	var outside: PackedStringArray = []
	for control: Control in menu.find_children("*", "Control", true, false):
		if control.is_visible_in_tree() and control.get_global_rect().end.x > width + 0.5:
			outside.append(control.text if control is Button else control.get_class())
	if outside:
		_failed = true
		print("FAIL %s: beyond the edge at %d: %s" % [where, width, ", ".join(outside)])
	else:
		print("ok   " + where)
