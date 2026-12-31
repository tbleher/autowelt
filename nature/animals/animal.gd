class_name Animal
extends Node3D
## An animal that grazes, walks around and reacts to the car. It moves itself
## over the ground and has no collision shape; if the car touches it, it is pushed
## aside or tumbles through the air, unhurt, and runs away. At night most kinds lie down
## and sleep until something comes close (`AnimalSpec.sleep`).

signal startled(animal: Animal)

const GROUP := &"animals"

enum State { GRAZE, WALK, WATCH, FLEE, CHASE, CHARGE, THROWN, LIE_DOWN, SLEEP, GET_UP, GUARD, FLY }

## Further away than this the animals stand still, to save time.
const ACTIVE_DISTANCE := 130.0
## Further away than this they move only every third physics step, to save time.
const DETAILED_DISTANCE := 45.0
const FAR_STEPS := 3
const THINK_TIME := 0.2
const GRAVITY := 14.0
## The usual `AnimalSpec.max_slope`; kinds with a bigger one are climbers.
const MAX_SLOPE := 0.6
## This close to its refuge an animal is safe, unless the car is there as well.
const REFUGE_RADIUS := 2.5
const REFUGE_DANGER := 9.0
const WATER_MARGIN := 0.15
## How far above the water those that swim come ashore.
const SWIMMERS_SHORE := 1.0
## Directions to try when the way is blocked, in degrees.
const DETOURS: Array[float] = [0, 25, -25, 50, -50, 80, -80, 115, -115, 150, -150]
## Half width and half length of the car.
const CAR_HALF := Vector2(1.1, 2.3)
## The car throws an animal into the air above this speed and pushes it below.
const THROW_SPEED := 4.0
## Below this TimeOfDay.brightness it is night, as for the vehicles' lights.
const DARK := 0.6
## A sleeping animal notices the car at this share of the usual distance, but at least at
## the shortest one, in metres.
const SLEEP_ALERTNESS := 0.5
const WAKE_DISTANCE := 5.0
## Time an animal stays on its feet after it was woken, in seconds.
const RESTLESS_TIME := 20.0
## How much faster it gets up than it lies down: by itself, and in fright.
const GET_UP_SPEED := 1.3
const JUMP_UP_SPEED := 3.5
## When in "Attack_Tail" the tail hits, in seconds, and the pause between two blows.
const TAIL_HIT_TIME := 0.5
const TAIL_PAUSE := 1.6
## How fast giants turn, in radians per second.
const GIANT_TURN_SPEED := 0.4

var spec: AnimalSpec
var terrain: Terrain3D
var home := Vector3.ZERO
var roam_radius := 18.0
## Where it runs to when it takes fright; Vector3.INF = just away.
var refuge := Vector3.INF
var state := State.GRAZE

var _car: Car
## What it runs away from: the car or a ball.
var _threat: RigidBody3D
## Size of the body, for the ball.
var _body := AABB()
var _player: AnimationPlayer
var _time_left := 0.0
var _cooldown := 0.0
var _think := 0.0
var _goal := Vector3.ZERO
var _heading := 0.0
var _wanted_heading := 0.0
var _speed := 0.0
var _wanted_speed := 0.0
var _velocity := Vector3.ZERO
var _up := Vector3.UP
var _side := 1.0
var _blocked := false
var _alarm := -1.0
var _active := false
## Counts physics steps, beginning differently for each animal to spread the work.
var _steps := randi() % FAR_STEPS
var _saved_time := 0.0
var _voice: AudioStreamPlayer3D
var _next_call := 0.0
## Time until it may lie down again.
var _restless := 0.0
## Whether it runs away as soon as it is on its feet.
var _flee_when_up := false
## False until the first step, when it is known whether the level begins at night.
var _settled := false
## Time until the tail that is swinging hits; below 0 it does not swing.
var _tail_hit := -1.0
## Only for giants with `leg_radius`: the bones of their feet.
var _skeleton: Skeleton3D
var _feet: PackedInt32Array = []


