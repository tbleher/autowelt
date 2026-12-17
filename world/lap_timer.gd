class_name LapTimer
extends Node3D
## Measures the player's lap times. Its `LapGate` children are, in driving
## order, the start and finish line and then checkpoints, which a lap must pass
## in order, so that cutting across does not count. The HUD shows the times.
## The best lap per level and vehicle is kept as a LapRecord in user://laps/,
## and a GhostCar drives it again while the player drives the next one.

signal lap_started
## `record` is true if the lap beat the best time.
signal lap_finished(time: float, record: bool)
## A lap was given up: a checkpoint was missed or the vehicle changed.
signal lap_cancelled
## At each checkpoint and at the finish: seconds behind the best lap there
## (negative: ahead). Only when there is a best lap.
signal split(difference: float)
## The ghost car was switched on or off (key G).
signal ghost_toggled(on: bool)

## Raise this when a change to the physics or the cars, which the fingerprint
## cannot see, makes old records unfair; they are then no longer used.
const RULES_VERSION := 1
## A car that moves further in one physics frame was put somewhere (rescue,
## start), which never counts as crossing a line.
const MAX_STEP := 10.0
## Physics frames between two samples of the recorded lap.
const SAMPLE_EVERY := 2

## Whether a lap is being timed.
var running := false
## Seconds of the lap being timed.
var time := 0.0
## Seconds of the last finished lap, or INF.
var last_time := INF
## Best lap for this level and the current vehicle, or null.
var best: LapRecord
## Best seconds, or INF.
var best_time: float:
	get:
		return best.time if best else INF
## Folder for the best laps; empty keeps them only while the level is loaded
## (tests use that, so as not to touch the player's records).
var save_dir := "user://laps"

var _gates: Array[LapGate] = []
var _next := 0
var _car: Car
var _ghost: GhostCar
var _lap: LapRecord
var _frames := 0
var _last_position := Vector3.INF


func _ready() -> void:
	for child in get_children():
		if child is LapGate:
			_gates.append(child)
	if _gates.is_empty():
		push_warning("LapTimer needs LapGate children")
	_car = get_tree().get_first_node_in_group("player") as Car
	if _car == null:
		return
	_car.vehicle_changed.connect(_on_vehicle_changed)
	_ghost = GhostCar.new()
	_ghost.name = "Ghost"
	add_child(_ghost)
	# Levels and their ground are ready only after this node.
	_load_best.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_ghost"):
		GhostCar.enabled = not GhostCar.enabled
		ghost_toggled.emit(GhostCar.enabled)


func _physics_process(delta: float) -> void:
	if _car == null or _gates.is_empty():
		return
	if running:
		time += delta
	var here := _car.global_position
	var from := _last_position
	_last_position = here
	if from != Vector3.INF and from.distance_to(here) <= MAX_STEP:
		_check_gates(from, here, delta)
	if running:
		if _frames % SAMPLE_EVERY == 0:
			_lap.add_sample(time, _car.global_transform, (_car.get_node("Model") as CarModel).get_pose())
		_frames += 1
		_ghost.show_at(time, _car)
	else:
		_ghost.visible = false


func _check_gates(from: Vector3, here: Vector3, delta: float) -> void:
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
	elif running and _next > 0:
		t = _gates[_next].crossing(from, here)
		if t >= 0.0:
			var at := time - (1.0 - t) * delta
			_lap.splits.append(at)
			if best and best.splits.size() >= _next:
				split.emit(at - best.splits[_next - 1])
			_next = (_next + 1) % _gates.size()


func _start(already: float) -> void:
	running = true
	time = already
	_next = 1 % _gates.size()
	_lap = LapRecord.new()
	_frames = 0
	lap_started.emit()


func _finish(lap: float) -> void:
	last_time = lap
	if best:
		split.emit(lap - best.time)
	var record := lap < best_time
	if record:
		_lap.time = lap
		_lap.fingerprint = fingerprint()
		best = _lap
		_ghost.record = best
		if not save_dir.is_empty():
			best.save(_path())
	lap_finished.emit(lap, record)


func _on_vehicle_changed(_spec: CarSpec) -> void:
	if running:
		running = false
		lap_cancelled.emit()
	last_time = INF
	_load_best()


func _load_best() -> void:
	best = null
	if not save_dir.is_empty():
		best = LapRecord.load_from(_path())
		if best and best.fingerprint != fingerprint():
			best = null  # driven under other rules or handling
	_ghost.record = best
	_ghost.use_model(_car.get_node("Model") as CarModel)


func _path() -> String:
	var level := owner if owner else get_parent()
	var level_name := level.scene_file_path.get_file().get_basename() if level else "level"
	var vehicle := _car.spec.resource_path.get_file().get_basename() if _car.spec else "car"
	return "%s/%s_%s.lap" % [save_dir, level_name, vehicle]


## A number that changes when anything changes that makes lap times
## comparable: the vehicle's handling, the grip of the grounds, the gates and
## the level's ground settings (such as run-off braking).
func fingerprint() -> int:
	var parts: Array = [RULES_VERSION]
	for property in _car.spec.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var value: Variant = _car.spec.get(property.name)
			parts.append(value.resource_path if value is Resource else value)
	var grip := _car.get_node("WheelGrip") as WheelGrip
	parts.append_array([grip.grip, grip.drag])
	for gate in _gates:
		parts.append_array([gate.global_transform, gate.half_width, gate.half_height])
	var level := owner if owner else get_parent()
	for node in level.find_children("*", "Node3D", true, false):
		if node is MeshGround:
			parts.append_array([node.grounds, node.default_ground, node.slowing, node.slow_above])
	return var_to_str(parts).hash()


## "1:02,35": minutes, seconds and hundredths, German style.
static func format(seconds: float) -> String:
	if is_inf(seconds):
		return "–:––,––"
	var hundredths := roundi(seconds * 100.0)
	return "%d:%02d,%02d" % [hundredths / 6000, hundredths / 100 % 60, hundredths % 100]


## "−0,42" or "+1,05": seconds ahead or behind.
static func format_difference(seconds: float) -> String:
	var hundredths := roundi(absf(seconds) * 100.0)
	return "%s%d,%02d" % ["−" if seconds < 0.0 else "+", hundredths / 100, hundredths % 100]
