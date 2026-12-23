class_name LapTimer
extends Node3D
## Measures the player's lap times. Its `LapGate` children are, in driving
## order, the start and finish line and then checkpoints, which a lap must pass
## in order, so that cutting across does not count. The HUD shows the times.
## The best lap per level and vehicle is kept as a LapRecord in user://laps/,
## and a GhostCar drives it again while the player drives the next one.
##
## With `one_way` it times a run from the first gate to the last one, such as a
## downhill. There a missed gate only costs `penalty`; leaving the course ends the run.
## A level can have several of those, but only one runs at a time.

signal lap_started
## `record` is true if the lap beat the best time.
signal lap_finished(time: float, record: bool)
## A lap was given up: a checkpoint was missed or the vehicle changed.
signal lap_cancelled
## At each checkpoint and at the finish: seconds behind the best lap there
## (negative: ahead). Only when there is a best lap.
signal split(difference: float)
## Gates of a one-way run were missed, and cost this many seconds.
signal gates_missed(seconds: float)
## The car was put back to the start of a one-way run (action restart_run).
signal restarted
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
## On a one-way run, so many gates in a row may be passed by far outside. Who
## leaves out more has taken a short cut: the run ends.
const MAX_SKIPPED := 2
## The HUD shows the times of a one-way run near its start and so long after it.
const SHOW_DISTANCE := 35.0
const SHOW_SECONDS := 12.0
## Waits this far before the start line for a new attempt.
const RESTART_DISTANCE := 9.0
const ONE_WAY_GROUP := "one_way_timers"

## The first gate is the start and the last one the finish, instead of laps.
@export var one_way := false
## Added to the time for each missed gate of a one-way run.
@export_range(0, 30, 0.5, "suffix:s") var penalty := 3.0
## A one-way run ends this far from the next gate.
@export_range(20, 500, 5, "suffix:m") var give_up_distance := 120.0
## Raise this when the track itself changes, which the fingerprint cannot see: the best laps of
## this timer are then dropped.
@export_range(1, 100, 1) var track_version := 1
## Tells the records of several timers in one level apart. Changing it loses them.
@export var record_name := ""
## The start of a one-way run on the minimap.
@export var flag_color := Color(0.9, 0.2, 0.15)

## Whether a lap is being timed.
var running := false
## Seconds of the lap being timed, without penalties.
var time := 0.0
## Gates missed so far on a one-way run.
var missed := 0
## Seconds with penalties.
var total: float:
	get:
		return time + missed * penalty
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

var _paused := false
var _gates: Array[LapGate] = []
var _next := 0
var _car: Car
var _ghost: GhostCar
var _lap: LapRecord
var _frames := 0
var _last_position := Vector3.INF
## Seconds since a one-way run ended, at the finish or on the way.
var _since_end := INF


func _ready() -> void:
	for child in get_children():
		if child is LapGate:
			_gates.append(child)
	if one_way:
		add_to_group(ONE_WAY_GROUP)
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
		# Or another timer in the level would switch it back.
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("restart_run") and can_restart():
		restart()
		get_viewport().set_input_as_handled()


## No lap is timed meanwhile, such as in a race, where another car may push.
func set_paused(paused: bool) -> void:
	_paused = paused
	running = false
	_last_position = Vector3.INF
	if _ghost:
		_ghost.visible = false


## Whether a new attempt is offered: for a while after a one-way run.
func can_restart() -> bool:
	return one_way and not running and _since_end < SHOW_SECONDS


