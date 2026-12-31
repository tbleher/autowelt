class_name FlyingAnimal
extends Animal
## An animal with wings (`AnimalSpec.flies`). On the ground it is like any other, but instead of
## running away it takes off, circles above its place and lands again once the car is gone.
## With `AnimalSpec.running_start` it gallops first, beside the car if that is not too fast, takes off
## while running, circles above the car and lands running.
## With `flight_height` it never lands and circles that high all the time.

const TURN_SPEED := 0.7
const LANDING_TURN_SPEED := 1.8
const CLIMB_SPEED := 4.5
const SINK_SPEED := 3.5
## Metres of height lost per metre when it lands.
const GLIDE_SLOPE := 0.4
## Height above its place while it waits until it can land.
const WAITING_HEIGHT := 14.0
## No landing with the car closer to the spot than this.
const CLEAR_OF_CAR := 40.0
## For `running_start`: slowest speed to take off at, time it gallops beside the car or away from it before that,
## its distance beside the car, how far from home it follows the car, and its speed when it touches the ground.
const LIFT_OFF_SPEED := 7.0
const ALONG_TIME := 3.5
const ESCAPE_TIME := 1.0
const BESIDE := 4.5
const FOLLOW_DISTANCE := 60.0
const LANDING_SPEED := 5.0
## It looks for higher ground so far ahead, in seconds.
const LOOK_AHEAD := 2.0
## How far it leans into a bend, in radians per radian per second.
const BANK := 0.75

## Set by the herd: 0 = lives on the ground.
var flight_height := 0.0

var _circle_radius := 35.0
var _circle_height := 0.0
var _turn := 0.0
var _climb := 0.0
var _ground_below := 0.0
var _ground_ahead := -INF
## Time before it thinks of landing.
var _air_time := 0.0
var _landing := false
var _landing_time := 0.0
var _spot := Vector3.ZERO
## Where it begins to come down to the spot, and whether it is still on the way there.
var _entry := Vector3.ZERO
var _entering := false
var _flap_time := 0.0
var _gliding := false
## How long it has been galloping, ready to take off.
var _run_time := 0.0


func _ready() -> void:
	super()
	if flight_height > 0.0:
		var angle := randf() * TAU
		_circle_radius = roam_radius * randf_range(0.75, 1.1)
		_circle_height = global_position.y + flight_height * randf_range(0.8, 1.2)
		global_position = Vector3(home.x + cos(angle) * _circle_radius, _circle_height, home.z + sin(angle) * _circle_radius)
		_heading = atan2(-sin(angle) * _side, cos(angle) * _side)
		state = State.FLY
		_speed = spec.fly_speed
		reset_physics_interpolation()


func is_awake_and_calm() -> bool:
	return state == State.FLY and not _landing or super()


## Fright means taking off.
func _run(new_state: State, time: float) -> void:
	if new_state != State.FLEE or spec.running_start:
		_run_time = 0.0
		if new_state == State.CHASE and spec.running_start:
			# On the side where it is.
			_side = 1.0 if _car.to_local(global_position).x > 0.0 else -1.0
		super(new_state, time)
	elif state != State.FLY:
		_take_off()


func _get_place_beside_car() -> Vector3:
	if not spec.running_start:
		return super()
	return _car.global_position + _car.global_basis.z * 1.5 + _car.global_basis.x * _side * BESIDE


## Counts how long it gallops, and lifts off.
func _run_up(delta: float) -> void:
	if state not in [State.FLEE, State.CHASE] or _speed < LIFT_OFF_SPEED:
		return
	var beside := _car.global_position.distance_to(global_position) < 12.0
	_run_time += delta if beside or state == State.FLEE else delta * 0.5
	if _run_time > (ALONG_TIME if state == State.CHASE else ESCAPE_TIME):
		_take_off()


func _take_off() -> void:
	state = State.FLY
	_alarm = -1.0
	_landing = false
	_air_time = randf_range(14.0, 24.0)
	_circle_radius = randf_range(24.0, 36.0)
	_circle_height = global_position.y + WAITING_HEIGHT * randf_range(0.85, 1.2)
	_turn = 0.0
	if spec.running_start:
		# On in the same direction; the wings take a moment to open.
		_climb = 0.5
		_player.speed_scale = 1.0
		_player.play("Fly fast", 0.45)
		return
	_speed = 3.0
	_climb = 2.0
	if is_instance_valid(_threat):
		var away := _flat(global_position - _threat.global_position)
		_heading = atan2(away.x, away.z)
		# Out of the way of the car, rather than along in front of it.
		var path := _flat(_threat.linear_velocity)
		if path.length() > 2.0:
			_heading += 0.7 * signf(path.cross(away).y)
	_play("Fly fast", 1.0)


func _physics_process(delta: float) -> void:
	if state != State.FLY:
		super(delta)
		if spec.running_start and _car:
			_run_up(delta)
		return
	if _car == null or not _car.is_inside_tree():
		_car = get_tree().get_first_node_in_group(&"player") as Car
	var distance := _car.global_position.distance_to(global_position) if _car else INF
	_active = distance < ACTIVE_DISTANCE
	if distance > spec.visible_distance + 20.0:
		return
	_player.advance(delta)
	_think -= delta
	if _think <= 0.0:
		_think += THINK_TIME
		_plan()
	if state == State.FLY:
		_soar(delta)


