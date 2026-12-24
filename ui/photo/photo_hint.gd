class_name PhotoHint
extends Control
## Says which key photographs, while there is an animal to photograph. The touch controls
## have a button for it instead.

const SIZE := Vector2(190, 52)

## Set by the HUD.
var offer := PhotoMode.Offer.NONE:
	set(value):
		if value != offer:
			offer = value
			visible = value != PhotoMode.Offer.NONE
			queue_redraw()

var _gamepad := false
var _time := 0.0


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -SIZE.x / 2.0
	offset_right = SIZE.x / 2.0
	offset_top = -SIZE.y - 28.0
	offset_bottom = -28.0
	pivot_offset = SIZE / 2.0


func _input(event: InputEvent) -> void:
	var pad := event is InputEventJoypadButton or event is InputEventJoypadMotion
	if pad != _gamepad and (pad or event is InputEventKey):
		_gamepad = pad
		queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	scale = Vector2.ONE * PhotoMode.get_pulse(offer, _time)


func _draw() -> void:
	var loud := offer == PhotoMode.Offer.LOUD
	draw_style_box(PhotoCard._make_box(Color(PhotoMode.GREEN, 0.92) if loud else Color(0, 0, 0, 0.35), 0.0, 10),
			Rect2(Vector2.ZERO, SIZE))
	var color := Color.WHITE if loud else Color(1, 1, 1, 0.85)
	PhotoMode.draw_camera(self, Vector2(38, 27), 34.0, color, PhotoMode.GREEN if loud else Color(0.2, 0.2, 0.2))
	var text := "R-Stick: Foto" if _gamepad else "F: Foto"
	draw_string(get_theme_default_font(), Vector2(64, 33), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, color)
