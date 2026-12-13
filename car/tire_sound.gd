class_name TireSound
extends Node3D
## Tyre noise: rolling on hard or soft ground, plus loose ground when
## sliding and splashing in water.

@export_range(-40, 6, 0.5, "suffix:dB") var rolling_volume_db := -7.0
@export_range(-40, 6, 0.5, "suffix:dB") var skid_volume_db := -3.0
@export_range(-40, 6, 0.5, "suffix:dB") var water_volume_db := -1.0
## Speed at which the rolling noise reaches full volume.
@export_range(20, 200, 5, "suffix:km/h") var full_volume_speed_kmh := 90.0

var softness := 0.0
var skid := 0.0

var _contact := 0.0
var _wet := 0.0

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"
@onready var _dirt_player: AudioStreamPlayer3D = $Dirt
@onready var _grass_player: AudioStreamPlayer3D = $Grass
@onready var _skid_player: AudioStreamPlayer3D = $Skid
@onready var _water_player: AudioStreamPlayer3D = $Water


func _physics_process(delta: float) -> void:
	var touching := 0
	var on_soft := 0
	var slide := 0.0
	var wet := 0
	for wheel in _ground.wheels:
		if wheel.water_depth > 0.0:
			wet += 1
		if not wheel.touching:
			continue
		touching += 1
		if wheel.soft:
			on_soft += 1
		slide = maxf(slide, wheel.slide)

	var blend := 1.0 - exp(-12.0 * delta)
	_contact = lerpf(_contact, float(touching) / _ground.wheels.size(), blend)
	skid = lerpf(skid, slide, blend)
	_wet = lerpf(_wet, float(wet) / _ground.wheels.size(), blend)
	if touching > 0:
		softness = lerpf(softness, float(on_soft) / touching, blend)

	var speed := _car.linear_velocity.length() * 3.6
	var pace := clampf(speed / full_volume_speed_kmh, 0.0, 1.0)
	var rolling := db_to_linear(rolling_volume_db) * pow(pace, 0.8) * _contact * (1.0 - _wet)
	_dirt_player.volume_linear = rolling * sqrt(1.0 - softness)
	_grass_player.volume_linear = rolling * sqrt(softness) * 0.8
	_skid_player.volume_linear = db_to_linear(skid_volume_db) * skid * (1.0 - _wet)
	var splash := clampf(speed / 30.0, 0.0, 1.0)
	_water_player.volume_linear = db_to_linear(water_volume_db) * _wet * splash
	_water_player.pitch_scale = lerpf(0.75, 1.2, splash)

	_dirt_player.pitch_scale = lerpf(0.65, 1.25, pace)
	_grass_player.pitch_scale = lerpf(0.7, 1.2, pace)
	# Sliding on grass sounds duller than on dirt.
	_skid_player.pitch_scale = lerpf(0.8, 1.1, pace) * lerpf(1.0, 0.75, softness)