## Looks at the ground below and for a chance to land.
func _plan() -> void:
	var ground := _find_ground(global_position)
	_ground_below = ground.height if ground else home.y
	# In time to climb over a slope.
	ground = _find_ground(global_position + Vector3(sin(_heading), 0.0, cos(_heading)) * _speed * LOOK_AHEAD)
	if ground and flight_height == 0.0:
		_ground_ahead = ground.height
	if flight_height > 0.0:
		return
	_air_time -= THINK_TIME
	if _landing:
		_landing_time -= THINK_TIME
		if _landing_time <= 0.0 or not _is_clear(_spot):
			_landing = false
			_air_time = 5.0
	elif _air_time <= 0.0:
		var angle := randf() * TAU
		var place := home + Vector3(cos(angle), 0.0, sin(angle)) * roam_radius * sqrt(randf())
		ground = _find_ground(place)
		if ground == null or ground.closed or ground.normal.y < 0.93:
			return
		place.y = ground.height
		# Out over the edge of its circle first, then straight down to the spot.
		angle = _heading + randf_range(-1.0, 1.0)
		var entry := place + Vector3(sin(angle), 0.0, cos(angle)) * ((_circle_height - place.y) / GLIDE_SLOPE + 6.0)
		entry.y = _circle_height
		if _is_clear(place) and _is_open(place, entry):
			_spot = place
			_entry = entry
			_landing = true
			_entering = true
			_landing_time = 40.0


func _is_clear(place: Vector3) -> bool:
	return _car == null or _car.global_position.distance_to(place) > (CLEAR_OF_CAR if not _landing else CLEAR_OF_CAR * 0.5)


## No tree or rock there or on the way down.
func _is_open(place: Vector3, entry: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	for from: Vector3 in [place + Vector3.UP * 12.0, entry]:
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, place + Vector3.UP * 0.8, 2)).is_empty():
			return false
	return true


func _soar(delta: float) -> void:
	var wanted := _heading
	var height := maxf(_circle_height, maxf(_ground_below, _ground_ahead) + 9.0)
	var speed := spec.fly_speed
	if _landing and _entering:
		var way := _flat(_entry - global_position)
		wanted = atan2(way.x, way.z)
		_entering = way.length() > 7.0
	elif _landing:
		var way := _flat(_spot - global_position)
		wanted = atan2(way.x, way.z)
		height = minf(_circle_height, _spot.y + maxf(way.length() - 1.0, 0.0) * GLIDE_SLOPE)
		speed = clampf(way.length() * 0.45, LANDING_SPEED if spec.running_start else 0.6, spec.fly_speed)
		if way.length() < 2.0:
			# The last bit straight down.
			wanted = _heading
			height = _spot.y - 0.5
			var ground := _find_ground(global_position)
			if ground and global_position.y - ground.height < 0.15:
				_land()
				return
	else:
		var center := home
		if spec.running_start and _car:
			center += _flat(_car.global_position - home).limit_length(FOLLOW_DISTANCE)
		var out := _flat(global_position - center)
		var around := out.normalized().rotated(Vector3.UP, -PI / 2.0 * _side)
		# Straight on until it has gained some height.
		if flight_height > 0.0 or global_position.y > _circle_height - WAITING_HEIGHT * 0.5:
			var way := around - out.normalized() * clampf((out.length() - _circle_radius) / _circle_radius * 2.0, -1.5, 1.5)
			wanted = atan2(way.x, way.z)
	var limit := LANDING_TURN_SPEED if _landing and not _entering else TURN_SPEED
	_turn = lerpf(_turn, clampf(wrapf(wanted - _heading, -PI, PI) * 1.5, -limit, limit), 1.0 - exp(-3.0 * delta))
	_heading = wrapf(_heading + _turn * delta, -PI, PI)
	_speed = move_toward(_speed, speed, 5.0 * delta)
	_climb = move_toward(_climb, clampf((height - global_position.y) * 1.5, -SINK_SPEED, CLIMB_SPEED), 6.0 * delta)
	var forward := Vector3(sin(_heading), 0.0, cos(_heading))
	global_position += (forward * _speed + Vector3.UP * _climb) * delta
	global_position.y = maxf(global_position.y, _ground_below)
	var nose := (forward * maxf(_speed, 4.0) + Vector3.UP * _climb * 0.6).normalized()
	basis = Basis.looking_at(nose, Vector3.UP, true) * Basis(Vector3.BACK, -_turn * BANK)
	_beat_wings(delta)


## Hard when it climbs or brakes to land, otherwise a few beats and then a glide.
func _beat_wings(delta: float) -> void:
	if _climb > 1.0:
		_play("Fly fast", 1.0)
	elif _landing and not _entering and global_position.y - _spot.y < 4.0:
		_play("Fly", 1.5)
	else:
		_flap_time -= delta
		if _flap_time <= 0.0:
			_gliding = not _gliding
			_flap_time = randf_range(3.0, 7.0) if _gliding else 1.5 * randi_range(2, 3)
		_play("Glide" if _gliding or _landing and not _entering else "Fly", 1.0)


func _land() -> void:
	_landing = false
	_wanted_heading = _heading
	_threat = null
	_restless = RESTLESS_TIME
	if spec.running_start:
		# It runs out, and has seen enough of cars for a while.
		_cooldown = 12.0
		_start_walking(global_position + Vector3(sin(_heading), 0.0, cos(_heading)) * 9.0)
		return
	_speed = 0.0
	_start_grazing()
