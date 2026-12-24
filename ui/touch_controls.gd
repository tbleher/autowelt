class_name TouchControls
extends Control
## On-screen controls for touch devices: a steering stick on the left, pedals on
## the right and small buttons for the other keys at the top right.
## Every finger is tracked on its own, so steering and pedals work together.
## The controls send the same input actions as the keyboard (as events, because
## the car and the game react to action events, not only to the action state).

enum Mode { AUTO, ALWAYS, NEVER }

## AUTO shows the controls in web builds and on devices with a touchscreen.
@export var mode := Mode.AUTO
## Size of all controls (1 = sized for the default 1152 x 648 view).
@export_range(0.5, 2.0, 0.05) var controls_scale := 1.0
## Distance of the controls from the edge of the screen.
@export_range(0.0, 100.0, 1.0, "suffix:px") var margin := 28.0
## How far the stick moves for full steering.
@export_range(40.0, 200.0, 1.0, "suffix:px") var stick_radius := 90.0
## Above 1 the steering is finer near the middle of the stick.
@export_range(1.0, 3.0, 0.1) var steer_curve := 1.4
## Opacity of the controls while not pressed.
@export_range(0.05, 1.0, 0.05) var opacity := 0.35

## Pedals and buttons: action, German label, round or not.
const PADS := [
	["accelerate", "Gas", true],
	["brake_reverse", "Bremse", true],
	["handbrake", "Hand-\nbremse", true],
	["emergency", "Blaulicht", false],
	["reset_car", "Befreien", false],
	["next_car", "Fahrzeug", false],
	["change_view", "Kamera", false],
	["menu", "Menü", false],
	["build", "Bauen", false],
	["restart_run", "Nochmal", false],
	["race", "Rennen", false],
	["photo", "Foto", true],
]
## Blue lights and siren in one: greyed out for vehicles without them.
const EMERGENCY := 3
## Only there in levels where players can build.
const BUILD := 8
## This one is in the middle of the screen and only there when it is offered.
const RESTART := 9
## Only there in levels with a race, in the place of "Bauen": no level has both.
const RACE := 10
## Above the brake, only there while an animal can be photographed. Drawn on its own.
const PHOTO := 11
## Pedals, which come first.
const PEDALS := 3

## What the vehicle's blue lights do (`Car.get_emergency_state()`); set by the HUD.
var emergency_state := -1:
	set(value):
		if value != emergency_state:
			emergency_state = value
			queue_redraw()

## Whether the button for a new attempt is shown; set by the HUD.
var restart_offered := false:
	set(value):
		if value != restart_offered:
			restart_offered = value
			queue_redraw()

## Whether the level can be built in; set by the HUD.
var build_offered := false:
	set(value):
		if value != build_offered:
			build_offered = value
			queue_redraw()

## What the race button says; empty where there is no race. Set by the HUD.
var race_label := "":
	set(value):
		if value != race_label:
			race_label = value
			queue_redraw()

## Whether an animal can be photographed, and how loudly to say so; set by the HUD.
var photo_offer := PhotoMode.Offer.NONE:
	set(value):
		if value != photo_offer:
			photo_offer = value
			_photo_button.visible = value != PhotoMode.Offer.NONE
			_photo_button.queue_redraw()

var _photo_button := Control.new()
var _time := 0.0
## Rect of each pad, same order as PADS.
var _rects: Array[Rect2] = []
## Touch index pressing each pad, or -1.
var _pad_touch: PackedInt32Array = []
## Touch index on the stick, or -1.
var _stick_touch := -1
var _stick_center := Vector2.ZERO
var _stick_value := 0.0
var _stick_area := Rect2()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad_touch.resize(PADS.size())
	_pad_touch.fill(-1)
	_photo_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_photo_button.hide()
	_photo_button.draw.connect(_draw_photo_button)
	add_child(_photo_button)
	visible = mode == Mode.ALWAYS or (mode == Mode.AUTO and (OS.has_feature("web")
			or DisplayServer.is_touchscreen_available()))
	if visible:
		# Lets a mouse work the controls too, e.g. to test them in a desktop browser.
		Input.emulate_touch_from_mouse = true
	resized.connect(_layout)
	_layout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_VISIBILITY_CHANGED \
			or what == NOTIFICATION_PAUSED:
		_release_all()


func _process(delta: float) -> void:
	_time += delta
	if _photo_button.visible:
		_photo_button.scale = Vector2.ONE * PhotoMode.get_pulse(photo_offer, _time)


