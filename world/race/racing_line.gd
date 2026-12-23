@tool
class_name RacingLine
extends Resource
## The line computer drivers follow around a closed track, made by tools/make_racing_line.gd.
## Must stay a @tool script: otherwise exporting saves it without its points.

## Evenly spaced along the lap, in the level's space, on the road surface.
@export var points: PackedVector3Array = []
## Asphalt beside each point where a car's middle may be, to the left and to the right.
@export var left: PackedFloat32Array = []
@export var right: PackedFloat32Array = []


func size() -> int:
	return points.size()


func point(index: int) -> Vector3:
	return points[posmod(index, points.size())]


## Average distance between two points.
func get_step() -> float:
	return get_length() / points.size()


func get_length() -> float:
	var length := 0.0
	for i in points.size():
		length += points[i].distance_to(point(i + 1))
	return length


func direction(index: int) -> Vector3:
	var way := point(index + 1) - point(index - 1)
	way.y = 0.0
	return way.normalized()


## Horizontal, to the left of the driving direction.
func leftwards(index: int) -> Vector3:
	return Vector3.UP.cross(direction(index))


## The point nearest to a place, among those from `from` on, or among all.
func find_nearest(place: Vector3, from := 0, count := -1) -> int:
	var nearest := from
	var best := INF
	for i in range(from, from + (points.size() if count < 0 else count)):
		var p := point(i)
		var distance := Vector2(p.x - place.x, p.z - place.z).length_squared()
		if distance < best:
			best = distance
			nearest = i
	return posmod(nearest, points.size())


## Like find_nearest, for something that was near point `last` just before: looks only there,
## and at all points only when that is too far away. Searching all of them for each car in each
## step was a good part of a race's cost.
func follow(place: Vector3, last: int) -> int:
	var nearest := find_nearest(place, last - 4, 12)
	if point(nearest).distance_to(place) > 20.0:
		return find_nearest(place)
	return nearest


## Radius of the bend at a point, INF where it is straight.
func radius(index: int) -> float:
	var a := point(index - 3)
	var b := point(index)
	var c := point(index + 3)
	a.y = 0.0
	b.y = 0.0
	c.y = 0.0
	var area := (b - a).cross(c - a).length() / 2.0
	if area < 0.001:
		return INF
	return (b - a).length() * (c - b).length() * (c - a).length() / (4.0 * area)
