class_name BallShare
extends RefCounted
## One ball for two players. The device whose car touched it last is in charge of it and tells
## the other where it is. There it is a real ball too, so that both cars kick it without delay,
## but it is pulled towards the place received. Used by Together.

## Seconds without news after which the other device takes charge: its player is in the menu.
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
var claim := 0

var _ball: KickBall
var _car: Car
var _is_guest := false
var _state: BallState
var _quiet := 0.0
var _soft := 0.0


func _init(car: Car, is_guest: bool) -> void:
	_car = car
	_is_guest = is_guest


## The player has come into a level. If the other one is there already, that ball counts.
func enter() -> void:
	_let_go()
	in_charge = true
	claim = 0


## The other player has come into this level: the ball is where it is here.
func welcome() -> void:
	_take_charge()


## The connection has ended.
func finish() -> void:
	_let_go()


func take(state: BallState) -> void:
	if state.claim < claim or state.claim == claim and in_charge and not _is_guest:
		return
	if state.claim == claim and _state and state.step <= _state.step:
		return
	in_charge = false
	claim = state.claim
	_state = state
	_quiet = 0.0


## Once per physics step while the game is running. `driver` is that of the other car, whose
## clock tells how old a state is, or null while it is not here.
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
