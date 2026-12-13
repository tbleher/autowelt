class_name TrafficRoute
extends Path3D
## A closed route in the right-hand lane with cars that drive along it for ever.
## Draw it in the editor; where it passes a Junction, the cars obey its rules.

const CAR := preload("res://world/traffic/traffic_car.tscn")
## Distance between the points the route is worked out at.
const STEP := 1.0
## Cars do not start closer than this to each other or to the player.
const START_GAP := 18.0

## A passage through a junction, in metres along the route.
class Crossing:
	var junction: Junction
	var enter: float
	var length: float
	var direction: Vector3
	var way: PackedVector2Array

## One car is created for each model.
@export var models: Array[PackedScene] = []
@export_range(10, 100, 5, "suffix:km/h") var speed_limit_kmh := 40.0
## Sideways acceleration in bends; lower values make the cars slower there.
@export_range(1, 8, 0.1, "suffix:m/s²") var max_cornering := 3.0

var length := 0.0
var crossings: Array[Crossing] = []

var _points: PackedVector3Array = []
var _speeds: PackedFloat32Array = []


func _ready() -> void:
	# The junctions may come later in the scene.
	_set_up.call_deferred()


func get_point(offset: float) -> Vector3:
	var place := fposmod(offset, length) / length * _points.size()
	var index := int(place) % _points.size()
	return _points[index].lerp(_points[(index + 1) % _points.size()], place - int(place))


func get_direction(offset: float) -> Vector3:
	return (get_point(offset + 0.5) - get_point(offset - 0.5)).normalized()


func get_speed(offset: float) -> float:
	return _speeds[int(fposmod(offset, length) / length * _speeds.size()) % _speeds.size()]


## Follows a car: returns the offset near the last one that is closest to it.
func find_offset(place: Vector3, last: float) -> float:
	var best := last
	var nearest := INF
	for i in range(-6, 13):
		var offset := last + i * 0.5
		var distance := get_point(offset).distance_squared_to(place)
		if distance < nearest:
			nearest = distance
			best = offset
	return fposmod(best, length)


## Whether a car could be put down here: not in a junction or near another car.
func is_free(offset: float, gap := START_GAP, except: TrafficCar = null) -> bool:
	for crossing in crossings:
		if fposmod(offset - crossing.enter + 8.0, length) < crossing.length + 12.0:
			return false
	var place := get_point(offset)
	var others := get_tree().get_nodes_in_group(TrafficCar.GROUP) + get_tree().get_nodes_in_group(&"player")
	return others.all(func(other: Node3D) -> bool:
		return other == except or other.global_position.distance_to(place) > gap)


func _set_up() -> void:
	if curve == null or curve.get_baked_length() < 50.0:
		push_warning("Route %s is too short" % name)
		return
	length = curve.get_baked_length()
	var count := int(length / STEP)
	for i in count:
		_points.append(global_transform * curve.sample_baked(length * i / count, true))
	_find_speeds()
	_find_crossings()
	for i in models.size():
		_add_car(models[i], length * i / models.size())


func _find_speeds() -> void:
	var count := _points.size()
	for i in count:
		# The bend over a few metres, so that small kinks do not matter.
		var before := _points[i] - _points[i - 3]
		var after := _points[(i + 3) % count] - _points[i]
		var bend := absf(before.signed_angle_to(after, Vector3.UP)) / (3.0 * STEP)
		_speeds.append(minf(speed_limit_kmh / 3.6, sqrt(max_cornering / maxf(bend, 0.001))))
	# Brake in time for the bends. Two rounds, because the route is closed.
	for i in range(count * 2 - 1, -1, -1):
		var next := _speeds[(i + 1) % count]
		_speeds[i % count] = minf(_speeds[i % count], sqrt(next * next + 2.0 * TrafficCar.SOFT_BRAKING * STEP))


func _find_crossings() -> void:
	var count := _points.size()
	for junction: Junction in get_tree().get_nodes_in_group(Junction.GROUP):
		var inside := func(i: int) -> bool:
			return _points[posmod(i, count)].distance_to(junction.global_position) < junction.radius
		for i in count:
			if not inside.call(i) or inside.call(i - 1):
				continue
			var crossing := Crossing.new()
			crossing.junction = junction
			crossing.enter = length * i / count
			crossing.direction = get_direction(crossing.enter)
			var j := i
			while inside.call(j) and j < i + count:
				crossing.way.append(Vector2(_points[j % count].x, _points[j % count].z))
				j += 1
			crossing.length = length * (j - i) / count
			crossings.append(crossing)
	crossings.sort_custom(func(a: Crossing, b: Crossing) -> bool: return a.enter < b.enter)


func _add_car(model: PackedScene, offset: float) -> void:
	for i in int(length / 5.0):
		if is_free(offset + i * 5.0):
			var car := CAR.instantiate() as TrafficCar
			car.route = self
			car.model = model
			add_child(car)
			car.put_on_route(offset + i * 5.0)
			return
	push_warning("No room for all cars on route " + name)
