class_name RemoteDriver
extends CarDriver
## Lets a car on this device follow the car of another device. It is a real car: it gets the
## other player's pedals and steering, so wheels, dust, tyre marks and sounds come by themselves,
## and cars push each other with their real masses. On top it is pulled towards where the other
## device says the car is. That pull is weak for a moment after a crash: until the other device
## has felt it too, what it says is out of date.

## Seconds a state is carried on with its speed before the car is taken to stand still.
const CARRY_ON := 0.25
## How fast a difference in place, turn and speed is made up for, per second.
const CATCH_UP := 6.0
## The most the pull may change the speed, in m/s², usually and after a crash.
const PULL := 60.0
const SOFT_PULL := 6.0
## The same for turning, in rad/s².
const TWIST := 40.0
const SOFT_TWIST := 3.0
## Seconds of weak pull after bumping into the player's car.
const SOFT_TIME := 0.35
## Further away than this it is put there instead of driving there.
const MAX_ERROR := 6.0
## Something that only stands here is in its way when it is so far off for so long.
const JAM_ERROR := 1.5
const JAM_TIME := 0.5
## Seconds between looking whether a car without substance may become solid.
const GHOST_TIME := 0.25
## Traffic, not ground: the camera must not avoid it, nor rescues stand on it.
const LAYER := 4

## Moves with the other device's place, but nothing touches it: just after appearing or
## jumping, until there is room for a solid car.
var ghost := true

var _car: Car
var _player: Car
var _state: CarState
var _mask := 0
var _soft := 0.0
## Seconds since the last contact with the player's car.
var _apart := 0.0
var _jammed := 0.0
var _ghost_time := 0.0
## The smallest difference between the clocks in the last seconds: the fastest message.
var _offsets: Array[Vector2] = []


func _init(car: Car, player: Car) -> void:
	_car = car
	_player = player
	_mask = car.collision_mask
	car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	car.contact_monitor = true
	car.max_contacts_reported = 8
	_become_ghost()


## A state that has just arrived. They may come late or in the wrong order.
func take(state: CarState) -> void:
	var now := Engine.get_physics_frames()
	_offsets.append(Vector2(now, now - state.step))
	while _offsets[0].x < now - 180.0:
		_offsets.pop_front()
	if _state and state.step <= _state.step:
		return
	if _state and state.jump != _state.jump:
		_become_ghost()
	_state = state
	throttle = state.throttle
	brake = state.brake
	steer = state.steer
	handbrake = state.handbrake
	_car.held = state.held


## Seconds since the state was true on the other device, without the way here.
func get_age() -> float:
	return get_age_of(_state.step)


## The same for anything else that the other device sent in this step of its clock.
func get_age_of(step: int) -> float:
	var offset := INF
	for entry in _offsets:
		offset = minf(offset, entry.y)
	return maxf(Engine.get_physics_frames() - offset - step, 0.0) / Engine.physics_ticks_per_second


## Where the other car should be by now.
func get_target() -> Transform3D:
	var time := minf(get_age(), CARRY_ON)
	var turn := _state.spin.length() * time
	var basis := _state.place.basis
	if turn > 0.0001:
		basis = Basis(_state.spin.normalized(), turn) * basis
	return Transform3D(basis, _state.place.origin + _state.velocity * time)


func drive(delta: float) -> void:
	if _state == null:
		return
	var target := get_target()
	var velocity := _state.velocity
	var spin := _state.spin
	if get_age() > CARRY_ON:
		velocity = Vector3.ZERO
		spin = Vector3.ZERO
		throttle = 0.0
	if ghost:
		_move_ghost(target, velocity, spin, delta)
		return
	var error := target.origin - _car.global_position
	_jammed = _jammed + delta if error.length() > JAM_ERROR else 0.0
	if error.length() > MAX_ERROR or _jammed > JAM_TIME:
		_become_ghost()
		return
	# Only a new contact counts: cars that keep pushing each other must agree where they are.
	_soft = maxf(_soft - delta, 0.0)
	_apart += delta
	if _player in _car.get_colliding_bodies():
		if _apart > SOFT_TIME:
			_soft = SOFT_TIME
		_apart = 0.0
	var weak := _soft / SOFT_TIME
	var pull := velocity + error * CATCH_UP - _car.linear_velocity
	_car.linear_velocity += pull.limit_length(lerpf(PULL, SOFT_PULL, weak) * delta)
	var turn := (target.basis * _car.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	if turn.w < 0.0:
		turn = -turn
	var twist := spin - _car.angular_velocity
	if turn.get_angle() > 0.0001:
		twist += turn.get_axis() * turn.get_angle() * CATCH_UP
	_car.angular_velocity += twist.limit_length(lerpf(TWIST, SOFT_TWIST, weak) * delta)


func _become_ghost() -> void:
	ghost = true
	_ghost_time = 0.0
	_jammed = 0.0
	_car.freeze = true
	_car.collision_layer = 0
	_car.collision_mask = 0
	if _state:
		_car.put_at(get_target())


func _move_ghost(target: Transform3D, velocity: Vector3, spin: Vector3, delta: float) -> void:
	_car.global_transform = target
	_ghost_time += delta
	if _ghost_time < GHOST_TIME:
		return
	_ghost_time = 0.0
	if not Together.has_room(_car, target, _mask & ~LAYER):
		return
	ghost = false
	_soft = 0.0
	_car.collision_layer = LAYER
	_car.collision_mask = _mask
	_car.freeze = false
	_car.linear_velocity = velocity
	_car.angular_velocity = spin
