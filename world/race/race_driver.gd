class_name RaceDriver
extends RefCounted
## Drives a car around a RacingLine, for races. It uses the same pedals and steering as the
## player and works out its speeds from the vehicle's CarSpec, so it can drive all of them.

## Share of the vehicle's cornering (`CarSpec.max_cornering`) used in bends at full pace.
const CORNERING := 0.85
## Braking the driver counts on, in m/s² at brake_strength 40.
const BRAKING := 7.0
## Distance in metres kept to the side of another car.
const SIDE_GAP := 2.7
## Looks for others so far ahead, in metres and in seconds of driving.
const LOOK_AHEAD := 7.0
const LOOK_AHEAD_TIME := 0.9
## Standing still for so long means stuck: first it reverses, then it is put back.
const STUCK_TIME := 2.0
const REVERSE_TIME := 1.4
## Further from the line than this it is put back.
const LOST_DISTANCE := 25.0

var throttle := 0.0
var brake := 0.0
## 1 is full left, -1 full right, as from the player's stick.
var steer := 0.0

## Share of the speed the vehicle could reach: 1 is as fast as this driver can.
var pace := 1.0
## All cars of the race, to keep clear of.
var others: Array[Car] = []

## Nearest point of the line.
var index := 0

var _car: Car
var _line: RacingLine
var _speeds: PackedFloat32Array = []
var _step := 1.0
## Where it drives beside the line, to the left.
var _aside := 0.0
var _stuck := 0.0
var _reverse := 0.0
var _tries := 0


func _init(car: Car, line: RacingLine, with_pace: float) -> void:
	_car = car
	_line = line
	pace = with_pace
	_step = line.get_step()
	_plan_speeds()


## Called when the car was put somewhere.
func find_place() -> void:
	index = _line.find_nearest(_car.global_position)
	_aside = _get_offset(_car, index)
	_stuck = 0.0
	_reverse = 0.0


func drive(delta: float) -> void:
	index = _line.follow(_car.global_position, index)
	var speed := _car.get_forward_speed()
	if _is_lost() or _car.global_basis.y.y < 0.4:
		_put_back()
		return
	if _reverse > 0.0:
		_reverse -= delta
		throttle = 0.0
		brake = 1.0
		steer = -clampf(_angle_to(_line.point(index + 6)) * 2.0, -1.0, 1.0)
		return
	_stuck = _stuck + delta if absf(speed) < 1.0 and not _car.held else 0.0
	if speed > 5.0:
		_tries = 0
	if _stuck > STUCK_TIME:
		_stuck = 0.0
		_tries += 1
		if _tries > 2:
			_put_back()
		else:
			_reverse = REVERSE_TIME
		return

	var limit := _speeds[index]
	limit = minf(limit, _avoid_others(speed, delta))
	_steer_to_line(speed)
	var error := limit - speed
	throttle = clampf(error * 0.7, 0.0, 1.0) if error > 0.0 else 0.0
	brake = clampf((-error - 0.4) * 0.5, 0.0, 1.0) if speed > 1.5 else 0.0


## The speed at each point: what the bend allows, and slow enough to brake for the next one.
func _plan_speeds() -> void:
	var spec := _car.spec
	var count := _line.size()
	_speeds.resize(count)
	for i in count:
		_speeds[i] = minf(sqrt(_line.radius(i) * spec.max_cornering * 9.8 * CORNERING), spec.top_speed_kmh / 3.6) * pace
	var braking := BRAKING * spec.brake_strength / 40.0 * pace
	# Backwards, twice around, as the line is closed.
	for i in range(count * 2 - 1, -1, -1):
		var after := _speeds[(i + 1) % count]
		_speeds[i % count] = minf(_speeds[i % count], sqrt(after * after + 2.0 * braking * _step))


func _steer_to_line(speed: float) -> void:
	var reach := 4.0 + maxf(speed, 0.0) * 0.32
	var ahead := index + roundi(reach / _step)
	var angle := _angle_to(_line.point(ahead) + _line.leftwards(ahead) * _clamp_aside(_aside, ahead))
	# The turn that leads through the point: tan(steering) = 2 * wheelbase * sin(angle) / distance.
	var wanted := atan(2.0 * _car.get_wheelbase() * sin(angle) / reach)
	steer = clampf(wanted / _car.get_max_steering(), -1.0, 1.0)


## Chooses where to drive beside the line. Returns how fast it may go behind a car it cannot pass.
func _avoid_others(speed: float, delta: float) -> float:
	var limit := INF
	var goal := 0.0
	var here := _get_offset(_car, index)
	var look := LOOK_AHEAD + maxf(speed, 0.0) * LOOK_AHEAD_TIME
	var way := _line.direction(index)
	var nearest := INF
	for other in others:
		if other == _car or not is_instance_valid(other):
			continue
		var gap := other.global_position - _car.global_position
		var along := gap.dot(way)
		if along < -5.5 or along > look or gap.length() > look + 5.0:
			continue
		var there := _get_offset(other, index + roundi(along / _step))
		var beside := there - here
		var other_speed := other.linear_velocity.dot(way)
		if absf(along) < 5.0 and absf(beside) > 1.2:
			# Side by side: leave room, whoever is on the line.
			goal = _clamp_aside(there - signf(beside) * SIDE_GAP, index)
			nearest = 0.0
			continue
		if along < 0.0 or along > nearest or absf(beside) > SIDE_GAP or other_speed > speed + 1.0:
			continue
		nearest = along
		# Pass on the side with more room, preferably the one it is on already.
		var ahead := index + roundi(along / _step)
		var room_left := _room(ahead, 1.0) - there - SIDE_GAP
		var room_right := _room(ahead, -1.0) + there - SIDE_GAP
		if maxf(room_left, room_right) > 0.0:
			var to_left := room_left - signf(beside) * 1.5 > room_right
			goal = there + SIDE_GAP * (1.0 if to_left else -1.0)
		else:
			goal = there
		if absf(beside) < 2.0:
			# Still right behind it: do not run into it.
			limit = minf(limit, maxf(other_speed, 2.0) + maxf(along - 6.0, 0.0) * 0.8)
	_aside = move_toward(_aside, goal, (3.5 if goal != 0.0 else 1.5) * delta)
	return limit


## How far a car is to the left of the line.
func _get_offset(car: Car, at: int) -> float:
	return (car.global_position - _line.point(at)).dot(_line.leftwards(at))


func _room(at: int, side: float) -> float:
	at = posmod(at, _line.size())
	return _line.left[at] if side > 0.0 else _line.right[at]


func _clamp_aside(aside: float, at: int) -> float:
	return clampf(aside, -_room(at, -1.0), _room(at, 1.0))


func _angle_to(place: Vector3) -> float:
	var local := _car.to_local(place)
	return atan2(local.x, local.z)


func _is_lost() -> bool:
	return _line.point(index).distance_to(_car.global_position) > LOST_DISTANCE


## Back onto the line, at the first place where nobody is.
func _put_back() -> void:
	index = _line.find_nearest(_car.global_position)
	for i in 20:
		var place := _line.point(index)
		if others.all(func(other: Car) -> bool:
				return other == _car or other.global_position.distance_to(place) > 7.0):
			break
		index -= 3
	_car.start_again_at(Transform3D(Basis.looking_at(_line.direction(index), Vector3.UP, true),
			_line.point(index) + Vector3.UP * 0.6))
	index = posmod(index, _line.size())
	_tries = 0
	find_place()
