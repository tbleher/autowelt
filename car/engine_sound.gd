class_name EngineSound
extends Node3D
## Engine sound: recorded loops at several engine speeds (`samples`), or three
## synthesised loops for idling, coasting and pulling.
## Gears only exist here: they shape the sound, not the driving.

## Engine speeds at which the synthesised loops were made; they play at normal pitch there.
const LOOP_RPM := 3000.0
const IDLE_LOOP_RPM := 900.0
const GEARS_TOP_SPEED := 130.0

## Recorded loops; without them the synthesised loops play.
@export var samples: EngineSamples
## Play the synthesised loops even when recorded ones are set, to compare them.
@export var use_synthesised := false
@export_range(-40, 6, 0.5, "suffix:dB") var volume_db := -6.0
@export_range(500, 1500, 50, "suffix:rpm") var idle_rpm := 900.0
@export_range(3000, 8000, 100, "suffix:rpm") var max_rpm := 5200.0
## Speed at which each gear reaches the maximum engine speed, for a vehicle with
## a top speed of GEARS_TOP_SPEED. Faster vehicles get longer gears.
@export var gear_top_speeds_kmh: Array[float] = [28.0, 50.0, 76.0, 104.0, 140.0]
## Time the throttle is cut while changing gear.
@export_range(0, 0.6, 0.01, "suffix:s") var shift_time := 0.18

var rpm := 900.0
var gear := 0

var _load := 0.0
var _shift_left := 0.0

@onready var _car: Car = get_parent()
@onready var _idle: AudioStreamPlayer3D = $Idle
@onready var _coast: AudioStreamPlayer3D = $Coast
@onready var _power: AudioStreamPlayer3D = $Power

## One player per recorded loop; only the two nearest the engine speed play.
var _coast_players: Array[AudioStreamPlayer3D] = []
var _power_players: Array[AudioStreamPlayer3D] = []


func _ready() -> void:
	if samples and not use_synthesised:
		_coast_players = _make_players(samples.coast)
		_power_players = _make_players(samples.power)
		for player in [_idle, _coast, _power]:
			player.stop()


func _make_players(streams: Array[AudioStream]) -> Array[AudioStreamPlayer3D]:
	var players: Array[AudioStreamPlayer3D] = []
	for stream in streams:
		# Same distance and bus settings as the synthesised loops.
		var player := _idle.duplicate() as AudioStreamPlayer3D
		player.autoplay = false
		player.stream = stream
		add_child(player)
		player.stop()
		players.append(player)
	return players


func _physics_process(delta: float) -> void:
	# Speed as the gears see it.
	var speed := _car.get_speed_kmh() * GEARS_TOP_SPEED / _car.spec.top_speed_kmh
	var pitch := _car.spec.engine_pitch
	_update_gear(speed)
	_shift_left = maxf(_shift_left - delta, 0.0)
	var pull := 0.0 if _shift_left > 0.0 else _car.engine_load

	var wheel_rpm := speed / gear_top_speeds_kmh[gear] * max_rpm
	# When moving off, the slipping clutch lets the engine rev above idle.
	var lowest := idle_rpm + pull * 900.0
	var target := clampf(maxf(wheel_rpm, lowest), idle_rpm, max_rpm * 1.05)
	rpm = lerpf(rpm, target, 1.0 - exp(-10.0 * delta))
	_load = lerpf(_load, pull, 1.0 - exp(-14.0 * delta))

	# Equal-power blend; the engine also gets louder with engine speed.
	var rev := inverse_lerp(idle_rpm, max_rpm, rpm)
	var level := db_to_linear(volume_db) * lerpf(0.5, 1.0, clampf(rev, 0.0, 1.0))
	if not _coast_players.is_empty():
		_mix(_coast_players, samples.coast_rpm, level * cos(_load * PI / 2.0) * 0.8, pitch)
		_mix(_power_players, samples.power_rpm, level * sin(_load * PI / 2.0), pitch)
		return

	_idle.pitch_scale = rpm / IDLE_LOOP_RPM * pitch
	_coast.pitch_scale = rpm / LOOP_RPM * pitch
	_power.pitch_scale = rpm / LOOP_RPM * pitch
	var coasting := level * cos(_load * PI / 2.0) * 0.8
	# The idle loop hands over to the coasting loop as the engine revs up.
	var revving := smoothstep(idle_rpm * 1.1, idle_rpm * 2.2, rpm)
	_idle.volume_linear = coasting * cos(revving * PI / 2.0)
	_coast.volume_linear = coasting * sin(revving * PI / 2.0)
	_power.volume_linear = level * sin(_load * PI / 2.0)


## Plays the two loops nearest the engine speed, blended by how close each is.
func _mix(players: Array[AudioStreamPlayer3D], rpms: PackedFloat32Array, volume: float,
		pitch: float) -> void:
	var upper := clampi(rpms.bsearch(rpm), 0, rpms.size() - 1)
	var lower := maxi(upper - 1, 0)
	var blend := 0.0
	if upper != lower:
		blend = clampf(log(rpm / rpms[lower]) / log(rpms[upper] / rpms[lower]), 0.0, 1.0)
	for i in players.size():
		var weight := 0.0
		if i == lower:
			weight = cos(blend * PI / 2.0)
		elif i == upper:
			weight = sin(blend * PI / 2.0)
		var player := players[i]
		if weight * volume > 0.0001:
			player.volume_linear = weight * volume
			player.pitch_scale = clampf(rpm / rpms[i] * pitch, 0.3, 3.0)
			if not player.playing:
				player.play()
		elif player.playing:
			player.stop()


func _update_gear(speed: float) -> void:
	if _car.get_forward_speed() < -0.5:
		gear = 0 # There is only one reverse gear.
		return
	if _shift_left > 0.0:
		return
	if gear < gear_top_speeds_kmh.size() - 1 and speed > gear_top_speeds_kmh[gear] * 0.95:
		gear += 1
		_shift_left = shift_time
	# Shift down well below the upshift speed so the gears do not flutter.
	elif gear > 0 and speed < gear_top_speeds_kmh[gear - 1] * 0.72:
		gear -= 1
		_shift_left = shift_time