func _layout() -> void:
	var s := controls_scale
	var m := margin * s
	_rects.clear()
	# Pedals: gas in the corner, brake to its left, handbrake above the gas.
	var gas := 150.0 * s
	var brake := 120.0 * s
	var hand := 100.0 * s
	var gas_rect := Rect2(size.x - m - gas, size.y - m - gas, gas, gas)
	_rects.append(gas_rect)
	_rects.append(Rect2(gas_rect.position.x - 24.0 * s - brake, size.y - m - brake, brake, brake))
	_rects.append(Rect2(gas_rect.get_center().x - hand / 2.0, gas_rect.position.y - 20.0 * s - hand,
			hand, hand))
	# Buttons: two rows of three in the top right corner.
	var button := Vector2(110.0, 46.0) * s
	var gap := 10.0 * s
	for i in RESTART - PEDALS:
		var column := 2 - i % 3
		var row := floori(i / 3.0)
		_rects.append(Rect2(size.x - m - (column + 1) * button.x - column * gap,
				m * 0.6 + row * (button.y + gap), button.x, button.y))
	var restart := Vector2(220.0, 64.0) * s
	_rects.append(Rect2(Vector2((size.x - restart.x) / 2.0, 210.0), restart))
	_rects.append(_rects[BUILD])
	var photo := 108.0 * s
	_rects.append(Rect2(_rects[1].get_center().x - photo / 2.0, _rects[1].position.y - 40.0 * s - photo, photo, photo))
	_photo_button.position = _rects[PHOTO].position
	_photo_button.size = _rects[PHOTO].size
	_photo_button.pivot_offset = _photo_button.size / 2.0
	# The stick may be grabbed anywhere in the lower left part of the screen.
	_stick_area = Rect2(0.0, size.y * 0.35, size.x * 0.45, size.y * 0.65)
	if _stick_touch < 0:
		_stick_center = _stick_rest()
	queue_redraw()


## Lowest point of the buttons at the top right, so that the HUD can make room.
func get_buttons_bottom() -> float:
	var s := controls_scale
	var rows := ceili((RESTART - PEDALS) / 3.0)
	return margin * s * 0.6 + rows * (46.0 + 10.0) * s


## Left edge of the pedals (the brake), so that the HUD can keep clear of them.
func get_pedals_left() -> float:
	return _rects[1].position.x if _rects.size() > 1 else size.x


## Left edge of these buttons.
func get_buttons_left() -> float:
	return _rects[PEDALS].position.x if _rects.size() > PEDALS else size.x


func _stick_rest() -> Vector2:
	var r := stick_radius * controls_scale
	return Vector2(margin * controls_scale + r * 1.3, size.y - margin * controls_scale - r * 1.3)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_on_touch_down(event.index, event.position)
		else:
			_on_touch_up(event.index)
	elif event is InputEventScreenDrag and event.index == _stick_touch:
		_update_stick(event.position)
		get_viewport().set_input_as_handled()


func _on_touch_down(index: int, pos: Vector2) -> void:
	for i in _rects.size():
		if _pad_touch[i] < 0 and _hits(i, pos):
			_pad_touch[i] = index
			_send(PADS[i][0], true)
			get_viewport().set_input_as_handled()
			queue_redraw()
			return
	if _stick_touch < 0 and _stick_area.has_point(pos):
		# The stick centres itself under the finger, so touching never steers.
		_stick_touch = index
		_stick_center = pos
		_update_stick(pos)
		get_viewport().set_input_as_handled()


func _on_touch_up(index: int) -> void:
	for i in _pad_touch.size():
		if _pad_touch[i] == index:
			_pad_touch[i] = -1
			_send(PADS[i][0], false)
			get_viewport().set_input_as_handled()
			queue_redraw()
	if index == _stick_touch:
		_stick_touch = -1
		_stick_center = _stick_rest()
		_set_steering(0.0)
		get_viewport().set_input_as_handled()
		queue_redraw()


func _is_offered(i: int) -> bool:
	match i:
		RESTART:
			return restart_offered
		BUILD:
			return build_offered
		RACE:
			return race_label != ""
		PHOTO:
			return photo_offer != PhotoMode.Offer.NONE
	return true


func _hits(i: int, pos: Vector2) -> bool:
	if not _is_offered(i) or (i == EMERGENCY and emergency_state < 0):
		return false
	var rect := _rects[i]
	if PADS[i][2]:
		return pos.distance_to(rect.get_center()) <= rect.size.x / 2.0
	return rect.grow(4.0).has_point(pos)


func _update_stick(pos: Vector2) -> void:
	var x := clampf((pos.x - _stick_center.x) / (stick_radius * controls_scale), -1.0, 1.0)
	_set_steering(signf(x) * pow(absf(x), steer_curve))
	queue_redraw()


## Positive is right.
func _set_steering(value: float) -> void:
	if is_equal_approx(value, _stick_value):
		return
	if value <= 0.0 and _stick_value > 0.0:
		_send("steer_right", false)
	if value >= 0.0 and _stick_value < 0.0:
		_send("steer_left", false)
	_stick_value = value
	if value > 0.0:
		_send("steer_right", true, value)
	elif value < 0.0:
		_send("steer_left", true, -value)


