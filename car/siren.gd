class_name Siren
extends AudioStreamPlayer3D
## Siren of the emergency vehicles. It only sounds together with the blue
## lights: switching it on also switches them on, switching them off ends it.

const FADE_TIME := 0.08

@export_range(-40, 6, 0.5, "suffix:dB") var siren_volume_db := -12.0

var active := false

var _level := 0.0

@onready var _blue_lights: BlueLights = $"../Model/BlueLights"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("siren") and stream:
		active = not active
		if active:
			_blue_lights.active = true


func _process(delta: float) -> void:
	if not _blue_lights.active:
		active = false
	# A short fade avoids a click.
	_level = move_toward(_level, 1.0 if active else 0.0, delta / FADE_TIME)
	volume_linear = db_to_linear(siren_volume_db) * _level
	if _level > 0.0 and not playing:
		play()
	elif _level == 0.0 and playing:
		stop()


## Takes the siren of a new vehicle. It starts silent.
func set_siren(new_stream: AudioStream) -> void:
	active = false
	_level = 0.0
	stop()
	stream = new_stream