func _ready() -> void:
	add_to_group(GROUP)
	_heading = randf() * TAU
	_wanted_heading = _heading
	_think = randf() * THINK_TIME
	_side = 1.0 if randf() < 0.5 else -1.0
	_show_model()
	_add_voice()
	_start_grazing()
	_player.seek(randf() * _player.current_animation_length)
	var ground := _find_ground(global_position)
	# Never start in water, which animals do not walk out of, nor on land if they swim.
	for attempt in 30:
		if not ground or not ground.closed:
			break
		var angle := randf() * TAU
		var place := home + Vector3(cos(angle), 0.0, sin(angle)) * roam_radius * randf()
		ground = _find_ground(place)
		if ground:
			global_position = place
	if ground:
		global_position.y = ground.height
		_up = ground.normal
	_update_pose(1.0)
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if _car == null or not _car.is_inside_tree():
		_car = get_tree().get_first_node_in_group(&"player") as Car
	var distance := _car.global_position.distance_to(global_position) if _car else INF
	_active = distance < ACTIVE_DISTANCE
	# One that a ball threw into the air far away must still come down.
	if not _active and state != State.THROWN:
		_saved_time = 0.0
		_settle()
		if refuge.is_finite() and distance > spec.visible_distance:
			_return_home()
		return
	if not _settled:
		_settle()
	_steps += 1
	_saved_time += delta
	if distance > DETAILED_DISTANCE and state != State.THROWN and _steps % FAR_STEPS != 0:
		return
	delta = _saved_time
	_saved_time = 0.0
	_player.advance(delta)
	if state == State.THROWN:
		_fly(delta)
		return

	_time_left -= delta
	_cooldown = maxf(_cooldown - delta, 0.0)
	_restless = maxf(_restless - delta, 0.0)
	_think -= delta
	if _alarm > 0.0:
		_alarm -= delta
		if _alarm <= 0.0 and state != State.FLEE:
			if _is_down():
				_wake_up(true, false, _threat)
			else:
				_start_fleeing(false, _threat)
	if _think <= 0.0:
		_think += THINK_TIME
		_decide()
		_choose_way()
	if _is_down():
		_update_pose(1.0 - exp(-4.0 * delta))
	else:
		_move(delta)
	if state in [State.CHASE, State.CHARGE] and spec.excited_pause > 0.0:
		_next_call -= delta
		if _next_call <= 0.0:
			_next_call = spec.excited_pause * randf_range(0.5, 1.5)
			call_out()
	if _tail_hit >= 0.0:
		_tail_hit -= delta
		if _tail_hit < 0.0:
			_hit_with_tail()
	_touch_car()


func is_calm() -> bool:
	return _active and is_awake_and_calm()


func is_awake_and_calm() -> bool:
	return state in [State.GRAZE, State.WALK, State.WATCH]


func call_out() -> void:
	if _voice and not _voice.playing:
		_voice.play()


func _add_voice() -> void:
	if spec.calls.is_empty():
		return
	var choice := AudioStreamRandomizer.new()
	choice.random_pitch = 1.06
	for sound in spec.calls:
		choice.add_stream(-1, sound)
	_voice = AudioStreamPlayer3D.new()
	_voice.stream = choice
	_voice.pitch_scale = spec.voice_pitch
	_voice.volume_db = spec.voice_volume_db
	_voice.unit_size = 12.0
	_voice.max_distance = ACTIVE_DISTANCE
	_voice.position.y = 1.0
	add_child(_voice)


## Called by the herd when another animal takes fright.
func follow_alarm(threat: RigidBody3D) -> void:
	if spec.reaction == AnimalSpec.Reaction.FLEE and _alarm <= 0.0 \
			and state in [State.GRAZE, State.WALK, State.WATCH, State.LIE_DOWN, State.SLEEP]:
		_alarm = randf_range(0.1, 0.7)
		_threat = threat


func get_threat() -> RigidBody3D:
	return _threat


func get_velocity() -> Vector3:
	return _velocity if state == State.THROWN else Vector3(sin(_heading), 0.0, cos(_heading)) * _speed


## The point of the animal's body that is nearest to the given one.
func get_closest_point(to: Vector3) -> Vector3:
	var body := get_body()
	return to_global(to_local(to).clamp(body.position, body.end))


