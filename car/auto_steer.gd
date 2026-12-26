class_name AutoSteer
extends RefCounted
## Steering help for small children, chosen in the menu: while the player does not steer, the
## car drives straight on, forwards or backwards, but steers around whatever is in its way. It
## slows down where that takes time, and backs out of dead ends while the pedal is held.
##
## Ten times a second it tries some ways to go: each turns for a while and then leads straight
## on. Along each it feels for trees, walls, rocks, steep ground, drops, deep water, big
## animals and anything in the group HAZARDS, and it takes the clearest one, straight on if that
## is free.

## Nodes with a method `is_dangerous(place: Vector3) -> bool`, such as the lava.
const HAZARDS := &"auto_steer_hazards"

const PLAN_TIME := 0.1
## Shares of the full steering angle to try. The smaller ones first: they win a tie.
const CHOICES: Array[float] = [0.12, -0.12, 0.25, -0.25, 0.45, -0.45, 0.7, -0.7, 1.0, -1.0]
## How far it looks: so many metres, and so many seconds of driving more.
const LOOK := 10.0
const LOOK_TIME := 1.5
const LOOK_MOST := 55.0
## Distance between two places looked at, at least; and their greatest number on one way.
const STEP := 1.8
const MOST_STEPS := 18
## Share of a way on which the wheels are turned; the rest leads straight on.
const TURN_SHARE := 0.5
const MOST_TURN := 1.6  # radians
## Half the width of a car, and the room beside it: near the car and far away.
const HALF_WIDTH := 1.1
const ROOM_NEAR := 0.15
const ROOM_FAR := 0.5
## From the middle of the car to its axles and bumpers.
const AXLE := 1.3
const BUMPER := 2.3
## Steepest ground it drives up, down and along the side of, as height per distance. A car that
## is on steeper ground already may go down or along it, or it would see no way out, but never further up.
const CLIMB := 0.4
const DESCENT := 0.5
const TILT := 0.35
const STEEPER := 0.1
## Deepest water it drives through, in metres. Puddles are fun.
const WADE := 0.5
## Trees and other things (layer 2) and traffic (3); the ground (1) is felt with rays.
const THINGS := 2 | 4
const GROUND := 1
## Braking it counts on where the grip is good, in m/s².
const BRAKING := 5.0
## Metres in front of an obstacle where it wants to have stopped.
const STOP_GAP := 3.0
## How many metres of free way a full turn of the wheels is worth, and a change of mind.
const TURN_COST := 3.0
const CHANGE_COST := 2.0
## Faster than this the car could not get around things in time.
const TOP_SPEED := 65.0 / 3.6
## Not getting this far in this time while a pedal is held means stuck; then it drives the other way.
const STUCK_TIME := 1.4
const STUCK_DISTANCE := 1.2
## Slowed down to a crawl with less free way than this, it need not wait to know.
const DEAD_END := 3.5
const CRAWL := 2.0
const STUCK_SPEED := 0.7
## Seconds and metres it goes back, and how many times that at most after several tries.
const ESCAPE_TIME := 2.6
const ESCAPE_DISTANCE := 7.0
const LONGEST_ESCAPE := 3
## Going back without moving for so long, such as on a steep muddy bank, it is stuck for good.
const HOPELESS_TIME := 2.0
const HOPELESS_DISTANCE := 0.5
## After driving so far from a dead end it chooses the side to turn to anew.
const SIDE_KEPT := 25.0
## Lying on its side or roof for so long, or getting stuck so often without getting away, the car is
## put back as with R, which small children do not know.
const TIPPED_TIME := 2.5
const MOST_ESCAPES := 4

static var enabled: bool = Settings.read("car", "auto_steer", false)

## What it wants: 1 is full left, -1 full right, as from the player's stick.
var steer := 0.0
var throttle := 0.0
var brake := 0.0
## Free metres on the way it has chosen, or INF; for tests.
var clear := INF
## How often it had to back out of a dead end; for tests.
var escapes := 0

