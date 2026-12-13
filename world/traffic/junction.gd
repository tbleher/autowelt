class_name Junction
extends Node3D
## A place where traffic routes meet. Cars ask here before they enter: they need
## a green light, if there are TrafficLight children, and a free way. Cars whose
## ways do not touch may cross at the same time; otherwise the first one wins.
## Must be turned so that its axes follow the roads.

const GROUP := &"junctions"
## Ways closer together than this get in each other's way.
const CLEARANCE := 3.2

## Cars stop at this distance from the centre.
@export_range(3, 40, 0.5, "suffix:m") var radius := 6.5

@export_group("Traffic lights")
@export_range(1, 60, 0.5, "suffix:s") var green_time := 9.0
@export_range(0.5, 10, 0.1, "suffix:s") var yellow_time := 2.0
## Everybody has red, so that the junction can empty.
@export_range(0, 10, 0.1, "suffix:s") var all_red_time := 2.0
@export_range(0, 5, 0.1, "suffix:s") var red_yellow_time := 1.0
## Shifts the rhythm against other junctions.
@export_range(0, 60, 0.5, "suffix:s") var time_offset := 0.0

@export_group("Emergency vehicles")
## From this distance the lights turn green for a siren.
@export_range(0, 200, 5, "suffix:m") var priority_distance := 90.0
## After this time the other roads get their turn again, in case the emergency
## vehicle just stands there.
@export_range(1, 120, 1, "suffix:s") var priority_time := 25.0
## Nobody else enters once a moving emergency vehicle is this close.
@export_range(0, 100, 5, "suffix:m") var clear_distance := 45.0

var _time := 0.0
# Direction in which an emergency vehicle is approaching, or zero.
var _priority := Vector3.ZERO
var _priority_used := 0.0
var _must_clear := false
var _lights: Array[TrafficLight] = []
# Car -> the way it takes through the junction
var _crossing: Dictionary[TrafficCar, PackedVector2Array] = {}


func _ready() -> void:
	add_to_group(GROUP)
	_time = time_offset
	for child in get_children():
		if child is TrafficLight:
			_lights.append(child)
	_update_lights()


func _physics_process(delta: float) -> void:
	_look_for_emergency()
	_priority_used = 0.0 if _priority == Vector3.ZERO else _priority_used + delta
	if _priority == Vector3.ZERO or _priority_used > priority_time or not _make_green(_priority):
		_time += delta
	_update_lights()


## What cars driving in the given direction see. Without lights it is always green.
func get_signal(direction: Vector3) -> TrafficLight.Phase:
	if _lights.is_empty():
		return TrafficLight.Phase.GREEN
	var local := global_basis.inverse() * direction
	var half := red_yellow_time + green_time + yellow_time + all_red_time
	var time := fmod(_time + (0.0 if absf(local.x) > absf(local.z) else half), half * 2.0)
	if time < red_yellow_time:
		return TrafficLight.Phase.RED_YELLOW
	if time < red_yellow_time + green_time:
		return TrafficLight.Phase.GREEN
	if time < red_yellow_time + green_time + yellow_time:
		return TrafficLight.Phase.YELLOW
	return TrafficLight.Phase.RED


## Lets a car in if its way is free. It must call leave() afterwards.
func try_enter(car: TrafficCar, way: PackedVector2Array) -> bool:
	if _crossing.has(car):
		return true
	# The road the emergency vehicle comes from may still empty.
	if _must_clear and Vector3(way[1].x - way[0].x, 0.0, way[1].y - way[0].y).normalized().dot(_priority) < 0.7:
		return false
	for other in _crossing:
		# Cars from the same road simply follow each other.
		var same_road := way[0].distance_to(_crossing[other][0]) < 2.0
		if not same_road and _touch(way, _crossing[other]):
			return false
	_crossing[car] = way
	return true


func leave(car: TrafficCar) -> void:
	_crossing.erase(car)


func _touch(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for p in a:
		for q in b:
			if p.distance_squared_to(q) < CLEARANCE * CLEARANCE:
				return true
	return false


func _look_for_emergency() -> void:
	_priority = Vector3.ZERO
	_must_clear = false
	for player: Node3D in get_tree().get_nodes_in_group(&"player"):
		var car := player as Car
		if car == null or not car.has_right_of_way():
			continue
		var way := global_basis.inverse() * (global_position - car.global_position)
		way.y = 0.0
		var distance := way.length()
		# It must be on one of the roads of this junction and head for it. Generous
		# limits, so that it already counts while leaving a roundabout.
		var along_x := absf(way.x) > absf(way.z)
		if distance > priority_distance or minf(absf(way.x), absf(way.z)) > 12.0:
			continue
		var direction := global_basis * (Vector3(signf(way.x), 0, 0) if along_x else Vector3(0, 0, signf(way.z)))
		if car.global_basis.z.dot(direction) < 0.3:
			continue
		_priority = direction
		_must_clear = distance < clear_distance and car.linear_velocity.length() > 2.0


## Brings the lights to green for a direction as fast as is safe. Returns true
## while the clock must stand still to keep them green.
func _make_green(direction: Vector3) -> bool:
	var own := get_signal(direction)
	if own == TrafficLight.Phase.GREEN:
		return true
	# End the green of the crossing road; everything after that takes its time.
	var half := red_yellow_time + green_time + yellow_time + all_red_time
	var time := fmod(_time, half)
	if own == TrafficLight.Phase.RED and time < red_yellow_time + green_time:
		_time += red_yellow_time + green_time - time
	return false


func _update_lights() -> void:
	for light in _lights:
		light.show_signal(get_signal(light.global_basis.x))
