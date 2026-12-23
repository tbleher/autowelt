class_name StartLights
extends Control
## The traffic light at the start of a race, at the top of the screen. The HUD sets `light`.

const COLORS: Array[Color] = [Color(1.0, 0.15, 0.1), Color(1.0, 0.75, 0.1), Color(0.2, 0.95, 0.3)]

## Radius of a lamp.
@export_range(5, 80, 1, "suffix:px") var lamp_size := 27.0

var light := Race.Light.OFF:
	set(value):
		if value != light:
			light = value
			visible = light != Race.Light.OFF
			queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _draw() -> void:
	var gap := lamp_size * 2.6
	var box := Vector2(gap * 3.0, lamp_size * 2.8)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.09, 0.9)
	style.set_corner_radius_all(roundi(lamp_size * 0.6))
	draw_style_box(style, Rect2((size - box) / 2.0, box))
	for i in COLORS.size():
		var at := size / 2.0 + Vector2(gap * (i - 1), 0.0)
		var on := i == light
		draw_circle(at, lamp_size, COLORS[i] if on else COLORS[i].darkened(0.8), true, -1.0, true)
		if on:
			draw_circle(at, lamp_size * 0.55, COLORS[i].lightened(0.5), true, -1.0, true)