var _car: Car
var _wait := 0.0
var _stuck := 0.0
var _stuck_at := Vector3.ZERO
var _escape := 0.0
var _escape_from := Vector3.ZERO
var _escape_time := 0.0
## Dead ends since it last got away, and the time it has been lying on its side.
var _tries := 0
var _tipped := 0.0
## Which way the nose turns while getting out: 1 left, -1 right, 0 not chosen.
var _side := 0.0
var _box := BoxShape3D.new()
var _box_query := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _space: PhysicsDirectSpaceState3D
# What stands near the car, collected for each plan.
var _waters: Array[Water] = []
var _hazards: Array[Node] = []
## Position and radius (w) of what big animals block.
var _animals: Array[Vector4] = []
var _wade := WADE
var _descent := DESCENT
var _tilt := TILT


static func choose(on: bool) -> void:
	enabled = on
	Settings.write("car", "auto_steer", on)


func _init(car: Car) -> void:
	_car = car
	_box_query.shape = _box
	_box_query.collision_mask = THINGS
	_box_query.exclude = [car.get_rid()]
	_ray.collision_mask = GROUND
	_ray.exclude = [car.get_rid()]


## Forgets everything, as the car was put somewhere else.
func reset() -> void:
	steer = 0.0
	clear = INF
	_wait = 0.0
	_stuck = 0.0
	_escape = 0.0
	_side = 0.0
	_tries = 0
	_tipped = 0.0


## Takes what the player does and works out `steer`, `throttle` and `brake`. Whoever steers is in charge.
func drive(delta: float, stick: float, gas: float, reverse: float) -> void:
	throttle = gas
	brake = reverse
	if stick != 0.0 or _car.held:
		reset()
		steer = stick
		return
	if _car.global_basis.y.y < 0.4:
		steer = 0.0
		_tipped += delta
		if _tipped > TIPPED_TIME:
			_car.free_from_trouble("steering help: tipped over")
		return
	_tipped = 0.0
	# As in Car._update_pedals: the accelerator counts if both are pressed.
	var pedal := 1.0 if gas > 0.0 else -1.0 if reverse > 0.0 else 0.0
	var speed := _car.get_forward_speed()
	_notice_stuck(delta, pedal)
	var wanted := pedal
	if _escape > 0.0:
		_escape -= delta
		_escape_time += delta
		if pedal != 0.0 and _escape_time > HOPELESS_TIME and _car.global_position.distance_to(_escape_from) < HOPELESS_DISTANCE:
			_car.free_from_trouble("steering help: stuck")
			return
		wanted = -pedal
		if pedal == 0.0 or _car.global_position.distance_to(_escape_from) > ESCAPE_DISTANCE * mini(_tries, LONGEST_ESCAPE):
			_end_escape()
			wanted = pedal
	# While it still rolls the other way, that is where to look.
	var way := signf(speed) if absf(speed) > 1.0 else wanted
	if way == 0.0:
		steer = 0.0
		clear = INF
		return
	_wait -= delta
	if _wait <= 0.0:
		_wait = PLAN_TIME
		_plan(way, absf(speed))
		if _escape > 0.0 and clear < 1.0 and way == wanted and absf(speed) < STUCK_SPEED:
			_end_escape()  # No way out there either.
	if _escape > 0.0:
		var power := maxf(gas, reverse)
		throttle = power if wanted > 0.0 else 0.0
		brake = power if wanted < 0.0 else 0.0
	_limit_speed(way, speed)