func _release_all() -> void:
	for i in _pad_touch.size():
		if _pad_touch[i] >= 0:
			_pad_touch[i] = -1
			_send(PADS[i][0], false)
	_stick_touch = -1
	_set_steering(0.0)
	if is_inside_tree():
		_stick_center = _stick_rest()
		queue_redraw()


func _send(action: StringName, pressed: bool, strength := 1.0) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = strength if pressed else 0.0
	# Deferred, so that it is not parsed while the touch event is still handled.
	Input.parse_input_event.call_deferred(event)


func _draw() -> void:
	var font := get_theme_default_font()
	var fill := Color(0.0, 0.0, 0.0, opacity * 0.7)
	var fill_pressed := Color(1.0, 1.0, 1.0, minf(opacity * 1.5, 1.0))
	var outline := Color(0.0, 0.0, 0.0, minf(opacity * 2.0, 1.0))
	var line := Color(1.0, 1.0, 1.0, minf(opacity * 2.0, 1.0))
	var text := Color(1.0, 1.0, 1.0, minf(opacity * 2.6, 1.0))
	var font_size := roundi(18.0 * controls_scale)
	for i in _rects.size():
		if i == PHOTO or not _is_offered(i):
			continue
		var rect := _rects[i]
		var color := fill_pressed if _pad_touch[i] >= 0 else fill
		var label_text: String = race_label if i == RACE else PADS[i][1]
		var text_color := text
		var outline_color := outline
		var line_color := line
		if i == EMERGENCY:
			if emergency_state < 0:
				text_color = Color(text, text.a * 0.35)
				outline_color = Color(outline, outline.a * 0.2)
				line_color = Color(line, line.a * 0.35)
			elif emergency_state > 0 and _pad_touch[i] < 0:
				color = Color(0.15, 0.4, 1.0, minf(opacity * 2.2, 0.85))
			if emergency_state == 2:
				label_text = "Sirene"
		if PADS[i][2]:
			draw_circle(rect.get_center(), rect.size.x / 2.0, color)
			draw_circle(rect.get_center(), rect.size.x / 2.0, line_color, false, 2.0)
		else:
			draw_rect(rect, color)
			draw_rect(rect, line_color, false, 2.0)
		var lines: PackedStringArray = label_text.split("\n")
		var height := font.get_height(font_size)
		var y := rect.get_center().y - height * lines.size() / 2.0 + font.get_ascent(font_size)
		for label in lines:
			draw_string_outline(font, Vector2(rect.position.x, y), label, HORIZONTAL_ALIGNMENT_CENTER,
					rect.size.x, font_size, 4, outline_color)
			draw_string(font, Vector2(rect.position.x, y), label, HORIZONTAL_ALIGNMENT_CENTER,
					rect.size.x, font_size, text_color)
			y += height
	# Stick: a bar for the steering range and a knob.
	var r := stick_radius * controls_scale
	var c := _stick_center
	var knob := 38.0 * controls_scale
	draw_rect(Rect2(c.x - r - knob, c.y - knob * 0.5, (r + knob) * 2.0, knob), fill)
	draw_rect(Rect2(c.x - r - knob, c.y - knob * 0.5, (r + knob) * 2.0, knob), line, false, 2.0)
	var x := signf(_stick_value) * pow(absf(_stick_value), 1.0 / steer_curve) * r
	draw_circle(c + Vector2(x, 0.0), knob, fill_pressed if _stick_touch >= 0 else fill)
	draw_circle(c + Vector2(x, 0.0), knob, line, false, 2.0)
	var label_pos := Vector2(c.x - r, c.y + knob + font.get_ascent(font_size) + 4.0)
	draw_string_outline(font, label_pos, "Lenken", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, font_size, 4,
			outline)
	draw_string(font, label_pos, "Lenken", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, font_size, text)


func _draw_photo_button() -> void:
	var loud := photo_offer == PhotoMode.Offer.LOUD
	var radius := _photo_button.size.x / 2.0
	var middle := Vector2(radius, radius)
	_photo_button.draw_circle(middle, radius, Color(PhotoMode.GREEN, 0.92) if loud else Color(0, 0, 0, opacity * 0.7), true, -1.0, true)
	var color := Color.WHITE if loud else Color(1, 1, 1, minf(opacity * 2.4, 1.0))
	_photo_button.draw_arc(middle, radius, 0.0, TAU, 48, color, 3.0 if loud else 2.0, true)
	PhotoMode.draw_camera(_photo_button, middle - Vector2(0, radius * 0.2), radius * 0.86, color,
			PhotoMode.GREEN if loud else Color(0.15, 0.15, 0.15, 0.8))
	_photo_button.draw_string(get_theme_default_font(), Vector2(0, radius * 1.55), "Foto",
			HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, roundi(17.0 * controls_scale), color)
