class_name RescueTrail
extends RefCounted
## Remembers good places the car has driven through, so that it can be put back
## there when it is stuck. Every further rescue without getting away in between
## goes further back, and finally to the start.

## Distance between two remembered places in metres.
const SPACING := 8.0
const MAX_PLACES := 60
## The car has got away when it is this far from where it was put.
const ESCAPE_DISTANCE := 30.0

var start: Transform3D
## Whether a place is still free, such as of things built there since; null: always.
var is_free := Callable()

var _places: Array[Transform3D] = []
var _rescues := 0
var _last_rescue := Vector3.ZERO


func clear(new_start: Transform3D) -> void:
	start = new_start
	_places.clear()
	_rescues = 0


## Call this while the car drives on good ground.
func remember(place: Transform3D) -> void:
	if _rescues > 0:
		# Still near the trap: places here may be part of it.
		if place.origin.distance_to(_last_rescue) < ESCAPE_DISTANCE:
			return
		_rescues = 0
	if _places.is_empty() or place.origin.distance_to(_places.back().origin) > SPACING:
		_places.append(place)
		if _places.size() > MAX_PLACES:
			_places.pop_front()


## Returns the place to put a car that is stuck at the given position.
func rescue(position: Vector3) -> Transform3D:
	# The car may have left the last trap without touching good ground since.
	if _rescues > 0 and position.distance_to(_last_rescue) > ESCAPE_DISTANCE:
		_rescues = 0
	# Skip 0, 1, 3, 7 ... places, so that a few rescues are always enough.
	for i in (1 << _rescues) - 1 if _rescues < 8 else MAX_PLACES:
		_places.pop_back()
	var place := start
	while not _places.is_empty():
		var candidate: Transform3D = _places.pop_back()
		if candidate.origin.distance_to(position) > SPACING * 0.75 \
				and (not is_free.is_valid() or is_free.call(candidate)):
			place = candidate
			break
	_rescues += 1
	_last_rescue = place.origin
	return place