func _notice_stuck(delta: float, pedal: float) -> void:
	if _side != 0.0 and _escape <= 0.0 and _car.global_position.distance_to(_escape_from) > SIDE_KEPT:
		_side = 0.0
		_tries = 0
	var waits := pedal == 0.0 or _escape > 0.0 or _car.global_position.distance_to(_stuck_at) > STUCK_DISTANCE or _car.handbrake_on or _car.is_on_moving_ground()
	if waits:
		_stuck = 0.0
		_stuck_at = _car.global_position
	else:
		_stuck += delta
	if pedal != 0.0 and _escape <= 0.0 and clear < DEAD_END and absf(_car.get_forward_speed()) < CRAWL and not _car.is_on_moving_ground():
		_stuck += delta * 3.0
	if _stuck < STUCK_TIME:
		return
	_stuck = 0.0
	_wait = 0.0
	_tries += 1
	if _tries > MOST_ESCAPES:
		_car.free_from_trouble("steering help: stuck")
		return
	_escape = ESCAPE_TIME * mini(_tries, LONGEST_ESCAPE)
	_escape_from = _car.global_position
	_escape_time = 0.0
	escapes += 1
	if _side == 0.0:
		_prepare(0.0)
		var left := _feel(pedal, 1.0, LOOK, _car.get_max_steering())
		var right := _feel(pedal, -1.0, LOOK, _car.get_max_steering())
		_side = 1.0 if left > right else -1.0 if right > left else [1.0, -1.0].pick_random()


func _end_escape() -> void:
	_escape = 0.0
	_wait = 0.0
	_stuck = 0.0


## Slow enough to stop before what is in the way, should there be no way around.
func _limit_speed(way: float, speed: float) -> void:
	if absf(speed) > TOP_SPEED:
		if way > 0.0:
			throttle = 0.0
		else:
			brake = 0.0
	if is_inf(clear):
		return
	var braking := BRAKING * clampf(_car.ground_grip, 0.15, 1.0)
	var limit := sqrt(2.0 * braking * maxf(clear - STOP_GAP, 0.0))
	var excess := absf(speed) - limit
	if excess <= 0.0:
		return
	var press := clampf(excess * 0.4, 0.0, 1.0)
	throttle = 0.0 if way > 0.0 else press
	brake = press if way > 0.0 else 0.0


## Chooses the way to go and how the wheels must be turned for it.
func _plan(way: float, speed: float) -> void:
	var reach := minf(LOOK + speed * LOOK_TIME, LOOK_MOST)
	var most := _car.get_max_steering()
	_prepare(reach)
	if _escape > 0.0:
		# Turning towards the chosen side matters more than getting far.
		reach = ESCAPE_DISTANCE
		var best := -INF
		for share: float in [1.0, 0.6, 0.25, 0.0, -0.4]:
			# Backwards, wheels to the right turn the nose to the left.
			var choice := share * _side * way
			var free := _feel(way, choice, reach, most)
			var worth := minf(free, reach) + share * 3.0
			if worth > best:
				best = worth
				steer = choice
				clear = free
		return
	clear = _feel(way, 0.0, reach, most)
	if is_inf(clear):
		steer = 0.0
		return
	var before := steer
	var best := clear - absf(before) * CHANGE_COST
	steer = 0.0
	for choice in CHOICES:
		var cost := absf(choice) * TURN_COST + absf(choice - before) * CHANGE_COST
		if reach - cost <= best:
			continue
		var free := _feel(way, choice, reach, most)
		if minf(free, reach) - cost > best:
			best = minf(free, reach) - cost
			steer = choice
			clear = free


func _prepare(reach: float) -> void:
	_space = _car.get_world_3d().direct_space_state
	var tree := _car.get_tree()
	_waters.assign(tree.get_nodes_in_group(Water.GROUP))
	_hazards = tree.get_nodes_in_group(HAZARDS)
	# A car that is in deeper water already may drive through it to get out.
	_wade = maxf(WADE, _car.water_depth + 0.1)
	var slope := _car.global_basis.z.y
	_descent = maxf(DESCENT, absf(slope) + STEEPER)
	_tilt = maxf(TILT, absf(_car.global_basis.x.y) + STEEPER)
	_animals.clear()
	for animal: Animal in tree.get_nodes_in_group(Animal.GROUP):
		# The others get out of the way themselves.
		if animal.spec.fearless and animal.global_position.distance_to(_car.global_position) < reach + 15.0:
			_animals.append_array(animal.get_obstacles())


