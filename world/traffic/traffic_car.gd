class_name TrafficCar
extends RigidBody3D
## A car that follows a TrafficRoute, keeps its distance and obeys junctions.
## It can be pushed away; after a moment it drives back to its lane. It glides on
## a level plane instead of using suspension, so routes must be flat.

const GROUP := &"traffic_cars"
const SOFT_BRAKING := 2.5
const HARD_BRAKING := 8.0
const ACCELERATION := 2.2
## Sideways grip of the tyres.
const GRIP := 9.0
## Gap to the car in front when standing, measured between the bumpers.
const GAP := 2.0
## Half the width of the strip in front of the car that must be free.
const STRIP := 2.0
## A sudden change of speed above this means that something hit the car.
const HIT_SPEED := 1.0
const LOOK_INTERVAL := 4
const MODEL_SCALE := Vector3(1.45, 1.4, 1.55)

## Time the car rolls on without a driver after it was hit.
@export_range(0, 10, 0.1, "suffix:s") var shock_time := 1.5
## A car that cannot get away for this long is put back on its route, as soon as
## the player is far enough away not to see it jump.
@export_range(2, 60, 1, "suffix:s") var stuck_time := 12.0
@export_range(0, 200, 5, "suffix:m") var rescue_distance := 50.0

@export_group("Making way for a siren")
@export_range(0, 150, 5, "suffix:m") var yield_distance := 60.0
## How far the car moves to the right. More would put it on the pavement.
@export_range(0, 4, 0.1, "suffix:m") var yield_shift := 1.3
## Time until the car drives on after the emergency vehicle has passed.
@export_range(0, 10, 0.1, "suffix:s") var yield_pause := 1.5

var route: TrafficRoute
var model: PackedScene

## Position on the route, in metres.
var offset := 0.0
var half_length := 2.2

var _crossing: TrafficRoute.Crossing
var _entered := false
var _free_distance := INF
var _shock := 0.0
# Remaining time of making way, and how far the car should be right of its lane.
var _yield := 0.0
var _side := 0.0
var _stuck := 0.0
var _last_velocity := Vector3.ZERO
var _frame := 0
var _wheels: Array[Node3D] = []
var _spin := 0.0

@onready var _shape: CollisionShape3D = $Shape


func _ready() -> void:
	add_to_group(GROUP)
	# Spread the work of looking ahead over several frames.
	_frame = get_index()
	_show_model()


func _exit_tree() -> void:
	_leave_junction()


func put_on_route(new_offset: float) -> void:
	_leave_junction()
	offset = fposmod(new_offset, route.length)
	var direction := route.get_direction(offset)
	global_transform = Transform3D(Basis(Vector3.UP, atan2(direction.x, direction.z)), route.get_point(offset))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_last_velocity = Vector3.ZERO
	_shock = 0.0
	_yield = 0.0
	_side = 0.0
	_stuck = 0.0
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	_frame += 1
	offset = route.find_offset(global_position, offset)
	if _frame % LOOK_INTERVAL == 0:
		_free_distance = _look_ahead()
		if _must_yield():
			_yield = yield_pause
	_yield = maxf(_yield - delta, 0.0)
	if (linear_velocity - _last_velocity).length() > HIT_SPEED:
		_shock = shock_time
	if _shock > 0.0:
		_shock -= delta
		linear_velocity = linear_velocity.move_toward(Vector3.ZERO, GRIP * 0.6 * delta)
		angular_velocity = angular_velocity.move_toward(Vector3.ZERO, 3.0 * delta)
	else:
		_drive(delta)
	_last_velocity = linear_velocity
	_check_stuck(delta)
	_turn_wheels(delta)


