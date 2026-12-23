class_name RaceCard
extends PanelContainer
## A small card in levels with a race. It appears on arrival, after a race and with the race
## button, and offers the race. During a race it asks before ending it.
## The game goes on meanwhile: the card closes by itself when the player drives on.

## The card has opened or closed.
signal toggled(open: bool)

enum Page { OFFER, RESULT, RUNNING }

const WIDTH := 540.0
## The player must have driven this far for the card to close by itself.
const DRIVE_DISTANCE := 6.0
## It stays at least this long: on arrival, and when it was asked for or shows a result.
const ARRIVAL_TIME := 3.0
const ASKED_TIME := 8.0
## Shorter in a race, as it hides the road ahead.
const RUNNING_TIME := 4.0
const FADE_TIME := 0.4
const BACKGROUND := Color(0.06, 0.08, 0.11, 0.78)
const BUTTON := Color(0.2, 0.26, 0.34)
const HIGHLIGHT := Color(0.12, 0.5, 0.25)

## Set by the HUD: whether to name the key that presses the green button.
var show_key := true

var _race: Race
var _car: Car
var _page := Page.OFFER
var _open := false
var _time := 0.0
var _least_time := 0.0
var _from := Vector3.ZERO
var _tween: Tween
## What the green button does.
var _default := Callable()

var _heading := Label.new()
var _text := Label.new()
var _buttons := HBoxContainer.new()


func _ready() -> void:
	hide()
	custom_minimum_size.x = WIDTH
	# Everything but the buttons lets touches through to the controls below.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", _make_box(BACKGROUND, 14.0))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rows)
	_heading.add_theme_font_size_override("font_size", 26)
	_text.add_theme_font_size_override("font_size", 17)
	for label: Label in [_heading, _text]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rows.add_child(label)
	_buttons.add_theme_constant_override("separation", 10)
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(_buttons)


## The race of a level that was just entered, or null.
func set_race(race: Race, car: Car) -> void:
	close(true)
	_race = race
	_car = car
	if race == null:
		return
	race.started.connect(close)
	race.finished.connect(_on_finished)
	race.lap_timer.lap_finished.connect(func(_lap: float, _record: bool) -> void: _refresh())
	if not car.vehicle_changed.is_connected(_on_vehicle_changed):
		car.vehicle_changed.connect(_on_vehicle_changed)
	_show_offer(ARRIVAL_TIME)


func is_open() -> bool:
	return _open


## The race button: opens the card or closes it.
func toggle() -> void:
	if _open:
		close()
	elif not is_instance_valid(_race):
		return
	elif is_running():
		_show_page(Page.RUNNING, "Rennen beenden?", RUNNING_TIME)
	else:
		_show_offer(ASKED_TIME)


## Whether the player is in a race and has not finished it.
func is_running() -> bool:
	return is_instance_valid(_race) and _race.is_active() and _race.final_place == 0


func close(at_once := false) -> void:
	if not _open and not (at_once and visible):
		return
	var was_open := _open
	_open = false
	if _tween:
		_tween.kill()
	if at_once:
		hide()
	else:
		_tween = create_tween()
		_tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)
		_tween.tween_callback(hide)
	if was_open:
		toggled.emit(false)


func _process(delta: float) -> void:
	if not _open:
		return
	if not is_instance_valid(_race) or (_page == Page.RUNNING and not is_running()):
		close()
		return
	_time += delta
	var way := _car.global_position - _from
	if _time > _least_time and Vector2(way.x, way.z).length() > DRIVE_DISTANCE:
		close()


## Fingers directly: buttons only hear the first one, which may be on the gas.
func _input(event: InputEvent) -> void:
	var touch := event as InputEventScreenTouch
	if not _open or not is_visible_in_tree() or touch == null or not touch.pressed:
		return
	for button: Button in _buttons.get_children():
		if button.get_global_rect().grow(4.0).has_point(touch.position):
			get_viewport().set_input_as_handled()
			button.pressed.emit()
			return


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("race"):
		toggle()
	elif event.is_action_pressed("restart_run") and _open and _default.is_valid():
		_default.call()
		get_viewport().set_input_as_handled()


func _on_vehicle_changed(_spec: CarSpec) -> void:
	# Later: the timer first loads the best time of the new vehicle.
	_refresh.call_deferred()


func _on_finished(place: int, time: float) -> void:
	_show_page(Page.RESULT, "%d. Platz%s  %s" % [place, "!" if place == 1 else "", LapTimer.format(time)], ASKED_TIME)


func _show_offer(least_time: float) -> void:
	var level := _race.owner as Level
	_show_page(Page.OFFER, level.display_name if level else "Rennen", least_time)


func _show_page(page: Page, heading: String, least_time: float) -> void:
	_page = page
	_heading.text = heading
	_least_time = least_time
	_time = 0.0
	_from = _car.global_position
	_open = true
	_refresh()
	# As high as the text now needs.
	reset_size()
	if _tween:
		_tween.kill()
	modulate.a = 1.0
	show()
	toggled.emit(true)


## Fills in the text and the buttons of the current page.
func _refresh() -> void:
	if not _open or not is_instance_valid(_race):
		return
	for button in _buttons.get_children():
		_buttons.remove_child(button)
		button.queue_free()
	_default = Callable()
	if _page == Page.RUNNING:
		_text.text = "Oder fahr einfach weiter."
		_add_button("Beenden", _stop)
		_add_button("Neu starten", _start.bind(_race.strength))
		return
	var again := _page == Page.RESULT
	if again:
		_text.text = "Noch ein Rennen?"
		_add_button("Nochmal", _start.bind(_race.strength), true)
	else:
		var best := _race.lap_timer.best_time
		_text.text = "Fahr auf Zeit: Die Uhr startet an der Ziellinie.%s\nOder fahr ein Rennen: %d Runden gegen %d andere." % [
				"" if is_inf(best) else " Bestzeit: " + LapTimer.format(best), _race.laps, _race.opponents]
	for i in Race.STRENGTHS.size():
		_add_button(Race.STRENGTHS[i][0], _start.bind(i), not again and i == _race.strength)


func _start(strength: int) -> void:
	_race.start(strength)


func _stop() -> void:
	_race.stop()
	close()


func _add_button(text: String, action: Callable, is_default := false) -> void:
	var button := Button.new()
	button.text = text
	if is_default:
		_default = action
		if show_key:
			button.text += " (Enter)"
	button.custom_minimum_size.y = 50.0
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Never takes the keys for driving.
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 19)
	var color := HIGHLIGHT if is_default else BUTTON
	button.add_theme_stylebox_override("normal", _make_box(color, 6.0))
	button.add_theme_stylebox_override("hover", _make_box(color.lightened(0.12), 6.0))
	button.add_theme_stylebox_override("pressed", _make_box(color.lightened(0.25), 6.0))
	button.pressed.connect(action)
	_buttons.add_child(button)


func _make_box(color: Color, inside: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(8)
	box.set_content_margin_all(inside)
	return box
