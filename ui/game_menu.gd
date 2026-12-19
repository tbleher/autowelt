class_name GameMenu
extends CanvasLayer
## The menu: choose a level, credits, device information and the version.
## The game is paused while it is open. Built in code; works with touch, mouse,
## keyboard and gamepad. Further settings belong on the main page.

## A newer version of the web build is ready to be loaded.
signal update_found

enum Page { MAIN, CREDITS, DEVICE }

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

var _game: Game
var _car: Car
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
var _copy_button: Button

var _title: Label
var _back: Button
var _scroll: ScrollContainer
var _content: VBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	_build()
	if BuildInfo.get_page():
		_update_callback = JavaScriptBridge.create_callback(_on_update_available)
		# Later, when the name of the first level has gone and nothing else loads.
		get_tree().create_timer(UPDATE_CHECK_DELAY).timeout.connect(_check_update)


## Called by the HUD before the first level starts.
func setup(game: Game, car: Car) -> void:
	_game = game
	_car = car
	if game:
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
	get_tree().paused = true
	_measure_page(false)
	show()
	_show_page(Page.MAIN)
	_check_update()


func close() -> void:
	hide()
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
	for side: String in ["left", "right"]:
		frame.add_theme_constant_override("margin_" + side, roundi(margin))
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
	if page != Page.MAIN:
		_back.grab_focus()


func _fill_main() -> void:
	if _update_ready:
		var update := _make_button("Neue Version verfügbar – jetzt laden", _load_update)
		update.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
		_content.add_child(update)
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
	_content.add_child(_make_heading("Mehr"))
	var more := _make_grid(3)
	more.add_child(_make_button("Über das Spiel", _show_page.bind(Page.CREDITS)))
	more.add_child(_make_button("Geräteinfo", _show_page.bind(Page.DEVICE)))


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
			+ "bis du sie kopierst und weitergibst."))
	_copy_button = _make_button("Kopieren", _copy.bind(report))
	_copy_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_content.add_child(_copy_button)
	_content.add_child(_make_text(report))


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


func _make_grid(columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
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