func _drive(delta: float) -> void:
	var forward := global_basis.z
	var speed := linear_velocity.dot(forward)
	var free := minf(_free_distance, _get_distance_to_stop(speed))
	var wanted := minf(route.get_speed(offset), sqrt(2.0 * SOFT_BRAKING * maxf(free, 0.0)))
	_side = move_toward(_side, yield_shift if _yield > 0.0 else 0.0, 1.5 * delta)
	if _yield > 0.0:
		# Roll on slowly until the lane is free, then wait.
		var shifted := (global_position - route.get_point(offset)).dot(_get_right(offset))
		wanted = 0.0 if shifted > yield_shift - 0.25 else minf(wanted, 4.0)
	if free < 0.3:
		wanted = 0.0
	# Brake as hard as needed to stop in time.
	var braking := clampf(speed * speed / maxf(2.0 * free, 0.1), SOFT_BRAKING * 1.5, HARD_BRAKING)
	speed = move_toward(speed, wanted, (ACCELERATION if wanted > speed else braking) * delta)
	var sideways := move_toward(linear_velocity.dot(global_basis.x), 0.0, GRIP * delta)
	linear_velocity = forward * speed + global_basis.x * sideways

	# Steer along a circle that leads to a point further ahead on the route.
	var goal := offset + 2.5 + speed * 0.35
	var target := to_local(route.get_point(goal) + _get_right(goal) * _side)
	var angle := atan2(target.x, target.z)
	var bend := 2.0 * (sin(angle) if absf(angle) < PI / 2.0 else signf(angle)) / maxf(Vector2(target.x, target.z).length(), 2.5)
	angular_velocity.y = move_toward(angular_velocity.y, speed * bend, 10.0 * delta)


## Distance up to which the own lane is free of other vehicles.
func _look_ahead() -> float:
	var speed := linear_velocity.length()
	var reach := half_length + GAP + 3.0 + speed * 0.5 + speed * speed / (2.0 * SOFT_BRAKING)
	var obstacles: PackedVector2Array = []
	for other: Node3D in get_tree().get_nodes_in_group(GROUP) + get_tree().get_nodes_in_group(&"player"):
		if other == self or other.global_position.distance_to(global_position) > reach + 6.0:
			continue
		# Front, middle and back of the other vehicle, and where it is going.
		var velocity: Vector3 = other.linear_velocity * 0.4
		for shift: float in [-1.8, 0.0, 1.8]:
			var place := other.global_position + other.global_basis.z * shift
			obstacles.append(Vector2(place.x, place.z))
			if other is not TrafficCar:
				obstacles.append(Vector2(place.x + velocity.x, place.z + velocity.z))
	if obstacles.is_empty():
		return INF
	var ahead := half_length
	while ahead < reach:
		var point := route.get_point(offset + ahead) + _get_right(offset + ahead) * _side
		for obstacle in obstacles:
			if obstacle.distance_squared_to(Vector2(point.x, point.z)) < STRIP * STRIP:
				return ahead - half_length - GAP + 1.0
		ahead += 1.0
	return INF


func _get_right(at: float) -> Vector3:
	return route.get_direction(at).cross(Vector3.UP)


## Whether a vehicle with a siren is coming along this road, from either side.
func _must_yield() -> bool:
	# Never stop in a junction or right in front of it; drive through first.
	if _entered:
		return false
	if _yield <= 0.0 and _crossing and fposmod(_crossing.enter - offset, route.length) < half_length + 9.0:
		return false
	for player: Node3D in get_tree().get_nodes_in_group(&"player"):
		var car := player as Car
		if car == null or not car.has_right_of_way() or car.linear_velocity.length() < 2.0:
			continue
		if car.global_position.distance_to(global_position) > yield_distance:
			continue
		# Look for it along the route, so that it also works in bends.
		var nearest := INF
		var found := 0.0
		for i in range(-int(yield_distance / 3.0), int(yield_distance / 3.0) + 1):
			var distance := route.get_point(offset + i * 3.0).distance_to(car.global_position)
			if distance < nearest:
				nearest = distance
				found = i * 3.0
		var along := car.linear_velocity.normalized().dot(route.get_direction(offset + found))
		if nearest < 9.0 and absf(along) > 0.7 and (found * along < 0.0 or absf(found) < 8.0):
			return true
	return false