## Places that cars cannot drive through, for AutoSteer: position and radius (w). The feet of
## giants, or some places along the body, as in _touch_car.
func get_obstacles() -> Array[Vector4]:
	var places: Array[Vector4] = []
	for foot in _feet:
		var at := _skeleton.global_transform * _skeleton.get_bone_global_pose(foot).origin
		places.append(Vector4(at.x, global_position.y, at.z, spec.leg_radius))
	if places.is_empty():
		var forward := Vector3(sin(_heading), 0.0, cos(_heading))
		for share: float in ([-0.5, 0.0, 0.5] if spec.body_length > 0.0 else [0.0]):
			var at := global_position + forward * (spec.body_middle + spec.body_length * share)
			places.append(Vector4(at.x, at.y, at.z, spec.body_radius))
	return places


## The box around its body, in the animal's own space; half as high when it sleeps.
func get_body() -> AABB:
	var body := _body
	if state == State.SLEEP:
		body.size.y *= 0.5
	return body


## Called by a ball that hits the animal hard.
func knock_over(velocity: Vector3, by: RigidBody3D) -> void:
	if spec.fearless:
		return
	_tumble((velocity * 0.4).limit_length(8.0) + Vector3.UP * 3.0, by)


func _decide() -> void:
	var to_car := _flat(_car.global_position - global_position)
	var distance := to_car.length()
	var car_speed := _car.linear_velocity.length()
	var noticed := spec.reaction_distance * clampf(0.35 + car_speed / 13.0, 0.35, 1.6)
	if _car.has_right_of_way():
		noticed *= 1.5

	# Whatever it was doing, it jumps out of the way of a fast car.
	var coming := car_speed > 5.0 and _flat(_car.linear_velocity).normalized().dot(-to_car.normalized()) > 0.85
	coming = coming and distance < 5.0 + car_speed * 0.7
	if coming and spec.running_start:
		# It likes cars that drive past, also close by.
		coming = absf(_car.to_local(global_position).x) < CAR_HALF.x + 2.0
	if _is_down():
		_decide_lying(distance, noticed, coming)
		return
	var safe := _is_safe(distance)
	if coming and state != State.FLEE and not spec.fearless and not safe:
		_start_fleeing(false)
		return

	if spec.reaction == AnimalSpec.Reaction.FLEE and state != State.FLEE:
		var ball := _find_coming_ball()
		if ball:
			_start_fleeing(true, ball)
			return

	match state:
		State.FLEE:
			if safe:
				_stand(State.WATCH, "Idle", randf_range(15.0, 30.0))
			elif _time_left <= 0.0 and distance > noticed * 1.2:
				_start_walking(home)
			return
		State.CHASE:
			if _time_left <= 0.0 or distance > 45.0:
				_cooldown = 12.0
				_start_walking(home)
			elif car_speed < 1.5 and distance < 6.0:
				_stand(State.WATCH, "Idle", 4.0)
			else:
				_goal = _get_place_beside_car()
				# Hold back when close, so that it does not run into the car.
				_wanted_speed = clampf(car_speed + (_flat(_goal - global_position).length() - 1.0) * 1.5, spec.walk_speed, spec.run_speed)
			return
		State.CHARGE:
			_goal = _car.global_position
			var beside := _car.to_local(global_position)
			if spec.charge_beside > 0.0:
				_side = 1.0 if beside.x > 0.0 else -1.0
				if beside.z < -1.0:
					_goal += _car.global_basis.x * _side * spec.charge_beside + _car.global_basis.z * 2.0
			if spec.swims and _blocked and distance < 8.0:
				# It cannot get further ashore, so it snaps at the car from there.
				_cooldown = 4.0
				_stand(State.WATCH, "Attack_Headbutt", 1.2)
				return
			if _time_left <= 0.0 or distance > noticed * 2.0:
				_cooldown = 6.0
				_start_walking(home)
			return

	if spec.reaction == AnimalSpec.Reaction.GUARD and distance < spec.reaction_distance * (1.3 if state == State.GUARD else 1.0):
		_guard(to_car, distance)
		return

	if distance < noticed and _cooldown <= 0.0 and not safe:
		match spec.reaction:
			AnimalSpec.Reaction.FLEE:
				_start_fleeing(true)
				return
			AnimalSpec.Reaction.CHASE:
				if car_speed > spec.chase_from and car_speed < spec.run_speed * 1.3:
					_run(State.CHASE, randf_range(8.0, 14.0))
					return
			AnimalSpec.Reaction.CHARGE:
				if car_speed < maxf(12.0, spec.run_speed * 1.3):
					_run(State.CHARGE, spec.charge_time)
					return
			AnimalSpec.Reaction.CALM:
				if distance < 6.0 and car_speed > 0.5 and not _is_giant():
					_start_walking(global_position - to_car.normalized() * 8.0)
					_wanted_speed = spec.walk_speed * 1.6
					return
	# Shy animals look up before the car is close enough to frighten them.
	if distance < noticed * (1.0 if spec.reaction == AnimalSpec.Reaction.CALM else 1.5) and (state != State.WALK or _is_giant()):
		if state != State.WATCH:
			_stand(State.WATCH, "Idle", randf_range(2.0, 5.0))
		_time_left = maxf(_time_left, 1.0)
		# Giants stand still, or their legs would sweep away a car that drives under them.
		_wanted_heading = _heading if _is_giant() else atan2(to_car.x, to_car.z)
		return

	if state == State.WALK and _flat(_goal - global_position).length() < 1.5:
		_time_left = 0.0
	if _time_left <= 0.0:
		var at_home := _flat(home - global_position).length() < roam_radius * 1.2
		if at_home and _is_bedtime() and _restless <= 0.0 and _has_room_to_lie():
			_lie_down()
		elif state == State.WALK and at_home:
			_start_grazing()
		else:
			var angle := randf() * TAU
			_start_walking(home + Vector3(cos(angle), 0, sin(angle)) * roam_radius * sqrt(randf()))


