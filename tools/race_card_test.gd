extends SceneTree
## Tests the card that offers a race, with touches, keys and a second finger.
##   $G --headless --fixed-fps 60 --path . -s tools/race_card_test.gd
## With "pictures=<folder>" (needs a GPU, without --headless) it also saves what is shown.

var _good := true
var _pictures := ""
var _shot := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("pictures="):
			_pictures = arg.get_slice("=", 1)
	var main := (load("res://root.tscn") as PackedScene).instantiate()
	(main.find_child("TouchControls", true, false) as TouchControls).mode = TouchControls.Mode.ALWAYS
	root.add_child(main)
	current_scene = main
	await create_timer(0.5).timeout
	var game := main as Game
	var touch := main.find_child("TouchControls", true, false) as TouchControls
	var card := main.find_children("*", "RaceCard", true, false)[0] as RaceCard
	_check("no card and no button in a level without a race", not card.visible and touch.race_label == "")
	_key("race")
	await create_timer(0.2).timeout
	_check("the key does nothing there", not card.visible)

	await _enter(game, "circuit")
	var car := get_first_node_in_group("player") as Car
	var race := get_first_node_in_group(Race.GROUP) as Race
	race.lap_timer.save_dir = ""
	race.laps = 1
	_check("the card is there on arrival", card.is_open() and touch.race_label == "Rennen")
	await create_timer(6.0).timeout
	_check("it stays while the car stands", card.is_open())
	await _picture()
	_check("it is on screen, clear of everything else", _is_clear(main, card, touch))
	# A phone held upright.
	var usual := root.size
	root.size = Vector2i(414, 757)
	root.content_scale_factor = 1.67
	await create_timer(0.3).timeout
	_check("on an upright phone too", _is_clear(main, card, touch))
	await _picture()
	root.size = usual
	root.content_scale_factor = 1.0
	await create_timer(0.3).timeout
	_key("accelerate", true)
	await create_timer(4.0).timeout
	_key("accelerate", false)
	_check("driving on closes it", not card.is_open() and not card.visible and not race.is_active())

	# The race button, then a strength, while another finger holds the gas.
	_touch(0, touch._rects[0].get_center(), true)
	_tap(1, touch._rects[TouchControls.RACE].get_center())
	await create_timer(0.3).timeout
	_check("the button brings it back", card.is_open())
	_tap(1, _button(card, "Schwer"))
	await create_timer(0.7).timeout
	_touch(0, touch._rects[0].get_center(), false)
	_check("a second finger starts the race", race.is_active() and race.strength == 2 and not card.visible)
	_check("the button now ends the race", touch.race_label == "Beenden")

	# Ending it asks first.
	_tap(0, touch._rects[TouchControls.RACE].get_center())
	await create_timer(0.3).timeout
	_check("it asks first", card.is_open() and race.is_active())
	await _picture()
	_key("restart_run")
	await create_timer(0.2).timeout
	_check("Enter does not end it", race.is_active() and card.is_open())
	_tap(0, _button(card, "Beenden"))
	await create_timer(0.7).timeout
	_check("then it ends", not race.is_active() and not card.visible and not car.held)

	# Keys only, up to the finish.
	_key("race")
	await create_timer(0.2).timeout
	_key("restart_run")
	await create_timer(0.7).timeout
	_check("Enter starts with the last strength", race.is_active() and race.strength == 2 and not card.visible)
	var driver := RaceDriver.new(car, race.line, 0.9)
	for racer in race.racers:
		driver.others.append(racer.car)
	car.driver = driver
	driver.find_place()
	var frames := 0
	while race.final_place == 0 and frames < 60 * 60:
		await physics_frame
		frames += 1
	await create_timer(0.3).timeout
	_check("the result is on the card", card.is_open() and card._heading.text.begins_with("%d. Platz" % race.final_place))
	await _picture()
	car.driver = null
	_tap(0, _button(card, "Nochmal"))
	await create_timer(0.7).timeout
	_check("\"Nochmal\" starts another one", race.is_active() and race.final_place == 0 and race.strength == 2)
	await _enter(game, "hills_world")
	_check("the next level has neither", not card.visible and not card.is_open() and touch.race_label == "" and not car.held)
	print("PASS race card" if _good else "FAIL race card")
	quit(0 if _good else 1)


func _enter(game: Game, level: String) -> void:
	await game.change_level(game.levels.find_custom(func(path: String) -> bool:
		return game._to_path(path).get_file() == level + ".tscn"))
	await create_timer(0.5).timeout


func _is_clear(main: Node, card: RaceCard, touch: TouchControls) -> bool:
	var others := touch._rects.slice(0, TouchControls.RESTART)
	for label: String in ["Speed", "Vehicle", "Laps", "Minimap"]:
		others.append((main.find_child(label, true, false) as Control).get_global_rect())
	return Rect2(Vector2.ZERO, touch.size).encloses(card.get_global_rect()) \
			and not others.any(func(rect: Rect2) -> bool: return rect.intersects(card.get_global_rect()))


func _button(card: RaceCard, text: String) -> Vector2:
	for button: Button in card._buttons.get_children():
		if button.text == text:
			return button.get_global_rect().get_center()
	_check("there is a button " + text, false)
	return Vector2.ZERO


func _key(action: String, pressed := true) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)


func _tap(index: int, at: Vector2) -> void:
	_touch(index, at, true)
	_touch(index, at, false)


func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = root.get_final_transform() * at
	event.pressed = pressed
	Input.parse_input_event(event)


func _picture() -> void:
	if _pictures:
		await process_frame
		root.get_texture().get_image().save_png("%s/card%d.png" % [_pictures, _shot])
		_shot += 1


func _check(what: String, good: bool) -> void:
	print("%s %s" % ["ok  " if good else "FAIL", what])
	_good = _good and good
