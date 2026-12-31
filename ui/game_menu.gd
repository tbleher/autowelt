class_name GameMenu
extends CanvasLayer
## The menu: choose a level, credits, device information, error reports and the version.
## The game is paused while it is open. Built in code; works with touch, mouse,
## keyboard and gamepad. Further settings belong on the main page.

## A newer version of the web build is ready to be loaded.
signal update_found
## The player has deleted all photos.
signal album_emptied

enum Page { MAIN, CREDITS, DEVICE, REPORT, KEYS, ALBUM, TOGETHER }

## What the keys do; also shown by the HUD at the start.
const KEYS: Dictionary[String, String] = {
	"WASD / Pfeiltasten": "Fahren",
	"Leertaste": "Handbremse",
	"R": "Auto befreien",
	"1–8": "Fahrzeug wechseln",
	"L": "Blaulicht",
	"H": "Martinshorn",
	"K": "Kamera",
	"N": "Nächste Strecke",
	"B": "Bauen",
	"F": "Tier fotografieren",
	"T": "Rennen",
	"G": "Geisterauto",
	"Esc": "Menü",
}

const REPORT_QUESTION := "Was ist passiert?"
const REPORT_HINT := ("Mitgeschickt werden ein Bild vom Spiel, die letzten 30 Sekunden der Fahrt und die "
		+ "Geräteinfo. Bitte schreibe keine privaten Angaben wie Adresse oder Telefonnummer dazu.")

## Frames of driving kept for the frame rate in the device information.
const FRAMES_KEPT := 600
## Seconds after the start until the game looks for a new version.
const UPDATE_CHECK_DELAY := 6.0
## Frames after loading a level that are not measured: they stutter.
const FRAMES_SKIPPED := 60

## Distance of the menu from the edge of the screen (also keeps clear of notches).
@export_range(0.0, 100.0, 1.0, "suffix:px") var margin := 40.0
## Height of the buttons.
@export_range(30.0, 120.0, 1.0, "suffix:px") var button_height := 64.0
## Size of normal text.
@export_range(10, 40, 1, "suffix:px") var font_size := 20

## Set by the HUD; offers "Bauen" where the level allows it.
var build_mode: BuildMode
var _game: Game
var _car: Car
## The code typed so far for joining another player, or null while none is asked for.
var _typed_code: Variant = null
## A code was shown or typed and nobody has come yet.
var _awaiting := false
var _partners_before := 0
var _page := Page.MAIN
var _frame_times: PackedFloat32Array = []
var _next_frame := 0
var _last_ticks := 0
## Seconds per physics step while driving, smoothed.
var _physics_time := 0.0
var _skip_frames := FRAMES_SKIPPED
var _update_ready := false
# JavaScript callbacks must be kept, or they are never called.
var _update_callback: JavaScriptObject
var _copy_callback: JavaScriptObject
var _failed_callback: JavaScriptObject
var _text_callback: JavaScriptObject
var _copy_button: Button

var _log := DrivingLog.new()
var _report := ErrorReport.new()
## What the player wrote; kept until it has been sent.
var _message := ""
## How sending went, for the player.
var _report_status := ""
var _report_sent := false

var _frame: MarginContainer
var _title: Label
var _back: Button
var _scroll: ScrollContainer
var _content: VBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	add_child(_log)
	add_child(_report)
	_report.finished.connect(_on_report_finished)
	_build()
	if BuildInfo.get_page():
		_update_callback = JavaScriptBridge.create_callback(_on_update_available)
		# Later, when the name of the first level has gone and nothing else loads.
		get_tree().create_timer(UPDATE_CHECK_DELAY).timeout.connect(_check_update)


## Called by the HUD before the first level starts.
func setup(game: Game, car: Car) -> void:
	_game = game
	_car = car
	_log.setup(game, car)
	if game:
		game.together.changed.connect(_on_together_changed)
		game.together.notice.connect(func(text: String) -> void: _log.note("together: " + text))
		game.level_loading.connect(func(level_name: String) -> void:
			BuildInfo.set_stage("Laden von " + level_name))
		game.level_changed.connect(func(level: Level) -> void:
			_frame_times.clear()
			_next_frame = 0
			_last_ticks = 0
			_physics_time = 0.0
			_measure_page(false, true)
			_skip_frames = FRAMES_SKIPPED
			BuildInfo.set_stage("Fahren in " + (level.display_name if level else "?")))