## Where it runs along: behind the car, at its side.
func _get_place_beside_car() -> Vector3:
	return _car.global_position - _car.global_basis.z * 4.5 + _car.global_basis.x * _side * 2.2


## The back to the car, and a blow with the tail when the car is within reach.
func _guard(to_car: Vector3, distance: float) -> void:
	if state != State.GUARD:
		_stand(State.GUARD, "Idle", 1.0)
	_time_left = 1.0
	_wanted_heading = atan2(-to_car.x, -to_car.z)
	var aimed := absf(wrapf(_wanted_heading - _heading, -PI, PI)) < 0.5
	if _cooldown <= 0.0 and aimed and distance < spec.tail_reach + CAR_HALF.y + 1.0:
		_cooldown = TAIL_PAUSE
		_tail_hit = TAIL_HIT_TIME
		_player.stop(true)
		_play("Attack_Tail", 1.0)
	elif _cooldown <= TAIL_PAUSE - 1.3:
		_play("Idle", 1.0)


func _hit_with_tail() -> void:
	var back := -Vector3(sin(_heading), 0.0, cos(_heading))
	var to_car := _flat(_car.global_position - global_position)
	if state != State.GUARD or to_car.length() > spec.tail_reach + CAR_HALF.y or back.dot(to_car.normalized()) < 0.5:
		return
	# Away and to the side to which the tail swings.
	var aside := back.cross(Vector3.UP)
	_car.sleeping = false
	_car.apply_central_impulse((to_car.normalized() + aside * 0.5).normalized() * _car.mass * spec.charge_push)
	call_out()


func _is_safe(car_distance: float) -> bool:
	return refuge.is_finite() and car_distance > REFUGE_DANGER \
			and _flat(refuge - global_position).length() < REFUGE_RADIUS


## Nobody sees it, so it need not walk back from its refuge.
func _return_home() -> void:
	if _flat(home - global_position).length() < roam_radius * 1.2:
		return
	var angle := randf() * TAU
	_step_to(home + Vector3(cos(angle), 0.0, sin(angle)) * roam_radius * randf_range(0.3, 0.9))
	_start_grazing()
	_update_pose(1.0)
	reset_physics_interpolation()


func _is_climber() -> bool:
	return spec.max_slope > MAX_SLOPE


## Whether cars can drive under it.
func _is_giant() -> bool:
	return spec.leg_radius > 0.0


func _is_down() -> bool:
	return state in [State.LIE_DOWN, State.SLEEP, State.GET_UP]


func _is_bedtime() -> bool:
	return spec.sleep != null and (TimeOfDay.brightness < DARK) != spec.sleeps_by_day


