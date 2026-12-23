class_name Race
extends Node3D
## A race against computer drivers in the same vehicle as the player's, on a level with a LapTimer
## and a RacingLine. All stand on a grid behind the finish line until the light turns green.
## The gates of the LapTimer must be passed in order, so short cuts do not count.

signal started
## The player crossed the finish line.
signal finished(place: int, time: float)

enum Phase { OFF, GRID, RUNNING }

## The levels of opponents: name in the menu, pace of the fastest and of the slowest.
const STRENGTHS: Array[Array] = [["Leicht", 0.76, 0.66], ["Mittel", 0.88, 0.78], ["Schwer", 1.0, 0.92]]
const GROUP := &"races"
## The minimap shows this group as dots.
const DOT_GROUP := &"traffic_cars"
## A car has its paint's colour there.
const DOT_COLOR := &"dot_color"
## Seconds from one red column of lamps to the next, from the last one to green, and how
## long green stays.
const LAMP_TIME := 0.6
const HOLD_TIME := 1.0
const GREEN_TIME := 4.0
## A new race is offered so long after the player's finish; then the opponents leave.
const AGAIN_TIME := 20.0
const MAX_STEP := 10.0

@export var line: RacingLine
@export var lap_timer: LapTimer
@export_range(1, 20, 1) var laps := 3
@export_range(1, 7, 1) var opponents := 3
## The opponents' colours, by preference. Those like the player's own are left out.
@export var colors: Array[Color] = [
	Color(0.13, 0.4, 0.9), Color(1.0, 0.76, 0.1), Color(0.15, 0.62, 0.25), Color(0.82, 0.13, 0.11),
	Color(0.55, 0.25, 0.75), Color(0.92, 0.92, 0.95), Color(0.1, 0.72, 0.75), Color(0.95, 0.4, 0.65)]
## The materials of the start lamps in the level's model.
@export var lamp_materials: Array[String] = ["Lamp_Red_On", "Lamp_Off"]
@export_group("Grid")
## From the finish line to the first car, and from one car to the next.
@export_range(2, 30, 0.5, "suffix:m") var first_distance := 8.0
@export_range(4, 20, 0.5, "suffix:m") var row_distance := 7.0
## How far to the left and right of the middle the cars stand.
@export_range(0, 6, 0.1, "suffix:m") var side_distance := 2.3

var phase := Phase.OFF
## Seconds since the light turned green.
var time := 0.0
## The player's result, or 0 before the finish.
var final_place := 0
var strength := 1

## All cars of the race; the player's comes first.
var racers: Array[Racer] = []

var _phase_time := 0.0
var _lamps := StartLamps.new()
var _gates: Array[LapGate] = []
## Where the gates are on the line.
var _gate_at: PackedInt32Array = []


class Racer:
	var car: Car
	var driver: RaceDriver
	## Gates passed since the start, the finish line included.
	var gates := 0
	var last_position := Vector3.INF
	var index := 0
	## Counts up along the race; whoever has more is ahead.
	var progress := 0.0
	var finish_time := INF


func _ready() -> void:
	add_to_group(GROUP)
	# Before the cars, so that they get this step's state.
	process_physics_priority = -2
	add_child(_lamps)
	for child in lap_timer.get_children():
		if child is LapGate:
			_gates.append(child)
			_gate_at.append(line.find_nearest((child as LapGate).global_position))
	# The level's ground has merged its meshes by then.
	_lamps.take_over.call_deferred(owner if owner else get_parent(), lamp_materials, -line.direction(_gate_at[0]))


func _exit_tree() -> void:
	stop()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart_run") and can_restart():
		start(strength)
		get_viewport().set_input_as_handled()


func is_active() -> bool:
	return phase != Phase.OFF


func can_restart() -> bool:
	return is_active() and final_place > 0


func start(with_strength: int) -> void:
	stop()
	strength = with_strength
	var player := get_tree().get_first_node_in_group(&"player") as Car
	lap_timer.set_paused(true)
	_add_racer(player)
	var fastest: float = STRENGTHS[strength][1]
	var slowest: float = STRENGTHS[strength][2]
	var paints := _choose_colors(player)
	for i in opponents:
		var share := float(i) / maxi(opponents - 1, 1)
		_add_racer(_make_opponent(player, i, paints[i % paints.size()]), lerpf(fastest, slowest, share))
	var cars: Array[Car] = []
	for racer in racers:
		cars.append(racer.car)
	# The player starts last, the fastest opponent first.
	for i in racers.size():
		var racer := racers[i]
		_place_on_grid(racer.car, i - 1 if i > 0 else racers.size() - 1)
		racer.car.held = true
		racer.index = line.find_nearest(racer.car.global_position)
		if racer.driver:
			racer.driver.others = cars
			racer.driver.find_place()
	player.vehicle_changed.connect(_on_vehicle_changed)
	phase = Phase.GRID
	_phase_time = 0.0
	time = 0.0
	final_place = 0
	started.emit()


## Ends the race: the opponents leave and lap times count again.
func stop() -> void:
	if phase == Phase.OFF:
		return
	phase = Phase.OFF
	_lamps.show_state(0, false)
	var player := racers[0].car
	for racer in racers.slice(1):
		racer.car.queue_free()
	racers.clear()
	if is_instance_valid(player):
		player.held = false
		player.vehicle_changed.disconnect(_on_vehicle_changed)
	if is_instance_valid(lap_timer):
		lap_timer.set_paused(false)