func open() -> void:
	_report.take_screenshot()
	_log.note("menu opened")
	get_tree().paused = true
	_measure_page(false)
	show()
	_show_page(Page.MAIN)
	_check_update()


func close() -> void:
	hide()
	_report.screenshot = null
	_last_ticks = 0
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		if not visible:
			if not get_tree().paused:
				open()
		elif _page == Page.MAIN:
			close()
		else:
			_show_page(Page.MAIN)
		get_viewport().set_input_as_handled()
	elif visible and _page == Page.TOGETHER and _typed_code != null and event is InputEventKey \
			and event.pressed and not event.echo:
		if event.unicode >= 48 and event.unicode <= 57:
			_type_code(char(event.unicode))
		elif event.keycode == KEY_BACKSPACE:
			_type_code("")


## Measures the frames while driving; the frame rate in the menu says little.
func _process(_delta: float) -> void:
	if visible:
		return
	var now := Time.get_ticks_usec()
	if _skip_frames > 0:
		_skip_frames -= 1
		return
	if _last_ticks == 0:
		_measure_page(true)
	else:
		var time := (now - _last_ticks) / 1000000.0
		if _frame_times.size() < FRAMES_KEPT:
			_frame_times.append(time)
		else:
			_frame_times[_next_frame] = time
			_next_frame = (_next_frame + 1) % FRAMES_KEPT
		var physics := Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		_physics_time = lerpf(_physics_time, physics, 0.02) if _physics_time > 0.0 else physics
	_last_ticks = now


## The web page measures how long the game computes; see web_head.html.
func _measure_page(on: bool, clear := false) -> void:
	var page := BuildInfo.get_page()
	if page:
		page.measure(on)
		if clear:
			page.clearMeasurement()


func _build() -> void:
	var background := ColorRect.new()
	background.color = Color(0.06, 0.08, 0.11, 0.88)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.theme = _make_theme()
	add_child(background)
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_frame = frame
	for side: String in ["top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, roundi(margin * 0.5))
	background.add_child(frame)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	frame.add_child(rows)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 20)
	rows.add_child(header)
	_back = _make_button("Zurück", _show_page.bind(Page.MAIN))
	header.add_child(_back)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", font_size * 8 / 5)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	header.add_child(_make_button("Weiterfahren", close))

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	rows.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 14)
	_scroll.add_child(_content)

	var version := Label.new()
	version.text = "Version " + BuildInfo.get_version()
	version.add_theme_font_size_override("font_size", font_size * 4 / 5)
	version.add_theme_color_override("font_color", Color(1, 1, 1, 0.65))
	rows.add_child(version)
	get_viewport().size_changed.connect(_fit_width)


func _show_page(page: Page) -> void:
	_page = page
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_copy_button = null
	_scroll.scroll_vertical = 0
	_back.visible = page != Page.MAIN
	match page:
		Page.MAIN:
			_title.text = "Menü"
			_fill_main()
		Page.CREDITS:
			_title.text = "Über das Spiel"
			_fill_credits()
		Page.DEVICE:
			_title.text = "Geräteinfo"
			_fill_device()
		Page.REPORT:
			_title.text = "Fehler melden"
			_fill_report()
		Page.KEYS:
			_title.text = "Tastatur"
			_fill_keys()
		Page.ALBUM:
			_title.text = "Mein Tieralbum"
			var album := AlbumView.new()
			album.setup(_game, _game.get_level_path())
			album.emptied.connect(func() -> void:
				album_emptied.emit()
				_show_page(Page.ALBUM))
			_content.add_child(album)
		Page.TOGETHER:
			_title.text = "Zusammen fahren"
			_fill_together()
	_fit_width()
	if page != Page.MAIN:
		_back.grab_focus()