## What it does while it lies or gets up. Only what comes close wakes it.
func _decide_lying(distance: float, noticed: float, coming: bool) -> void:
	if state == State.GET_UP:
		_flee_when_up = _flee_when_up or coming and not spec.fearless
		if _time_left <= 0.0:
			if _flee_when_up:
				_start_fleeing(false, _threat)
			else:
				_start_grazing()
		return
	var shy := spec.reaction == AnimalSpec.Reaction.FLEE
	var ball := _find_coming_ball() if shy else null
	if ball:
		_wake_up(true, true, ball)
	elif coming or distance < maxf(noticed * SLEEP_ALERTNESS, WAKE_DISTANCE):
		_wake_up(shy or coming and not spec.fearless, shy, _car)
	elif not _is_bedtime():
		# In the morning one after the other.
		if randf() < 0.04:
			_wake_up(false, false)
	elif state == State.LIE_DOWN and _time_left <= 0.0:
		state = State.SLEEP
		_play("sleep/Sleep", 1.0)


func _lie_down() -> void:
	_stand(State.LIE_DOWN, "sleep/LieDown", _player.get_animation("sleep/LieDown").length)
	_speed = 0.0


func _wake_up(flee: bool, alarm_others: bool, threat: RigidBody3D = null) -> void:
	state = State.GET_UP
	_flee_when_up = flee
	_threat = threat
	_restless = RESTLESS_TIME * randf_range(0.7, 1.5)
	var speed := JUMP_UP_SPEED if threat else GET_UP_SPEED
	_player.speed_scale = 1.0
	# From wherever it was, if it was still lying down.
	_player.play("sleep/LieDown", 0.15, -speed, true)
	_time_left = _player.current_animation_position / speed
	if alarm_others:
		startled.emit(self)


## Nobody sees animals far away or before the level begins, so there they lie down and get
## up at once.
func _settle() -> void:
	_settled = true
	if _is_bedtime() and state != State.SLEEP:
		state = State.SLEEP
		_speed = 0.0
		_wanted_speed = 0.0
		_player.speed_scale = 1.0
		_player.play("sleep/Sleep", 0.0)
		_player.seek(randf() * _player.current_animation_length, true)
		_update_pose(1.0)
	elif _is_down() and not _is_bedtime():
		_stop_lying()
		_start_grazing()
		_update_pose(1.0)


## On its feet at once. Not every animation moves all bones, so without this some would stay
## where they lay, such as the tail.
func _stop_lying() -> void:
	_player.stop()
	for skeleton: Skeleton3D in find_children("*", "Skeleton3D", true, false):
		skeleton.reset_bone_poses()


## Not on top of another one of the herd.
func _has_room_to_lie() -> bool:
	for other in _get_herd():
		if other != self and _flat(global_position - other.global_position).length() < _body.size.z * 0.8:
			return false
	return true


func _start_grazing() -> void:
	if spec.grazes:
		_stand(State.GRAZE, ["Eating", "Eating", "Idle", "Idle_2"].pick_random(), randf_range(5.0, 14.0))
	else:
		_stand(State.GRAZE, ["Idle", "Idle_2"].pick_random(), randf_range(3.0, 8.0))


func _stand(new_state: State, animation: String, time: float) -> void:
	state = new_state
	_time_left = time
	_wanted_speed = 0.0
	_play(animation, 1.0)


func _start_walking(to: Vector3) -> void:
	state = State.WALK
	_goal = to
	_time_left = clampf(_flat(to - global_position).length() / spec.walk_speed * 1.3, 3.0, 60.0)
	_wanted_speed = spec.walk_speed


## A ball that rolls towards the animal and is close already.
func _find_coming_ball() -> KickBall:
	for ball: KickBall in get_tree().get_nodes_in_group(KickBall.GROUP):
		var speed := ball.linear_velocity.length()
		var way := _flat(global_position - ball.global_position)
		if speed > 3.0 and way.length() < 4.0 + speed * 0.7 \
				and _flat(ball.linear_velocity).normalized().dot(way.normalized()) > 0.8:
			return ball
	return null


func _start_fleeing(alarm_others: bool, threat: RigidBody3D = null) -> void:
	_threat = threat if is_instance_valid(threat) else _car
	_run(State.FLEE, 20.0 if refuge.is_finite() else randf_range(2.5, 4.5))
	if randf() < spec.fright_calls:
		call_out()
	if alarm_others:
		startled.emit(self)


func _run(new_state: State, time: float) -> void:
	state = new_state
	_time_left = time
	_wanted_speed = spec.run_speed * randf_range(0.9, 1.05)


