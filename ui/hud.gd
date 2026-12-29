extends CanvasLayer

## How long the name of a new level stays visible.
const TITLE_TIME := 2.5
## How long a split time stays visible.
const SPLIT_TIME := 3.0
## Space between the minimap and the text beside it.
const HELP_GAP := 20.0
## Top of the race card: below the help text and the buttons.
const CARD_TOP := 134.0
## Half the width that speed and vehicle name need in the bottom middle.
const SPEED_HALF_WIDTH := 110.0
const AHEAD_COLOR := Color(0.45, 1.0, 0.45)
const BEHIND_COLOR := Color(1.0, 0.45, 0.4)

@export var car: Car
@export var game: Game

var _title_tween: Tween
## All timers of the level, and the one whose times are shown.
var _lap_timers: Array[LapTimer] = []
var _lap_timer: LapTimer
var _split_tween: Tween
## The level's race, or null.
var _race: Race
var _card := RaceCard.new()
var _build := BuildMode.new()
var _photo := PhotoMode.new()
var _photo_card := PhotoCard.new()
var _photo_hint := PhotoHint.new()
## What was shown before building or photographing, to show it again afterwards.
var _hidden_for_building: Array[CanvasItem] = []

@onready var _speed: Label = $Speed
@onready var _vehicle: Label = $Vehicle
## Where speed and vehicle name stand above the bottom edge: top and bottom offsets.
var _speed_heights := {}
@onready var _title: Label = $Title
@onready var _laps: Label = $Laps
@onready var _split: Label = $Split
@onready var _again: Label = $Again
@onready var _help: Label = $Help
@onready var _minimap: Minimap = $Minimap
@onready var _touch: TouchControls = $TouchControls
@onready var _menu: GameMenu = $Menu


func _ready() -> void:
	_title.hide()
	_show_help()
	add_child(_card)
	_card.show_key = not _touch.visible
	_card.toggled.connect(func(open: bool) -> void:
		if open:
			_title.hide())
	_photo_card.show_key = not _touch.visible
	add_child(_photo_card)
	_place_card(CARD_TOP)
	if _touch.visible:
		_make_room_for_touch_controls()
	if game:
		game.level_loading.connect(func(_level_name: String) -> void:
			_card.set_race(null, car)
			_photo.leave()
			_photo.available = false
			_photo_card.close()
			_show_title("Lädt …", false))
		game.level_changed.connect(_on_level_changed)
		game.together.notice.connect(_show_title.bind(true))
	_menu.setup(game, car)
	_menu.update_found.connect(_show_title.bind("Neue Version im Menü", true))
	_menu.album_emptied.connect(func() -> void:
		_photo.start_afresh()
		_photo_card.close())
	_build.car = car
	add_child(_build)
	_menu.build_mode = _build
	_build.entered.connect(_on_build_entered)
	_build.left.connect(_on_build_left)
	_photo.car = car
	_photo.show_key = not _touch.visible
	add_child(_photo_hint)
	add_child(_photo)
	_photo.entered.connect(func() -> void:
		_photo_card.close()
		_on_build_entered())
	_photo.left.connect(_on_build_left)
	_photo.taken.connect(func(kind: String, picture: Image) -> void:
		_title.hide()
		_photo_card.show_photo(kind, picture, game.get_level_path() if game else ""))


## Always, beside the minimap: new players do not know the keys yet.
func _show_help() -> void:
	var parts := PackedStringArray()
	for key in GameMenu.KEYS:
		# Keeps each entry together when the text is wrapped.
		# The word joiners also keep "1–8" together.
		parts.append(("%s: %s" % [key, GameMenu.KEYS[key]]).replace(" ", "\u00a0").replace("–", "\u2060–\u2060"))
	_help.text = "    ".join(parts)
	_help.offset_left = _minimap.offset_right + HELP_GAP
	# Wraps before the lap times at the top right, also in wide windows.
	_help.anchor_right = 1.0
	_help.offset_right = _laps.offset_left - HELP_GAP


## The pedals take the bottom right corner: show the speed in the middle.
func _make_room_for_touch_controls() -> void:
	for label: Label in [_speed, _vehicle]:
		_speed_heights[label] = Vector2(label.offset_top, label.offset_bottom)
	_touch.resized.connect(_place_speed)
	_place_speed()
	# The buttons take the top right corner: lap times go below them.
	var below := _touch.get_buttons_bottom() + 8.0 - _laps.offset_top
	for label: Label in [_laps, _split]:
		label.offset_top += below
		label.offset_bottom += below
	_help.offset_right = _touch.get_buttons_left() - _touch.size.x - HELP_GAP
	# Keyboard help is of no use on a phone, but helps when testing on a desktop.
	if DisplayServer.is_touchscreen_available():
		_help.hide()


## Between the stick and the pedals, or, where the screen is too narrow for that (a phone held
## upright), below the minimap.
func _place_speed() -> void:
	var narrow := _touch.size.x / 2.0 + SPEED_HALF_WIDTH > _touch.get_pedals_left()
	var below_map := _minimap.offset_bottom + 4.0
	for label: Label in [_speed, _vehicle]:
		var height: Vector2 = _speed_heights[label]
		if narrow:
			label.set_anchors_preset(Control.PRESET_TOP_LEFT)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			label.offset_left = _minimap.offset_left
			label.offset_right = _minimap.offset_left + 300.0
			# The vehicle's name above the speed, as at the bottom.
			var top: float = below_map + height.x - _speed_heights[_vehicle].x
			label.offset_top = top
			label.offset_bottom = top + height.y - height.x
		else:
			label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.offset_left = -150.0
			label.offset_right = 150.0
			label.offset_top = height.x
			label.offset_bottom = height.y
	# Minimap and buttons leave no room between them there.
	_place_card(below_map + 100.0 if narrow else CARD_TOP)