## On a phone held upright: narrower margins, and only as many buttons side by side as fit.
func _fit_width() -> void:
	# The frame grows with too many buttons side by side, but does not shrink back by itself.
	_frame.set_anchors_and_offsets_preset.call_deferred(Control.PRESET_FULL_RECT)
	var width := get_viewport().get_visible_rect().size.x
	var side_margin := roundi(minf(margin, width * 0.025))
	for side: String in ["left", "right"]:
		_frame.add_theme_constant_override("margin_" + side, side_margin)
	# The longest title only just fits between the two buttons there.
	var narrow := 5 if _title.text.length() > 14 else 6
	_title.add_theme_font_size_override("font_size", font_size * (narrow if width < 700.0 else 8) / 5)
	# The scroll bar needs some room, too.
	var room := width - side_margin * 2.0 - 12.0
	for grid in _content.get_children():
		if grid.has_meta(&"keypad"):
			# Two rows on a phone held sideways, so that no digit is hidden below; 0 then follows 9.
			var low := get_viewport().get_visible_rect().size.y < 600.0
			grid.columns = 6 if low else 3
			var zero: Node = grid.get_children().filter(func(key: Button) -> bool: return key.text == "0")[0]
			grid.move_child(zero, 9 if low else 10)
		if not grid is GridContainer or not grid.has_meta(&"most_columns"):
			continue
		var widest := 1.0
		for child: Control in grid.get_children():
			widest = maxf(widest, child.get_combined_minimum_size().x)
		var gap: int = grid.get_theme_constant("h_separation")
		grid.columns = clampi(int((room + gap) / (widest + gap)), 1, grid.get_meta(&"most_columns"))


func _fill_main() -> void:
	if _update_ready:
		var update := _make_button("Neue Version verfügbar – jetzt laden", _load_update)
		update.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
		_content.add_child(update)
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 14)
	top.add_theme_constant_override("v_separation", 14)
	_content.add_child(top)
	if build_mode and build_mode.is_available():
		var build := _make_button("Bauen", func() -> void:
			close()
			build_mode.enter())
		build.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
		build.custom_minimum_size.x = 240.0
		top.add_child(build)
	if _game:
		var text := "Tieralbum"
		if PhotoAlbum.PAGES.has(_game.get_level_path()):
			var page: Array = PhotoAlbum.PAGES[_game.get_level_path()]
			text += "  %d von %d" % [PhotoAlbum.count(page), page.size()]
		var album := _make_button(text, _show_page.bind(Page.ALBUM))
		album.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
		album.custom_minimum_size.x = 240.0
		top.add_child(album)
	if _game and Together.is_possible():
		var together := _make_button("Zusammen fahren", func() -> void:
			_typed_code = null
			_show_page(Page.TOGETHER))
		together.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
		together.custom_minimum_size.x = 240.0
		top.add_child(together)
	var race := get_tree().get_first_node_in_group(Race.GROUP) as Race
	if race:
		_content.add_child(_make_heading("Rennen gegen %d andere, %d Runden, alle mit deinem Fahrzeug" % [race.opponents, race.laps]))
		var levels := _make_grid(4)
		for i in Race.STRENGTHS.size():
			var button := _make_button(Race.STRENGTHS[i][0], _start_race.bind(race, i))
			button.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
			levels.add_child(button)
		if race.is_active():
			levels.add_child(_make_button("Beenden", func() -> void:
				race.stop()
				close()))
	if _game:
		_content.add_child(_make_heading("Strecke wählen"))
		var grid := _make_grid(3)
		var current := _game.get_level_index()
		for i in _game.levels.size():
			var button := _make_button(_game.get_level_name(i), _choose_level.bind(i))
			if i == current:
				button.add_theme_stylebox_override("normal", _make_box(Color(0.16, 0.36, 0.6)))
			grid.add_child(button)
			if i == maxi(current, 0):
				button.grab_focus.call_deferred()
		_content.add_child(_make_heading("Tageszeit"))
		var times := _make_grid(4)
		for choice in TimeOfDay.CHOICES:
			var button := _make_button(choice[0], _choose_time.bind(choice[1]))
			if is_equal_approx(_game.time_of_day.hour, choice[1]):
				button.add_theme_stylebox_override("normal", _make_box(Color(0.16, 0.36, 0.6)))
			times.add_child(button)
		_content.add_child(_make_heading("Fahrzeuglicht"))
		var lights := _make_grid(4)
		for mode in CarLights.MODE_NAMES.size():
			var button := _make_button(CarLights.MODE_NAMES[mode], _choose_lights.bind(mode))
			if mode == CarLights.mode:
				button.add_theme_stylebox_override("normal", _make_box(Color(0.16, 0.36, 0.6)))
			lights.add_child(button)
		_content.add_child(_make_heading("Lenkhilfe für kleine Kinder: lenkt von selbst um Hindernisse herum"))
		var help := _make_grid(4)
		for on: bool in [false, true]:
			var button := _make_button("An" if on else "Aus", _choose_auto_steer.bind(on))
			if on == AutoSteer.enabled:
				button.add_theme_stylebox_override("normal", _make_box(Color(0.16, 0.36, 0.6)))
			help.add_child(button)
	_content.add_child(_make_heading("Mehr"))
	var more := _make_grid(3)
	more.add_child(_make_button("Über das Spiel", _show_page.bind(Page.CREDITS)))
	more.add_child(_make_button("Geräteinfo", _show_page.bind(Page.DEVICE)))
	more.add_child(_make_button("Fehler melden", _start_report))
	if not DisplayServer.is_touchscreen_available():
		more.add_child(_make_button("Tastatur", _show_page.bind(Page.KEYS)))