## The player's place, 1 is the first.
func get_place() -> int:
	if final_place > 0:
		return final_place
	var place := 1
	for racer in racers.slice(1):
		if _is_ahead(racer, racers[0]):
			place += 1
	return place


## The player's time so far, or at the finish.
func get_time() -> float:
	return racers[0].finish_time if final_place > 0 else time


## The lap the player is in, from 1 on.
func get_lap() -> int:
	return clampi((racers[0].gates - 1) / _gates.size() + 1, 1, laps)


## Whether the player drove past a gate, which must be passed first.
func has_missed_gate() -> bool:
	var player := racers[0]
	if final_place > 0 or player.gates == 0:
		return false
	var past := posmod(player.index - _gate_at[player.gates % _gates.size()], line.size())
	return past * line.get_step() > 15.0 and past < line.size() / 4


func _physics_process(delta: float) -> void:
	if phase == Phase.OFF:
		return
	_phase_time += delta
	if phase == Phase.GRID:
		for racer in racers:
			_follow(racer, delta)
		_lamps.show_state(int(_phase_time / LAMP_TIME), false)
		if _phase_time >= _lamps.get_count() * LAMP_TIME + HOLD_TIME:
			phase = Phase.RUNNING
			_lamps.show_state(_lamps.get_count(), true)
			for racer in racers:
				racer.car.held = false
		return
	time += delta
	if time > GREEN_TIME and time - delta <= GREEN_TIME:
		_lamps.show_state(0, false)
	for racer in racers:
		_follow(racer, delta)
	if final_place > 0 and time - racers[0].finish_time > AGAIN_TIME:
		stop()


func _add_racer(car: Car, pace := 0.0) -> void:
	var racer := Racer.new()
	racer.car = car
	if pace > 0.0:
		racer.driver = RaceDriver.new(car, line, pace)
		car.driver = racer.driver
	racers.append(racer)


## The player keeps the vehicle's own colour; nobody else gets one like it.
func _choose_colors(player: Car) -> Array[Color]:
	var own := (player.get_node("Model") as CarModel).get_paint()
	return colors.filter(func(color: Color) -> bool:
		return Vector3(color.r - own.r, color.g - own.g, color.b - own.b).length() > 0.45)


func _make_opponent(player: Car, number: int, color: Color) -> Car:
	var car := (load(player.scene_file_path) as PackedScene).instantiate() as Car
	car.name = "Opponent%d" % (number + 1)
	car.remove_from_group(&"player")
	car.add_to_group(DOT_GROUP)
	car.vehicles = [player.spec]
	car.selected = 0
	# Traffic, not ground: the camera must not avoid it, nor rescues stand on it.
	car.collision_layer = 4
	add_child(car)
	(car.get_node("Model") as CarModel).paint(color)
	car.set_meta(DOT_COLOR, color)
	# The keys for siren, lights and vehicles are the player's.
	for node: Node in [car] + car.find_children("*", "", true, false):
		node.set_process_unhandled_input(false)
	return car


func _place_on_grid(car: Car, slot: int) -> void:
	var back := first_distance + slot * row_distance
	var at := _gate_at[0] - roundi(back / line.get_step())
	# Beside the middle of the road rather than beside the line, which may be at its edge.
	var middle := (line.left[posmod(at, line.size())] - line.right[posmod(at, line.size())]) / 2.0
	var aside := middle + side_distance * (1.0 if slot % 2 == 0 else -1.0)
	var place := Transform3D(Basis.looking_at(line.direction(at), Vector3.UP, true),
			line.point(at) + line.leftwards(at) * aside + Vector3.UP * 0.5)
	if car.driver:
		car.enter_world(owner if owner else get_parent(), place)
	else:
		car.start_again_at(place)


func _follow(racer: Racer, delta: float) -> void:
	var here := racer.car.global_position
	var from := racer.last_position
	racer.last_position = here
	racer.index = line.follow(here, racer.index)
	if from == Vector3.INF:
		return
	var next := racer.gates % _gates.size()
	if from.distance_to(here) <= MAX_STEP:
		var t := _gates[next].crossing(from, here)
		if t >= 0.0:
			racer.gates += 1
			if racer.gates == laps * _gates.size() + 1 and is_inf(racer.finish_time):
				racer.finish_time = time - (1.0 - t) * delta
				_on_finish(racer)
	# Between two gates by the way along the line, but never more than up to the next gate.
	if racer.gates > 0:
		var last := _gate_at[(racer.gates - 1) % _gates.size()]
		var part := posmod(_gate_at[racer.gates % _gates.size()] - last, line.size())
		var gone := posmod(racer.index - last, line.size())
		racer.progress = racer.gates + (minf(float(gone) / part, 1.0) if gone < line.size() * 3 / 4 else 0.0)
	else:
		racer.progress = -float(posmod(_gate_at[0] - racer.index, line.size())) / line.size()


func _on_finish(racer: Racer) -> void:
	if racer.driver:
		return
	final_place = 1
	for other in racers.slice(1):
		if other.finish_time < racer.finish_time:
			final_place += 1
	finished.emit(final_place, racer.finish_time)


func _is_ahead(one: Racer, other: Racer) -> bool:
	if is_inf(one.finish_time) and is_inf(other.finish_time):
		return one.progress > other.progress
	return one.finish_time < other.finish_time


func _on_vehicle_changed(_spec: CarSpec) -> void:
	# All drive the same vehicle, so another one means another race.
	stop.call_deferred()