## Turns towards the goal, around trees, water and steep slopes.
func _choose_way() -> void:
	if state in [State.GRAZE, State.WATCH, State.GUARD] or _is_down():
		return
	var way := _flat(_goal - global_position)
	if state == State.FLEE:
		# Away from the threat, and out of its path rather than along it.
		var threat: RigidBody3D = _threat if is_instance_valid(_threat) else _car
		way = _flat(global_position - threat.global_position).normalized()
		var path := _flat(threat.linear_velocity)
		if path.length() > 2.0:
			path = path.normalized()
			var aside := way - path * way.dot(path)
			if aside.length() < 0.1:
				aside = path.cross(Vector3.UP) * _side
			way = way * 0.6 + aside.normalized()
		if refuge.is_finite():
			# To the refuge, but around a threat that is close.
			var near := clampf(1.5 - _flat(global_position - threat.global_position).length() / 12.0, 0.0, 1.0)
			way = _flat(refuge - global_position).normalized() + way * near
	for other in _get_herd():
		var gap := _flat(global_position - other.global_position)
		if other != self and gap.length() < maxf(2.0, spec.body_radius * 2.5 + (spec.body_length if _is_giant() else 0.0)):
			way += gap.normalized() * 0.5 * maxf(way.length(), 1.0)
	if way.length() < 0.1:
		return
	var direct := atan2(way.x, way.z)
	for detour in DETOURS:
		var heading := direct + deg_to_rad(detour * _side)
		if _is_free(heading):
			_wanted_heading = heading
			_blocked = false
			return
	_blocked = true