## How many metres are free on a way, or INF if all of it is. `way` is 1 forwards and -1
## backwards, `choice` the share of the steering angle `most`.
func _feel(way: float, choice: float, reach: float, most: float) -> float:
	var forward := _car.global_basis.z
	var heading := atan2(forward.x, forward.z)
	# The rear axle follows the arc; the bumper that leads feels the way.
	var axle := _car.global_position - _direction(heading) * AXLE
	var bumper := AXLE + BUMPER if way > 0.0 else AXLE - BUMPER
	var bend := tan(choice * most) / _car.get_wheelbase()
	var step := maxf(STEP, reach / MOST_STEPS)
	var ground := _find_ground(axle + _direction(heading) * bumper, 1.0, 5.0)
	if ground.is_empty():
		return INF  # In the air.
	var last: Vector3 = ground.position
	var last_side := _get_side(heading, ground.normal)
	var turned := 0.0
	var gone := 0.0
	while gone < reach:
		gone += step
		if gone <= maxf(reach * TURN_SHARE, step) and absf(turned) < MOST_TURN:
			var turn := bend * step * way
			axle += _direction(heading + turn / 2.0) * step * way
			heading += turn
			turned += turn
		else:
			axle += _direction(heading) * step * way
		var direction := _direction(heading)
		var place := axle + direction * bumper
		place.y = last.y
		var run := Vector2(place.x - last.x, place.z - last.z).length()
		ground = _find_ground(place, run * CLIMB + 0.6, run * _descent + 0.6)
		if ground.is_empty():
			return gone - step
		var here: Vector3 = ground.position
		var rise := here.y - last.y
		# Small bumps and kerbs are no slopes.
		if rise > maxf(run * CLIMB, 0.35) or rise < -maxf(run * _descent, 0.5):
			return gone - step
		var side := _get_side(heading, ground.normal)
		if absf(side.y) > _tilt:
			return gone - step
		if _is_dangerous(here):
			return gone - step
		var room := HALF_WIDTH + lerpf(ROOM_NEAR, ROOM_FAR, clampf(gone / 10.0, 0.0, 1.0))
		for edge: float in [0.0, room, -room]:
			_ray.from = last + last_side * edge + Vector3.UP * 0.75
			_ray.to = here + side * edge + Vector3.UP * 0.75
			if not _space.intersect_ray(_ray).is_empty():
				return gone - step
		# The whole car, as its tail swings, too.
		var along := (here - last).normalized() * way
		if along.dot(direction) < 0.5:
			along = direction
		_box.size = Vector3(room * 2.0, 1.4, BUMPER * 2.0)
		var up := along.cross(side).normalized()
		_box_query.transform = Transform3D(Basis(side, up, side.cross(up)), here - along * BUMPER * way + up * 1.1)
		if not _space.intersect_shape(_box_query, 1).is_empty():
			return gone - step
		if _hits_animal(here - along * BUMPER * way, direction, room):
			return gone - step
		last = here
		last_side = side
	return INF


func _direction(heading: float) -> Vector3:
	return Vector3(sin(heading), 0.0, cos(heading))


## To the left of the car, along the ground.
func _get_side(heading: float, normal: Vector3) -> Vector3:
	return normal.cross(_direction(heading)).normalized()


func _find_ground(place: Vector3, above: float, below: float) -> Dictionary:
	_ray.from = place + Vector3.UP * above
	_ray.to = place + Vector3.DOWN * below
	return _space.intersect_ray(_ray)


func _is_dangerous(place: Vector3) -> bool:
	for water in _waters:
		if water.global_position.y - place.y < _wade:
			continue
		var local := water.to_local(place)
		if absf(local.x) < water.size.x / 2.0 and absf(local.z) < water.size.y / 2.0:
			return true
	for hazard in _hazards:
		if hazard.is_dangerous(place):
			return true
	return false


func _hits_animal(middle: Vector3, direction: Vector3, room: float) -> bool:
	for animal in _animals:
		var gap := Vector3(animal.x, animal.y, animal.z) - middle
		if absf(gap.y) < 3.0 and absf(gap.dot(direction)) < BUMPER + animal.w \
				and absf(gap.x * direction.z - gap.z * direction.x) < room + animal.w:
			return true
	return false
