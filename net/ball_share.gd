class_name BallShare
extends RefCounted
## One ball for all players. The device whose car touched it last is in charge of it and tells
## the others where it is. There it is a real ball too, so that all cars kick it without delay,
## but it is pulled towards the place received. Used by Together.

## Seconds without news after which another device takes charge: its player is in the menu.
const QUIET_TIME := 0.5
## Seconds a state is carried on with its speed.
const CARRY_ON := 0.25
## How fast a difference in place and speed is made up for, per second.
const CATCH_UP := 8.0
## The most the pull may change the speed, in m/s², usually and after a kick or bounce, which the
## state received may not know of yet.
const PULL := 100.0
const SOFT_PULL := 8.0
const SOFT_TIME := 0.15
## Further away than this it is put there instead of rolling there.
const MAX_ERROR := 6.0

var in_charge := true
## The higher claim counts; of equal ones that of the lower player number.
var claim := 0
## This player's number, and that of the player whose device is in charge if it is not this one.
var number := 0
var chief := -1

var _ball: KickBall
var _car: Car
var _state: BallState
var _quiet := 0.0
var _soft := 0.0


func _init(car: Car) -> void:
	_car = car


## The player has come into a level. If another one is there already, that ball counts.
func enter() -> void:
	_let_go()
	in_charge = true
	claim = 0


## Another player has come into this level: the ball is where it is here.
func welcome() -> void:
	if in_charge:
		_take_charge()


## The connections have ended.
func finish() -> void:
	in_charge = true
	_let_go()


func take(state: BallState, from: int) -> void:
	if state.claim < claim or state.claim == claim and from > (number if in_charge else chief):
		return
	# Each device has its own clock.
	if state.claim == claim and from == chief and _state and state.step <= _state.step:
		return
	in_charge = false
	chief = from
	claim = state.claim
	_state = state
	_quiet = 0.0


## Once per physics step while the game is running. `driver` is that of the car whose
## device is in charge: its clock tells how old a state is. Null while it is not here.
func update(ball: KickBall, driver: RemoteDriver, delta: float) -> void:
	if ball != _ball:
		_let_go()
		_ball = ball
		if ball:
			ball.body_entered.connect(_on_touched)
			ball.bounced.connect(_on_bounced)
	if not in_charge:
		_quiet += delta
		if _quiet > QUIET_TIME:
			_take_charge()
	if ball == null:
		return
	ball.follows = not in_charge
	if not in_charge and driver:
		_pull(driver.get_age_of(_state.step), delta)


## What the other device must know, or null if it is in charge.
func get_state(visit: int) -> BallState:
	if not in_charge or not is_instance_valid(_ball):
		return null
	var state := BallState.new()
	state.step = Engine.get_physics_frames()
	state.visit = visit
	state.claim = claim
	state.place = _ball.global_position
	state.velocity = _ball.linear_velocity
	state.spin = _ball.angular_velocity
	return state


func _pull(age: float, delta: float) -> void:
	_soft = maxf(_soft - delta, 0.0)
	var velocity := _state.velocity if age <= CARRY_ON else Vector3.ZERO
	var target := _state.place + _state.velocity * minf(age, CARRY_ON)
	var error := target - _ball.global_position
	if error.length() > MAX_ERROR:
		_ball.put_at(target, velocity, _state.spin)
		return
	# Let it fall asleep.
	if error.length() < 0.03 and velocity.length() < 0.1 and _ball.linear_velocity.length() < 0.1:
		return
	var most := lerpf(PULL, SOFT_PULL, _soft / SOFT_TIME)
	_ball.push((velocity + error * CATCH_UP - _ball.linear_velocity).limit_length(most * delta))
	_ball.angular_velocity = _ball.angular_velocity.lerp(_state.spin, minf(CATCH_UP * delta, 1.0))


func _take_charge() -> void:
	in_charge = true
	chief = -1
	claim += 1
	_state = null
	_quiet = 0.0


func _let_go() -> void:
	if is_instance_valid(_ball):
		_ball.follows = false
		_ball.body_entered.disconnect(_on_touched)
		_ball.bounced.disconnect(_on_bounced)
	_ball = null
	_state = null


func _on_touched(body: Node) -> void:
	if body == _car and not in_charge:
		_take_charge()
		_ball.follows = false


func _on_bounced() -> void:
	_soft = SOFT_TIME
