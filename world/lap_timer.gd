class_name LapTimer
extends Node3D
## Measures the player's lap times. Its `LapGate` children are, in driving
## order, the start and finish line and then checkpoints, which a lap must pass
## in order, so that cutting across does not count. The HUD shows the times.
## The best time per level and vehicle is kept in user://lap_times.cfg.

signal lap_started
## `record` is true if the lap beat the best time.
signal lap_finished(time: float, record: bool)
## A lap was given up: a checkpoint was missed or the vehicle changed.
signal lap_cancelled

const SAVE_PATH := "user://lap_times.cfg"
## A car that moves further in one physics frame was put somewhere (rescue,
## start), which never counts as crossing a line.
const MAX_STEP := 10.0

## Whether a lap is being timed.
var running := false
## Seconds of the lap being timed.
var time := 0.0
## Seconds of the last finished lap, or INF.
var last_time := INF
## Best seconds for this level and the current vehicle, or INF.
var best_time := INF
## Where best times are kept; empty keeps them only while the level is loaded
## (tests use that, so as not to touch the player's records).
var save_path := SAVE_PATH

var _gates: Array[LapGate] = []
var _next := 0
var _car: Car
var _last_position := Vector3.INF


func _ready() -> void:
	for child in get_children():
		if child is LapGate:
			_gates.append(child)
	if _gates.is_empty():
		push_warning("LapTimer needs LapGate children")
	_car = get_tree().get_first_node_in_group("player") as Car
	if _car:
		_car.vehicle_changed.connect(_on_vehicle_changed)
		best_time = _load_best()


func _physics_process(delta: float) -> void:
	if _car == null or _gates.is_empty():
		return
	if running:
		time += delta
	var here := _car.global_position
	var from := _last_position
	_last_position = here
	if from == Vector3.INF or from.distance_to(here) > MAX_STEP:
		return
	# Crossing the finish line always ends or restarts a lap; a lap that missed
	# a checkpoint starts again without a time.
	var t := _gates[0].crossing(from, here)
	if t >= 0.0:
		# The line was crossed (1 - t) of a frame ago.
		var past := (1.0 - t) * delta
		if running and _next == 0:
			_finish(time - past)
		elif running:
			lap_cancelled.emit()
		_start(past)
	elif running and _next > 0 and _gates[_next].crossing(from, here) >= 0.0:
		_next = (_next + 1) % _gates.size()


func _start(already: float) -> void:
	running = true
	time = already
	_next = 1 % _gates.size()
	lap_started.emit()


func _finish(lap: float) -> void:
	last_time = lap
	var record := lap < best_time
	if record:
		best_time = lap
		_save_best()
	lap_finished.emit(lap, record)


func _on_vehicle_changed(_spec: CarSpec) -> void:
	if running:
		running = false
		lap_cancelled.emit()
	last_time = INF
	best_time = _load_best()


func _key() -> String:
	return _car.spec.resource_path.get_file().get_basename() if _car.spec else "car"


func _section() -> String:
	var level := owner if owner else get_parent()
	return level.scene_file_path.get_file().get_basename() if level else "level"


func _load_best() -> float:
	var file := ConfigFile.new()
	if save_path.is_empty() or file.load(save_path) != OK:
		return INF
	return file.get_value(_section(), _key(), INF)


func _save_best() -> void:
	if save_path.is_empty():
		return
	var file := ConfigFile.new()
	file.load(save_path)
	file.set_value(_section(), _key(), best_time)
	file.save(save_path)


## "1:02,35": minutes, seconds and hundredths, German style.
static func format(seconds: float) -> String:
	if is_inf(seconds):
		return "–:––,––"
	var hundredths := roundi(seconds * 100.0)
	return "%d:%02d,%02d" % [hundredths / 6000, hundredths / 100 % 60, hundredths % 100]