## Connecting to another device; see Together.
func _fill_together() -> void:
	var together := _game.together
	match together.phase:
		Together.Phase.CONNECTED:
			var count := together.partners.size()
			var text := "Du bist mit %s verbunden." % ("einem anderen Gerät" if count == 1 else "%d anderen Geräten" % count)
			for partner in together.partners:
				var there := together.get_level_name(partner)
				if there:
					text += " Das %s Auto ist hier: %s." % [together.get_car_name(partner), there]
			_content.add_child(_make_text(text))
			var actions := _make_grid(2)
			for partner in together.partners:
				# "Zum anderen Auto", "Zum orangen Auto", "Zum lila Auto"
				var name_ := together.get_car_name(partner)
				actions.add_child(_make_button("Zum %s Auto" % (name_ + "n" if name_.ends_with("e") else name_), func() -> void:
					close()
					together.go_to(partner)))
			if together.can_invite() and not together.is_inviting():
				actions.add_child(_make_button("Noch ein Gerät", together.host))
			actions.add_child(_make_button("Aufhören", together.leave))
			if together.is_inviting():
				_content.add_child(_make_text("Für weitere Geräte gilt dieser Code:" if together.code else "Der Code kommt gleich …"))
				if together.code:
					_content.add_child(_make_code(together.code))
				_add_button_row([_make_button("Code ausblenden", together.stop_inviting)])
			elif together.problem:
				_content.add_child(_make_text(together.problem))
		Together.Phase.OPENING:
			_content.add_child(_make_text("Der Code kommt gleich …"))
			_add_button_row([_make_button("Abbrechen", together.leave)])
		Together.Phase.WAITING:
			if together.problem:
				_content.add_child(_make_text(together.problem))
			_content.add_child(_make_text("Drücke auf den anderen Geräten im Menü „Zusammen fahren“ und "
					+ "„Code eingeben“. Tippe dort diesen Code ein:"))
			_content.add_child(_make_code(together.code))
			_content.add_child(_make_text("Solange du wartest, kannst du weiterfahren."))
			_add_button_row([_make_button("Abbrechen", together.leave)])
		Together.Phase.JOINING:
			_content.add_child(_make_text("Verbinde …"))
			_add_button_row([_make_button("Abbrechen", together.leave)])
		_ when _typed_code != null:
			_content.add_child(_make_text("Welcher Code steht auf dem anderen Gerät?"))
			_content.add_child(_make_code((_typed_code as String).rpad(4, "–")))
			var keys := GridContainer.new()
			keys.set_meta(&"keypad", true)
			keys.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			keys.add_theme_constant_override("h_separation", 10)
			keys.add_theme_constant_override("v_separation", 10)
			_content.add_child(keys)
			for digit: String in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0"]:
				if digit:
					var key := _make_button(digit, _type_code.bind(digit))
					key.custom_minimum_size.x = 110.0
					keys.add_child(key)
				else:
					keys.add_child(_make_button("Löschen", _type_code.bind("")))
		_:
			if together.problem:
				_content.add_child(_make_text(together.problem))
			_content.add_child(_make_text("Fahrt zu zweit, zu dritt oder zu viert, jeder mit einem Gerät im selben WLAN. Auf dem ersten "
					+ "Gerät drückst du „Code anzeigen“, auf allen anderen „Code eingeben“."))
			var row := _make_grid(2)
			for choice: Array in [["Code anzeigen", together.host], ["Code eingeben", func() -> void:
					_typed_code = ""
					_show_page(Page.TOGETHER)]]:
				var button := _make_button(choice[0], choice[1])
				button.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
				row.add_child(button)
			_content.add_child(_make_text("Den Ball habt ihr gemeinsam, und mit „Bauen“ baut ihr alle an einem Bauwerk. Deine eigenen Bauwerke kommen danach wieder. Tiere und Fähre hat jedes Gerät für sich."))