## Distance to the next stop line, or INF if the car may pass.
func _get_distance_to_stop(speed: float) -> float:
	if _crossing == null:
		_find_next_crossing()
		if _crossing == null:
			return INF
	var inside := fposmod(offset - _crossing.enter, route.length)
	if _entered:
		if inside > _crossing.length + half_length and inside < route.length * 0.5:
			_leave_junction()
		return INF
	var distance := fposmod(_crossing.enter - offset, route.length) - half_length
	if distance > route.length * 0.5:
		distance = 0.0
	if _yield > 0.0:
		_crossing.junction.leave(self)
		return distance
	var needed := speed * speed / (2.0 * SOFT_BRAKING)
	if distance > needed + 6.0:
		return distance
	var light := _crossing.junction.get_signal(_crossing.direction)
	# On yellow only stop if that is still possible.
	var too_late := light == TrafficLight.Phase.YELLOW and distance < speed * speed / (2.0 * 4.0)
	if light == TrafficLight.Phase.GREEN or too_late:
		if not _is_player_in_way() and _crossing.junction.try_enter(self, _crossing.way):
			if distance < 1.0:
				_entered = true
			return INF
	_crossing.junction.leave(self)
	return distance


func _is_player_in_way() -> bool:
	for player: Node3D in get_tree().get_nodes_in_group(&"player"):
		var from := Vector2(player.global_position.x, player.global_position.z)
		# Cars that wait are no reason to wait; _look_ahead sees them if needed.
		var way := Vector2(player.linear_velocity.x, player.linear_velocity.z) * 1.5
		if way.length() < 2.0 or from.distance_to(_crossing.way[0]) > 40.0:
			continue
		var heading := Vector2(_crossing.direction.x, _crossing.direction.z)
		if way.normalized().dot(heading) > 0.8 and (_crossing.way[0] - from).dot(heading) > 0.0:
			continue # it is behind this car
		for point in _crossing.way:
			if Geometry2D.get_closest_point_to_segment(point, from, from + way).distance_to(point) < Junction.CLEARANCE:
				return true
	return false


func _find_next_crossing() -> void:
	var nearest := INF
	_entered = false
	for crossing in route.crossings:
		var distance := fposmod(crossing.enter - offset, route.length)
		if distance < nearest:
			nearest = distance
			_crossing = crossing


func _leave_junction() -> void:
	if _crossing and is_instance_valid(_crossing.junction):
		_crossing.junction.leave(self)
	_crossing = null
	_entered = false


func _check_stuck(delta: float) -> void:
	var astray := global_position.distance_to(route.get_point(offset)) > 4.0
	# Waiting at a red light is normal, so only count when off the route, pushing
	# against something or in the middle of a junction.
	var blocked := linear_velocity.length() < 0.5 and (_entered or _free_distance == INF and _get_distance_to_stop(0.0) == INF)
	if not astray and not blocked or _yield > 0.0:
		_stuck = 0.0
		return
	_stuck += delta
	if _stuck < stuck_time or fmod(_stuck, 1.0) > delta:
		return
	for player: Node3D in get_tree().get_nodes_in_group(&"player"):
		if player.global_position.distance_to(global_position) < rescue_distance:
			return
	for i in 20:
		var candidate := offset + i * 5.0
		if route.is_free(candidate, TrafficRoute.START_GAP, self):
			put_on_route(candidate)
			return


func _show_model() -> void:
	var body := model.instantiate() as Node3D
	body.scale = MODEL_SCALE
	add_child(body)
	var bounds := AABB()
	for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		var box := body.transform * mesh.transform * mesh.get_aabb()
		bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
		if mesh.name.begins_with("wheel"):
			_wheels.append(mesh)
	# The box stays clear of the ground and of kerbs.
	var box_shape := BoxShape3D.new()
	var height := bounds.end.y * 0.85 - 0.3
	box_shape.size = Vector3(bounds.size.x - 0.1, height, bounds.size.z - 0.1)
	_shape.shape = box_shape
	_shape.position = Vector3(0.0, 0.3 + height / 2.0, bounds.get_center().z)
	half_length = bounds.size.z / 2.0


func _turn_wheels(delta: float) -> void:
	var speed := linear_velocity.dot(global_basis.z)
	_spin = fmod(_spin + speed / (0.3 * MODEL_SCALE.y) * delta, TAU)
	var steer := clampf(atan(2.4 * angular_velocity.y / maxf(speed, 1.0)), -0.6, 0.6)
	for wheel in _wheels:
		var turn := steer if wheel.position.z > 0.0 else 0.0
		wheel.rotation = Vector3(_spin, turn, 0.0)
