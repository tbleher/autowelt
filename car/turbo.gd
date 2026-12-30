class_name Turbo
extends RefCounted
## Makes a car faster when it drives over a built object with a turbo (BuiltObject.turbo), once
## per crossing and in the direction of the arrows. The gain is the same for every vehicle and
## speed, and what a short part has no room for comes just behind it. In a jump from such a part it
## keeps the car level, as fast jumps would often end on the roof; other jumps stay as they are.

## The most it pushes, in m/s²: +40 km/h takes about 0.4 s.
const PUSH := 28.0
## It gives up after so many times that, such as when something is in the way.
const PATIENCE := 2.0
## Nothing gets faster than this, however many parts lie in a row.
const TOP_SPEED := 180.0 / 3.6
## A part counts again after no wheel has touched it for so long.
const FORGET_TIME := 0.6
## Slower than this along the arrows there is no way to tell where the car is going.
const LEAST_SPEED := 0.5
## In the air the car turns towards its flight path this fast, per second, and stops tumbling.
const LEVEL_OUT := 4.0
const STEADY := 8.0
## The nose points up or down at most this much meanwhile.
const STEEPEST := deg_to_rad(20.0)
## The help ends after so many seconds, or once the wheels have stood on something else for a moment.
const FLIGHT_TIME := 8.0
const LANDED_TIME := 0.3
const SOUND := preload("res://car/turbo.wav")

var _car: Car
## The speed to reach, in m/s, and the seconds left for it.
var _goal := 0.0
var _left := 0.0
## Which way the arrows point.
var _along := Vector3.ZERO
## Parts already used, by their id, with the time since a wheel was on them.
var _used: Dictionary[int, float] = {}
## Time left for keeping the car level in the air, and time on the ground since the last part.
var _flight := 0.0
var _landed := 0.0
var _player: AudioStreamPlayer3D


func _init(car: Car) -> void:
	_car = car


## The car has been put somewhere else.
func reset() -> void:
	_left = 0.0
	_flight = 0.0
	_used.clear()


func drive(wheels: Array[VehicleWheel3D], delta: float) -> void:
	for id: int in _used.keys():
		_used[id] += delta
		if _used[id] > FORGET_TIME:
			_used.erase(id)
	var up := Vector3.ZERO
	for wheel in wheels:
		if not wheel.is_in_contact():
			continue
		up += wheel.get_contact_normal()
		var contact := wheel.get_contact_body()
		var object := contact as BuiltObject if is_instance_valid(contact) else null
		if object and object.has_turbo():
			_touch(object, wheel)
	_keep_level(up != Vector3.ZERO, delta)
	if _left <= 0.0:
		return
	var velocity := _car.linear_velocity
	if velocity.dot(_along) <= 0.0:  # bounced off something
		_left = 0.0
		return
	# Along the ground: a push down into the springs would be lost.
	var way := velocity.slide(up.normalized()) if up != Vector3.ZERO else velocity
	var gain := minf(PUSH * delta, _goal - way.length())
	_left -= delta
	if gain > 0.0:
		_car.linear_velocity += way.normalized() * gain
	else:
		_left = 0.0


func _touch(object: BuiltObject, wheel: VehicleWheel3D) -> void:
	var normal := wheel.get_contact_normal()
	var id := object.get_instance_id()
	if _used.has(id):
		_used[id] = 0.0
		_landed = 0.0
		return
	# Only on top, where the arrows are, and roughly along them.
	if normal.dot(object.global_basis.y) < 0.3:
		return
	var along := object.global_basis.z.slide(normal).normalized()
	var speed := _car.linear_velocity.dot(along)
	if speed < LEAST_SPEED or speed < _car.linear_velocity.length() * 0.5:
		return
	# Not before the wheels at the back are on it too: pushed earlier, cars ran their nose into
	# the foot of a ramp.
	if wheel.position.z * _car.get_forward_speed() > 0.0:
		return
	_used[id] = 0.0
	_along = along
	# Another part before the last push has ended adds to it.
	var from := maxf(_goal, speed) if _left > 0.0 else _car.linear_velocity.length()
	_goal = maxf(minf(from + object.turbo / 3.6, TOP_SPEED), from)
	_left = (_goal - speed) / PUSH * PATIENCE
	_flight = FLIGHT_TIME
	_landed = 0.0
	_play()


func _keep_level(on_ground: bool, delta: float) -> void:
	if _flight <= 0.0:
		return
	_flight -= delta
	if on_ground:
		_landed += delta
		if _landed > LANDED_TIME and _left <= 0.0:
			_flight = 0.0
		return
	var ahead := _car.global_basis.z
	var level := Vector3(ahead.x, 0.0, ahead.z)
	if level.length() < 0.1:
		return
	level = level.normalized()
	var velocity := _car.linear_velocity
	var climb := clampf(atan2(velocity.y, maxf(absf(velocity.dot(level)), 1.0)), -STEEPEST, STEEPEST)
	var right := Vector3.UP.cross(level)
	var wanted := Basis(right, Vector3.UP, level).rotated(right, -climb)
	var turn := (wanted * _car.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	if turn.w < 0.0:
		turn = -turn
	var spin := turn.get_axis() * turn.get_angle() * LEVEL_OUT if turn.get_angle() > 0.001 else Vector3.ZERO
	_car.angular_velocity = _car.angular_velocity.lerp(spin, 1.0 - exp(-STEADY * delta))


func _play() -> void:
	if _player == null:
		_player = AudioStreamPlayer3D.new()
		_player.stream = SOUND
		_player.unit_size = 12.0
		_player.max_distance = 150.0
		_car.add_child(_player)
	_player.pitch_scale = randf_range(0.95, 1.05)
	_player.play()