func _place_card(top: float) -> void:
	for card: Array in [[_card, RaceCard.WIDTH], [_photo_card, PhotoCard.WIDTH]]:
		var panel := card[0] as Control
		panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		panel.offset_left = -card[1] / 2.0
		panel.offset_right = card[1] / 2.0
		panel.offset_top = top
		panel.offset_bottom = top


## Only the build mode's own buttons are shown while building, and the viewfinder while photographing.
func _on_build_entered() -> void:
	_hidden_for_building.clear()
	for child in get_children():
		var item := child as CanvasItem
		if item and item.visible:
			item.hide()
			_hidden_for_building.append(item)


func _on_build_left() -> void:
	for item in _hidden_for_building:
		if is_instance_valid(item):
			item.show()
	_hidden_for_building.clear()


func _on_level_changed(level: Level) -> void:
	_touch.build_offered = _build.is_available()
	_photo.available = game != null and PhotoAlbum.PAGES.has(game.get_level_path())
	_show_title(level.display_name if level else "", true)
	_minimap.show_level(level, car)
	_lap_timer = null
	_lap_timers.clear()
	_split.hide()
	for node in level.find_children("*", "Node3D", true, false) if level else []:
		if node is LapTimer:
			_connect_lap_timer(node)
	_laps.visible = false  # until the next frame
	_race = get_tree().get_first_node_in_group(Race.GROUP) as Race if level else null
	if _race:
		_race.started.connect(_title.hide)
	_card.set_race(_race, car)


func _connect_lap_timer(timer: LapTimer) -> void:
	_lap_timers.append(timer)
	timer.lap_finished.connect(_on_lap_finished.bind(timer.one_way))
	timer.lap_cancelled.connect(_show_title.bind(
			"Abfahrt abgebrochen" if timer.one_way else "Runde ungültig", true))
	timer.gates_missed.connect(_on_gates_missed)
	timer.split.connect(_on_split)
	timer.restarted.connect(_title.hide)
	timer.ghost_toggled.connect(func(on: bool) -> void:
		_show_title("Geisterauto an" if on else "Geisterauto aus", true))


func _choose_lap_timer() -> LapTimer:
	var chosen: LapTimer = null
	for timer in _lap_timers:
		if is_instance_valid(timer) and (chosen == null or timer.get_rank() < chosen.get_rank()):
			chosen = timer
	return chosen


## Seconds ahead (green) or behind (red) the best lap at a checkpoint.
func _on_split(difference: float) -> void:
	_show_split(LapTimer.format_difference(difference), difference < 0.0)


func _on_gates_missed(seconds: float) -> void:
	_show_split("Tor verpasst " + LapTimer.format_difference(seconds), false)


func _show_split(text: String, good: bool) -> void:
	if _split_tween:
		_split_tween.kill()
	_split.text = text
	_split.add_theme_color_override("font_color", AHEAD_COLOR if good else BEHIND_COLOR)
	_split.modulate.a = 1.0
	_split.show()
	_split_tween = create_tween()
	_split_tween.tween_interval(SPLIT_TIME)
	_split_tween.tween_property(_split, "modulate:a", 0.0, 0.6)
	_split_tween.tween_callback(_split.hide)


func _on_lap_finished(time: float, record: bool, one_way: bool) -> void:
	_show_title(("Bestzeit! " if record else "Abfahrt " if one_way else "Runde ") + LapTimer.format(time), true)


func _show_title(text: String, fade: bool) -> void:
	# The race card is in the same place, and more important.
	if _card.is_open() or _photo_card.is_open():
		return
	if _title_tween:
		_title_tween.kill()
	_title.text = text
	_title.modulate.a = 1.0
	_title.show()
	if fade:
		_title_tween = create_tween()
		_title_tween.tween_interval(TITLE_TIME)
		_title_tween.tween_property(_title, "modulate:a", 0.0, 0.6)
		_title_tween.tween_callback(_title.hide)


func _process(_delta: float) -> void:
	if _build.active or _photo.active:
		return
	if car:
		_speed.text = "%d km/h" % roundi(car.get_speed_kmh())
		_vehicle.text = car.spec.display_name
		_touch.emergency_state = car.get_emergency_state()
	var racing := is_instance_valid(_race) and _race.is_active()
	_lap_timer = null if racing else _choose_lap_timer()
	var offered := _lap_timer != null and _lap_timer.can_restart()
	_touch.restart_offered = offered
	_touch.race_label = "" if not is_instance_valid(_race) else "Beenden" if _card.is_running() else "Rennen"
	_again.visible = offered and not _touch.visible
	_photo.blocked = racing or offered or _card.is_open() or (_lap_timer != null and _lap_timer.running)
	_touch.photo_offer = _photo.offer
	_photo_hint.offer = PhotoMode.Offer.NONE if _touch.visible else _photo.offer
	if racing:
		_show_race()
	elif _lap_timer:
		_laps.visible = _lap_timer.is_shown()
		_laps.text = "%s %s\nLetzte %s\nBeste %s" % [
			"Abfahrt" if _lap_timer.one_way else "Runde",
			LapTimer.format(_lap_timer.total if _lap_timer.running else INF),
			LapTimer.format(_lap_timer.last_time), LapTimer.format(_lap_timer.best_time)]


func _show_race() -> void:
	_laps.visible = true
	_laps.text = "Platz %d von %d\nRunde %d von %d\n%s" % [_race.get_place(), _race.racers.size(),
			_race.get_lap(), _race.laps, LapTimer.format(_race.get_time())]
	if _race.has_missed_gate():
		_show_split("Abgekürzt! Fahr zurück", false)