func _is_free(heading: float) -> bool:
	var direction := Vector3(sin(heading), 0.0, cos(heading))
	var reach := 3.0 + _speed * 0.5 + spec.body_length / 2.0 + spec.body_middle
	var height := global_position.y
	for distance: float in [reach * 0.5, reach]:
		var ground := _find_ground(global_position + direction * distance)
		if ground == null or ground.closed or absf(ground.height - height) > spec.max_slope * distance:
			return false
	# Big animals look ahead with both flanks.
	var flank := Vector3(direction.z, 0.0, -direction.x) * spec.body_radius * 0.7
	for side: float in ([-1.0, 1.0] if spec.body_length > 0.0 else [0.0]):
		var from := global_position + Vector3.UP * 0.8 + flank * side
		# Without terrain there are walls and houses in the way, too.
		var query := PhysicsRayQueryParameters3D.create(from, from + direction * reach, 2 if is_instance_valid(terrain) else 3)
		if _car:
			query.exclude = [_car.get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			return false
	return true


func _move(delta: float) -> void:
	var turning := wrapf(_wanted_heading - _heading, -PI, PI)
	var turn_speed := GIANT_TURN_SPEED if _is_giant() else 2.0 if _speed < 3.0 else 4.5
	_heading += clampf(turning, -turn_speed * delta, turn_speed * delta)
	# Slow down for sharp turns.
	var wanted := 0.0 if _blocked else _wanted_speed * clampf(1.3 - absf(turning) * 0.6, 0.25, 1.0)
	_speed = move_toward(_speed, wanted, (12.0 if _wanted_speed > spec.walk_speed * 2.0 else 4.0) * delta)
	if _speed > 0.05 or not _blocked:
		var step := Vector3(sin(_heading), 0.0, cos(_heading)) * _speed * delta
		if _is_climber():
			# Its speed is the one along the slope.
			step *= _up.y / maxf(Vector2(_up.y, _up.dot(step.normalized())).length(), 0.01)
		var next := global_position + step
		_step_to(next)
	if state in [State.WALK, State.FLEE, State.CHASE, State.CHARGE]:
		if _speed > spec.walk_speed * 2.0:
			_play("Gallop", clampf(_speed / (spec.run_stride * spec.model_scale), 0.7, 1.9))
		elif _speed > 0.2:
			_play("Walk", clampf(_speed / (spec.walk_stride * spec.model_scale), 0.5, 2.2))
		else:
			_play("Idle", 1.0)
	_update_pose(1.0 - exp(-8.0 * delta))


func _step_to(next: Vector3) -> void:
	var ground := _find_ground(next)
	if ground == null or ground.closed and not _is_closed(global_position):
		_speed = 0.0
		return
	global_position = Vector3(next.x, ground.height, next.z)
	_up = ground.normal


func _update_pose(weight: float) -> void:
	# Lean halfway with the slope, or lie flat on it. Climbers lean more, or their front hooves would sink in.
	var up := _up.lerp(Vector3.UP, 0.0 if state in [State.LIE_DOWN, State.SLEEP] else 0.1 if _is_climber() else 0.4).normalized()
	var forward := Vector3(sin(_heading), 0.0, cos(_heading))
	var target := Basis.looking_at(forward.slide(up), up, true)
	basis = Basis(basis.get_rotation_quaternion().slerp(target.get_rotation_quaternion(), weight)) if weight < 1.0 else target


func _touch_car() -> void:
	if _feet.is_empty():
		# The place along its body that is nearest to the car.
		var forward := Vector3(sin(_heading), 0.0, cos(_heading))
		_touch_car_at(forward * clampf((_car.global_position - global_position).dot(forward),
			spec.body_middle - spec.body_length / 2.0, spec.body_middle + spec.body_length / 2.0), spec.body_radius)
		return
	for foot in _feet:
		var place := _skeleton.global_transform * _skeleton.get_bone_global_pose(foot).origin
		_touch_car_at(_flat(place - global_position), spec.leg_radius)


## The car against the part of the body that is `along` from its origin.
func _touch_car_at(along: Vector3, radius: float) -> void:
	var local := _car.to_local(global_position + along)
	if absf(local.y) > 2.0:
		return
	var half := CAR_HALF + Vector2.ONE * radius
	if absf(local.x) > half.x or absf(local.z) > half.y:
		return
	var car_velocity := _car.linear_velocity
	# Towards the nearest side of the car.
	var out := Vector3(signf(local.x), 0, 0)
	if half.y - absf(local.z) < half.x - absf(local.x):
		out = Vector3(0, 0, signf(local.z))
	var outwards := _flat(_car.global_basis * out).normalized()
	if state == State.CHARGE:
		_car.apply_central_impulse(-outwards * _car.mass * spec.charge_push)
		_cooldown = 8.0
		_speed = 0.0
		_stand(State.WATCH, "Attack_Headbutt", 1.5)
	elif spec.fearless and car_velocity.dot(outwards) > 1.0:
		_car.apply_central_impulse(-outwards * _car.mass * car_velocity.dot(outwards) * 1.2)
	elif car_velocity.dot(outwards) > THROW_SPEED:
		_car.apply_central_impulse(-car_velocity * _car.mass * 0.04)
		_tumble(car_velocity * 0.8 + outwards * 2.0 + Vector3.UP * minf(2.5 + car_velocity.length() * 0.15, 6.0), _car)
		return
	# Step out of the car's box.
	var edge := local
	if out.x != 0.0:
		edge.x = out.x * half.x
	else:
		edge.z = out.z * half.y
	var place := _car.to_global(edge)
	_step_to(Vector3(place.x - along.x, global_position.y, place.z - along.z))


func _tumble(velocity: Vector3, by: RigidBody3D) -> void:
	if _is_down():
		_stop_lying()
	state = State.THROWN
	_threat = by
	_velocity = velocity
	_play("Idle_HitReact_Left", 1.0)
	call_out()
	startled.emit(self)


func _fly(delta: float) -> void:
	_velocity.y -= GRAVITY * delta
	var next := global_position + _velocity * delta
	var ground := _find_ground(next)
	if ground == null:
		# Beyond the edge of the world: just come down here.
		_velocity = Vector3(0.0, _velocity.y, 0.0)
		next = Vector3(global_position.x, next.y, global_position.z)
		ground = _find_ground(next)
	rotate_object_local(Vector3.RIGHT, 7.0 * delta)
	global_position = next
	if ground == null or next.y > ground.height:
		return
	global_position.y = ground.height
	_up = ground.normal
	_heading = atan2(_velocity.x, _velocity.z)
	_wanted_heading = _heading
	_speed = 0.0
	_start_fleeing(false, _threat)
	_time_left = 5.0


class Ground:
	var height := 0.0
	var normal := Vector3.UP
	## Where this animal does not go: water, or for those that swim, dry land.
	var closed := false


## Returns null where there is no ground.
func _find_ground(place: Vector3) -> Ground:
	var ground := Ground.new()
	if is_instance_valid(terrain):
		# Terrain3D only has collision near the camera, so read its data instead.
		# get_height does not interpolate between the grid points.
		var spacing := terrain.vertex_spacing
		var corner := Vector3(floorf(place.x / spacing), 0.0, floorf(place.z / spacing)) * spacing
		var part := Vector2(place.x - corner.x, place.z - corner.z) / spacing
		var data := terrain.data
		var a := data.get_height(corner)
		var b := data.get_height(corner + Vector3(spacing, 0, 0))
		var c := data.get_height(corner + Vector3(0, 0, spacing))
		var d := data.get_height(corner + Vector3(spacing, 0, spacing))
		ground.height = lerpf(lerpf(a, b, part.x), lerpf(c, d, part.x), part.y)
		if is_nan(ground.height):
			return null
		ground.normal = Vector3(a + c - b - d, 2.0 * spacing, a + b - c - d).normalized()
	else:
		var query := PhysicsRayQueryParameters3D.create(place + Vector3.UP * 4.0, place + Vector3.DOWN * 20.0, 1)
		if _car:
			query.exclude = [_car.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return null
		ground.height = hit.position.y
		ground.normal = hit.normal
	ground.closed = _is_closed(Vector3(place.x, ground.height, place.z))
	if spec.swims:
		var afloat := _get_water_level(place) - spec.swim_depth
		if ground.height < afloat:
			ground.height = afloat
			ground.normal = Vector3.UP
	return ground


func _is_closed(place: Vector3) -> bool:
	return place.y > _get_water_level(place) + SWIMMERS_SHORE if spec.swims else _is_wet(place)


## Height of the water's surface at this place, or -INF where there is none.
func _get_water_level(place: Vector3) -> float:
	for water: Water in get_tree().get_nodes_in_group(Water.GROUP):
		var local := water.to_local(place)
		if absf(local.x) < water.size.x / 2.0 and absf(local.z) < water.size.y / 2.0:
			return water.global_position.y
	return -INF


func _is_wet(place: Vector3) -> bool:
	for water: Water in get_tree().get_nodes_in_group(Water.GROUP):
		var local := water.to_local(place)
		if local.y < -WATER_MARGIN and absf(local.x) < water.size.x / 2.0 and absf(local.z) < water.size.y / 2.0:
			return true
	return false


func _get_herd() -> Array[Animal]:
	var herd := get_parent() as AnimalHerd
	return herd.get_members() if herd else []


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _play(animation: String, speed: float) -> void:
	# Models with fewer animations, such as the sheep, stand still instead.
	if not _player.has_animation(animation):
		animation = "Idle"
	_player.speed_scale = speed
	if _player.current_animation != animation:
		_player.play(animation, 0.25)


func _show_model() -> void:
	var model := spec.model.instantiate() as Node3D
	model.scale = Vector3.ONE * spec.model_scale
	add_child(model)
	_player = model.find_children("*", "AnimationPlayer", true, false)[0]
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for animation in _player.get_animation_list():
		if animation not in ["Attack_Headbutt", "Attack_Tail", "Idle_HitReact_Left"]:
			_player.get_animation(animation).loop_mode = Animation.LOOP_LINEAR
	if spec.extra:
		add_child(spec.extra.instantiate())
	if spec.sleep:
		_player.add_animation_library(&"sleep", spec.sleep)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = spec.visible_distance
		for i in mesh.mesh.get_surface_count() if spec.fade_near > 0.0 else 0:
			var material := mesh.mesh.surface_get_material(i) as BaseMaterial3D
			material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
			material.distance_fade_min_distance = spec.fade_near * 0.6
			material.distance_fade_max_distance = spec.fade_near
	ScreenColors.apply(model)
	SoftSkin.register(model)
	if spec.leg_radius > 0.0:
		_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
		for bone in _skeleton.get_bone_count():
			if _skeleton.get_bone_name(bone).ends_with("Foot"):
				_feet.append(bone)
	_body = _measure_body(model)


## The box around the bones, without the skin that surrounds them.
func _measure_body(model: Node3D) -> AABB:
	var box := AABB(Vector3.UP * 0.5, Vector3.ZERO)
	for skeleton: Skeleton3D in model.find_children("*", "Skeleton3D", true, false):
		var to_animal := global_transform.affine_inverse() * skeleton.global_transform
		for bone in skeleton.get_bone_count():
			box = box.expand(to_animal * skeleton.get_bone_global_rest(bone).origin)
	return box.grow(0.1)
