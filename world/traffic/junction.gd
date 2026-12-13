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

var _time := 0.0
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


func _update_lights() -> void:
	for light in _lights:
		light.show_signal(get_signal(light.global_basis.x))