## Puts the car before the start, standing.
func restart() -> void:
	var start := _gates[0].global_transform.orthonormalized()
	var place := start * Vector3(0, 0, -RESTART_DISTANCE)
	var query := PhysicsRayQueryParameters3D.create(place + Vector3.UP * 5.0, place + Vector3.DOWN * 10.0, 1, [_car.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		place = hit.position
	_car.start_again_at(Transform3D(start.basis, place + Vector3.UP * 0.5))
	_last_position = Vector3.INF
	_since_end = INF
	restarted.emit()


func _physics_process(delta: float) -> void:
	if _car == null or _gates.is_empty() or _paused:
		return
	_since_end += delta
	if running:
		time += delta
	var here := _car.global_position
	var from := _last_position
	_last_position = here
	if from != Vector3.INF and from.distance_to(here) <= MAX_STEP:
		if one_way:
			_check_run(from, here, delta)
		else:
			_check_gates(from, here, delta)
	if running and one_way and here.distance_to(_gates[_next].global_position) > give_up_distance:
		_cancel()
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


## Like _check_gates, for a run from the first gate to the last.
func _check_run(from: Vector3, here: Vector3, delta: float) -> void:
	var t := _gates[0].crossing(from, here)
	if t >= 0.0:
		_start((1.0 - t) * delta)
		return
	if not running:
		return
	for i in range(_next, mini(_next + MAX_SKIPPED + 1, _gates.size())):
		t = _gates[i].passing(from, here)
		if t < 0.0:
			continue
		var before := missed
		for j in range(_next, i):
			_gates[j].show_state(LapGate.State.MISSED)
		missed += i - _next
		var inside := _gates[i].crossing(from, here) >= 0.0
		_gates[i].show_state(LapGate.State.PASSED if inside else LapGate.State.MISSED)
		if not inside:
			missed += 1
		var at := total - (1.0 - t) * delta
		for j in range(_next, i + 1):
			_lap.splits.append(at)
		_next = i + 1
		if _next == _gates.size():
			running = false
			_since_end = 0.0
			_finish(at)
		elif best and best.splits.size() >= i:
			split.emit(at - best.splits[i - 1])
		if missed > before:
			gates_missed.emit((missed - before) * penalty)
		return
	# Further gates are crossed only after a short cut, as between two hairpins.
	for i in range(_next + MAX_SKIPPED + 1, _gates.size()):
		if _gates[i].crossing(from, here) >= 0.0:
			_cancel()
			return


func _cancel() -> void:
	running = false
	_since_end = 0.0
	for gate in _gates:
		gate.show_state(LapGate.State.AHEAD)
	lap_cancelled.emit()


## Another one-way run starts: ends this one and no longer offers a new attempt.
func _make_way() -> void:
	if running:
		_cancel()
	_since_end = INF


## Whether the times are of interest now. A one-way run may be a small part of
## a level.
func is_shown() -> bool:
	if not one_way or running or _since_end < SHOW_SECONDS:
		return true
	return _distance_to_start() < SHOW_DISTANCE


## Which of a level's timers the HUD should show: the lowest value. The one running,
## then one whose run just ended, then the one whose start is nearest.
func get_rank() -> float:
	if running:
		return -2.0
	if _since_end < SHOW_SECONDS:
		return -1.0
	return _distance_to_start()


func _distance_to_start() -> float:
	if _car == null or _gates.is_empty():
		return INF
	return _car.global_position.distance_to(_gates[0].global_position)


func _start(already: float) -> void:
	if one_way:
		for other: LapTimer in get_tree().get_nodes_in_group(ONE_WAY_GROUP):
			if other != self:
				other._make_way()
	running = true
	time = already
	missed = 0
	for gate in _gates:
		gate.show_state(LapGate.State.AHEAD)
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
		_cancel()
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
	if not record_name.is_empty():
		level_name += "_" + record_name
	return "%s/%s_%s.lap" % [save_dir, level_name, vehicle]


## A number that changes when anything changes that makes lap times
## comparable: the vehicle's handling, the grip of the grounds, the gates and
## the level's ground settings (such as run-off braking).
func fingerprint() -> int:
	var parts: Array = [RULES_VERSION]
	for property in _car.spec.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.name != "paint_fields":
			var value: Variant = _car.spec.get(property.name)
			parts.append(value.resource_path if value is Resource else value)
	var grip := _car.get_node("WheelGrip") as WheelGrip
	parts.append_array([grip.grip, grip.drag])
	for gate in _gates:
		parts.append_array([gate.global_transform, gate.half_width, gate.half_height])
	# Only there, so that records from before stay valid in other levels.
	if one_way:
		parts.append_array([penalty, grip.ice_grip, grip.ice_drag, grip.ice_straighten])
	if track_version > 1:
		parts.append(track_version)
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