func _make_code(text: String) -> Label:
	var label := Label.new()
	label.text = " ".join(text.split(""))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size * 3)
	return label


## Adds a digit, or takes the last one away; with four the connection is made.
func _type_code(digit: String) -> void:
	var typed: String = _typed_code
	typed = typed + digit if digit else typed.left(-1)
	if typed.length() == 4:
		_typed_code = null
		_game.together.join(typed)
		return
	_typed_code = typed
	_show_page(Page.TOGETHER)


func _on_together_changed() -> void:
	var together := _game.together
	var fresh := _awaiting and together.partners.size() > _partners_before and not together.problem
	_partners_before = together.partners.size()
	_awaiting = together.is_inviting() or together.phase in [Together.Phase.OPENING, Together.Phase.WAITING, Together.Phase.JOINING]
	if not visible or _page != Page.TOGETHER:
		return
	# All can start driving at once.
	if fresh:
		close()
	else:
		_show_page(Page.TOGETHER)


func _fill_keys() -> void:
	var grid := _make_grid(2)
	grid.remove_meta(&"most_columns")
	for key in KEYS:
		grid.add_child(_make_text(key))
		grid.add_child(_make_text(KEYS[key]))


func _fill_credits() -> void:
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.fit_content = true
	text.mouse_filter = Control.MOUSE_FILTER_PASS
	text.text = Credits.get_bbcode()
	text.meta_clicked.connect(func(link: Variant) -> void: OS.shell_open(str(link)))
	_content.add_child(text)


func _fill_device() -> void:
	var report := BuildInfo.get_report(_game, _car, _frame_times, _physics_time)
	_content.add_child(_make_text("Hilft bei der Fehlersuche. Die Angaben bleiben auf diesem Gerät, "
			+ "bis du sie kopierst und weitergibst oder einen Fehler meldest."))
	_copy_button = _make_button("Kopieren", _copy.bind(report))
	_copy_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_content.add_child(_copy_button)
	_content.add_child(_make_text(report))


func _start_report() -> void:
	if not _report.busy:
		_report_status = ""
		_report_sent = false
	_show_page(Page.REPORT)
	if BuildInfo.get_page() and not _report.busy:
		_ask_text()


func _fill_report() -> void:
	if _report_status:
		_content.add_child(_make_text(_report_status))
	if _report.busy or _report_sent:
		return
	if BuildInfo.get_page():
		# The text is written in a field of the web page; see _ask_text().
		if _message:
			_content.add_child(_make_text("„%s“" % _message))
		_content.add_child(_make_text(REPORT_HINT))
		_add_button_row([_make_button("Text schreiben", _ask_text), _make_button("Senden", _send_report)])
		return
	_content.add_child(_make_heading(REPORT_QUESTION))
	var field := TextEdit.new()
	field.text = _message
	field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	field.custom_minimum_size.y = font_size * 8.0
	field.text_changed.connect(func() -> void: _message = field.text)
	_content.add_child(field)
	# Later, because _show_page gives the focus to the back button.
	(func() -> void:
		if is_instance_valid(field) and field.is_inside_tree():
			field.grab_focus()).call_deferred()
	_add_button_row([_make_button("Senden", _send_report)])
	_content.add_child(_make_text(REPORT_HINT))


func _add_button_row(buttons: Array[Button]) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	for button in buttons:
		row.add_child(button)
	_content.add_child(row)


## Phones write better in a field of the web page than in one of Godot.
func _ask_text() -> void:
	_text_callback = JavaScriptBridge.create_callback(func(args: Array) -> void:
		_message = str(args[0])
		if args[1]:
			_send_report()
		else:
			_show_page(Page.REPORT))
	BuildInfo.get_page().askText(REPORT_QUESTION, REPORT_HINT, _message, _text_callback)


func _send_report() -> void:
	if _report.busy:
		return
	if _message.strip_edges().is_empty():
		_report_status = "Bitte schreibe kurz, was passiert ist."
		_show_page(Page.REPORT)
		return
	var info := BuildInfo.get_report(_game, _car, _frame_times, _physics_time)
	_report_status = "Wird gesendet …"
	_report.send(_message, info, _log)
	_show_page(Page.REPORT)


func _on_report_finished(problem: String) -> void:
	_report_sent = problem.is_empty()
	if _report_sent:
		_message = ""
		_report_status = "Danke! Deine Meldung ist angekommen."
	else:
		_report_status = problem
	if visible and _page == Page.REPORT:
		_show_page(Page.REPORT)


## Shown at once behind the menu, which stays open to compare.
func _choose_time(hour: float) -> void:
	_game.time_of_day.choose(hour)
	_show_page(Page.MAIN)


func _choose_lights(mode: int) -> void:
	CarLights.choose(mode as CarLights.Mode)
	_show_page(Page.MAIN)


func _choose_auto_steer(on: bool) -> void:
	AutoSteer.choose(on)
	_show_page(Page.MAIN)


func _start_race(race: Race, strength: int) -> void:
	close()
	race.start(strength)


func _choose_level(index: int) -> void:
	close()
	_game.change_level(index)


func _copy(report: String) -> void:
	var page := BuildInfo.get_page()
	if page == null:
		DisplayServer.clipboard_set(report)
		_on_copied([true])
		return
	_copy_callback = JavaScriptBridge.create_callback(_on_copied)
	page.copy(report, _copy_callback)


func _on_copied(args: Array) -> void:
	if is_instance_valid(_copy_button):
		_copy_button.text = "Kopiert" if args[0] else "Geht hier nicht – bitte Bildschirmfoto machen"


func _check_update() -> void:
	var page := BuildInfo.get_page()
	if page and not _update_ready:
		page.checkUpdate(_update_callback)


func _on_update_available(_args: Array) -> void:
	if _update_ready:
		return
	_update_ready = true
	update_found.emit()
	if visible and _page == Page.MAIN:
		_show_page(Page.MAIN)


func _load_update() -> void:
	_title.text = "Lädt neue Version …"
	_failed_callback = JavaScriptBridge.create_callback(func(_args: Array) -> void:
		_title.text = "Laden fehlgeschlagen – ist das Gerät online?")
	BuildInfo.get_page().loadUpdate(_failed_callback)


func _make_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(160.0, button_height)
	button.size_flags_horizontal = Control.SIZE_FILL
	# Lets a finger that starts on a button scroll the page.
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.pressed.connect(action)
	return button


## A grid of buttons; it gets fewer columns where they do not fit (_fit_width).
func _make_grid(columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.set_meta(&"most_columns", columns)
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	grid.child_entered_tree.connect(func(child: Node) -> void:
		(child as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL)
	_content.add_child(grid)
	return grid


func _make_heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _make_text(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = font_size
	var focus := _make_box(Color.TRANSPARENT)
	focus.border_color = Color.WHITE
	focus.set_border_width_all(2)
	theme.set_stylebox("normal", "Button", _make_box(Color(0.22, 0.26, 0.32)))
	theme.set_stylebox("hover", "Button", _make_box(Color(0.3, 0.35, 0.42)))
	theme.set_stylebox("pressed", "Button", _make_box(Color(0.42, 0.48, 0.56)))
	theme.set_stylebox("focus", "Button", focus)
	return theme


func _make_box(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(8)
	box.content_margin_left = 18.0
	box.content_margin_right = 18.0
	return box
