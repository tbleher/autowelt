class_name Car
extends VehicleBody3D
## Drivable car. The front of the car points along its local +Z axis.

const GRIP_RESERVE := 1.6
## How far from the wall a car comes back down after a vert air.
const VERT_AIR_GAP := 0.15

## Mass the brakes and the inertia in the scene are set up for.
const REFERENCE_MASS := 1200.0
## One button for both: off, blue lights, blue lights and siren, off again (touch
## controls). Added here, so that project.godot need not change.
const EMERGENCY_ACTION := &"emergency"

signal vehicle_changed(spec: CarSpec)
## The car was put back or set upright; the reason is for error reports.
signal rescued(reason: String)

## The vehicles in the order of the number keys. Each has its own handling.
@export var vehicles: Array[CarSpec] = []
## The vehicle at the start, counted from 0.
@export var selected := 0

@export_group("Common to all vehicles")
## Share of the engine force that is available in reverse.
@export_range(0.1, 1, 0.01) var reverse_force := 0.57
@export_range(5, 100, 5, "suffix:km/h") var top_reverse_speed_kmh := 35.0
@export_range(1, 200, 1) var handbrake_strength := 60.0
## Slight braking when no pedal is pressed.
@export_range(0, 20, 0.5) var rolling_resistance := 3.0

@export_group("Water")
## How strongly water brakes the car once it is about 1 m deep.
@export_range(0, 10, 0.1) var water_drag := 2.2
## Deeper than this the car is rescued and put back on dry land.
@export_range(0.5, 5, 0.1, "suffix:m") var rescue_depth := 1.3
@export_range(0, 10, 0.1, "suffix:s") var rescue_delay := 1.2

@export_group("Vert air")
## How quickly the car stops turning in the air after leaving a vertical wall.
@export_range(0, 20, 0.5) var vert_air_damping := 6.0

@export_group("Reset")
## Falling below this height puts the car back at its starting point.
@export var fall_height := -30.0
## The car is only put back to places that are not steeper than this.
@export_range(5, 45, 1, "suffix:°") var max_rescue_slope := 18.0

## Drives instead of the player: a computer driver (see Race) or another device (see Together).
var driver: CarDriver
## Follows a car of another device, which alone decides about rescues.
var remote := false
## The pedals and the steering in this step, whoever works them; 1 is full left.
var throttle_input := 0.0
var brake_input := 0.0
var steer_input := 0.0
## Kept standing, such as before a race: the engine can be revved, but the car does not move.
var held := false

## Handling of the current vehicle.
var spec: CarSpec

## How hard the engine is pulling, from 0 to 1. Used by the engine sound.
var engine_load := 0.0

## How hard the foot brake is pressed, from 0 to 1. Used by the tyre marks.
var braking := 0.0

## Whether a wheel is on a loop. The camera then turns with the car.
var on_loop := false

## Whether the handbrake is locking the rear wheels.
var handbrake_on := false

## Depth of the car's wheels below the water surface, set by the water.
var water_depth := 0.0
## Whether that water is muddy, which dirties the car instead of washing it.
var water_muddy := false

## Average grip of the wheels compared with dirt, set by WheelGrip.
var ground_grip := 1.0

var _trail := RescueTrail.new()
## Steers for small children; used while AutoSteer.enabled.
var _auto_steer := AutoSteer.new(self)
## Direction away from the wall the car took off from, or zero.
## The ramp a car flew up from, or null; its wall and the distance at take-off.
var _vert_air_ramp: SkateRamp
var _vert_air_distance := 0.0
var _vert_air_time := 0.0
## The ramp the wheels touched last, or null.
var _last_ramp: SkateRamp
## Makes it faster on built objects with a turbo.
var _turbo := Turbo.new(self)
var _sunk_time := 0.0
var _driven_wheels := 2

@onready var _base_inertia := inertia
@onready var _front_wheels: Array[VehicleWheel3D] = [$WheelFrontLeft, $WheelFrontRight]
@onready var _rear_wheels: Array[VehicleWheel3D] = [$WheelRearLeft, $WheelRearRight]
@onready var _suspension_force: float = $WheelFrontLeft.suspension_max_force
@onready var _base_stiffness: float = $WheelFrontLeft.suspension_stiffness
@onready var _rest_length: float = $WheelFrontLeft.wheel_rest_length
@onready var _model: CarModel = $Model
@onready var _siren: Siren = $Siren
@onready var _blue_lights: BlueLights = $Model/BlueLights
@onready var _ground: WheelGround = $WheelGround
@onready var _tire_marks: TireMarks = $TireMarks
@onready var _dust: WheelDust = $WheelDust
@onready var _landing_marks: LandingMarks = $LandingMarks
@onready var _wheelbase: float = absf($WheelFrontLeft.position.z - $WheelRearLeft.position.z)


func _ready() -> void:
	if not InputMap.has_action(EMERGENCY_ACTION):
		InputMap.add_action(EMERGENCY_ACTION)
	_trail.clear(global_transform)
	_trail.is_free = _is_free_of_objects
	select_vehicle(selected)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(EMERGENCY_ACTION):
		_next_emergency_state()
	elif event.is_action_pressed("next_car"):
		select_vehicle(wrapi(selected + 1, 0, vehicles.size()))
	elif event.is_action_pressed("previous_car"):
		select_vehicle(wrapi(selected - 1, 0, vehicles.size()))
	elif event is InputEventKey and event.pressed and not event.echo:
		var index: int = event.physical_keycode - KEY_1
		if index >= 0 and index < vehicles.size() and index != selected:
			select_vehicle(index)


func _physics_process(delta: float) -> void:
	if global_position.y < fall_height and not remote:
		_place_at(_above_objects(_trail.start))
		rescued.emit("fell out of the world")
	elif driver == null and Input.is_action_just_pressed("reset_car"):
		free_from_trouble("by the player")

	if driver:
		driver.drive(delta)
	elif AutoSteer.enabled:
		_auto_steer.drive(delta, Input.get_axis("steer_right", "steer_left"),
				Input.get_action_strength("accelerate"), Input.get_action_strength("brake_reverse"))
	_update_water(delta)
	_update_suspension()
	_press_on_objects()
	# The other device decides how fast its car is.
	if not remote and not held:
		_turbo.drive(_front_wheels + _rear_wheels, delta)
	_update_vert_air(delta)
	_update_trail()
	_update_steering(delta)
	_update_pedals()


## Moves the car to its start in a new world, which is also where it returns to
## after falling off.
func enter_world(world: Node3D, start: Transform3D) -> void:
	_ground.find_terrain(world)
	_tire_marks.enter_world(world)
	_landing_marks.enter_world(world)
	_dust.enter_world(world)
	# The old water is gone and can no longer tell that the car has left it.
	water_depth = 0.0
	water_muddy = false
	held = false
	_sunk_time = 0.0
	_trail.clear(start)
	_place_at(start)


## Puts the car somewhere for a new attempt. Rescues go back to this place at last,
## and no longer to places from before.
func start_again_at(place: Transform3D) -> void:
	_trail.clear(place)
	_place_at(place)
	rescued.emit("new attempt")


## Puts the car somewhere without changing where rescues lead.
func put_at(place: Transform3D) -> void:
	_place_at(place)


## Switches to another vehicle, even while driving.
func select_vehicle(index: int) -> void:
	if index < 0 or index >= vehicles.size():
		push_warning("There is no vehicle number %d" % index)
		return
	selected = index
	spec = vehicles[index]
	mass = spec.mass
	var weight := mass / REFERENCE_MASS
	inertia = _base_inertia * weight
	for wheel in _front_wheels:
		wheel.use_as_traction = spec.all_wheel_drive
		# Godot only updates driven wheels; the others would keep their old force.
		wheel.engine_force = 0.0
	for wheel: VehicleWheel3D in _front_wheels + _rear_wheels:
		# Soft springs sag more; longer ones keep every vehicle at the same height.
		var sag_change := 4.9 / spec.suspension_stiffness - 4.9 / _base_stiffness
		wheel.wheel_rest_length = _rest_length + sag_change
		wheel.suspension_stiffness = spec.suspension_stiffness
		wheel.suspension_max_force = _suspension_force * weight
	_driven_wheels = 4 if spec.all_wheel_drive else 2
	_model.show_model(spec.model, spec.body_lean)
	_siren.set_siren(spec.siren)
	vehicle_changed.emit(spec)


## Signed speed along the car's nose in m/s; negative when reversing.
func get_forward_speed() -> float:
	return linear_velocity.dot(global_basis.z)


func get_speed_kmh() -> float:
	return absf(get_forward_speed()) * 3.6


## -1 for a vehicle without blue lights; 0 off, 1 blue lights, 2 blue lights and siren.
func get_emergency_state() -> int:
	if not _blue_lights.has_lamps():
		return -1
	if _siren.active:
		return 2
	return 1 if _blue_lights.active else 0


## Sets what get_emergency_state() tells, as far as the vehicle can.
func set_emergency_state(state: int) -> void:
	_blue_lights.active = state > 0
	_siren.active = state == 2 and _siren.stream != null


func _next_emergency_state() -> void:
	match get_emergency_state():
		0:
			_blue_lights.active = true
		1:
			if _siren.stream:
				_siren.active = true
			else:
				_blue_lights.active = false
		2:
			# The siren follows the lights.
			_siren.active = false
			_blue_lights.active = false


## With blue lights and siren, other traffic has to make way.
func has_right_of_way() -> bool:
	return _siren.active


## Whether it stands on something that carries it along, such as a ferry.
func is_on_moving_ground() -> bool:
	return _ground.wheels.any(func(wheel: WheelGround.WheelInfo) -> bool:
		return wheel.touching and wheel.body != null and wheel.body.moving)


func get_wheelbase() -> float:
	return _wheelbase


## How far the wheels may turn at the current speed, in radians.
func get_max_steering() -> float:
	# Cornering force is speed² / turn radius, and radius is wheelbase / tan(angle).
	var speed := maxf(absf(get_forward_speed()), 1.0)
	# With more grip the wheels may turn further. With less they keep their angle
	# and slide, so that slippery ground can be felt.
	var cornering := spec.max_cornering * maxf(ground_grip, 1.0)
	var grip_angle := atan(_wheelbase * cornering * 9.8 / (speed * speed))
	return minf(deg_to_rad(spec.steer_angle_slow), grip_angle)


func _update_steering(delta: float) -> void:
	# Positive steering turns left.
	var stick := Input.get_axis("steer_right", "steer_left")
	if driver:
		stick = driver.steer
	elif AutoSteer.enabled:
		stick = _auto_steer.steer
	steer_input = stick
	var target := stick * get_max_steering()
	steering = move_toward(steering, target, deg_to_rad(spec.steer_speed) * delta)


func _update_pedals() -> void:
	var throttle := Input.get_action_strength("accelerate")
	var reverse := Input.get_action_strength("brake_reverse")
	if driver:
		throttle = driver.throttle
		reverse = driver.brake
	elif AutoSteer.enabled:
		throttle = _auto_steer.throttle
		reverse = _auto_steer.brake
	throttle_input = throttle
	brake_input = reverse
	var speed := get_forward_speed()
	var force := 0.0
	var brake_force := 0.0
	braking = 0.0
	engine_load = 0.0
	if held:
		engine_load = throttle
		engine_force = 0.0
		handbrake_on = false
		brake = spec.brake_strength * mass / REFERENCE_MASS
		return

	# Each pedal brakes first if the car is still rolling the other way.
	if throttle > 0.0:
		if speed < -1.0:
			braking = throttle
			brake_force = throttle * spec.brake_strength
		else:
			engine_load = throttle
			force = throttle * spec.engine_force * _power_left(speed, spec.top_speed_kmh)
	elif reverse > 0.0:
		if speed > 1.0:
			braking = reverse
			brake_force = reverse * spec.brake_strength
		else:
			engine_load = reverse
			force = -reverse * spec.engine_force * reverse_force * _power_left(-speed, top_reverse_speed_kmh)
	else:
		brake_force = rolling_resistance

	# Godot ignores grip when driving or braking in a straight line, so limit the
	# forces here. On dirt the tyres could take GRIP_RESERVE times as much.
	var traction := minf(ground_grip * GRIP_RESERVE, 1.0)
	force *= traction
	# Brakes bite harder where the tyres can take it, such as on asphalt.
	var bite := traction * maxf(ground_grip, 1.0)

	# Godot applies engine_force to every driven wheel separately.
	engine_force = force / _driven_wheels
	# Heavier vehicles need stronger brakes for the same effect.
	var weight := mass / REFERENCE_MASS
	brake = brake_force * bite * weight
	handbrake_on = driver.handbrake if driver else Input.is_action_pressed("handbrake")
	if handbrake_on:
		engine_force = 0.0
		engine_load = 0.0
		for wheel in _rear_wheels:
			wheel.brake = handbrake_strength * weight


## Some ground, such as loops and pipes, makes the springs stronger.
func _update_suspension() -> void:
	on_loop = false
	# Remember the ramp the wheels were last on, for the vert air.
	var any_ground := false
	var ramp: SkateRamp = null
	var weight := mass / REFERENCE_MASS
	for wheel: VehicleWheel3D in _front_wheels + _rear_wheels:
		var contact := wheel.get_contact_body() if wheel.is_in_contact() else null
		var body := contact as GroundBody if is_instance_valid(contact) else null
		var boost := body.suspension_boost if body else 1.0
		if wheel.is_in_contact():
			any_ground = true
			if body is SkateRamp:
				ramp = body
		if body is Loop:
			on_loop = true
		wheel.suspension_stiffness = spec.suspension_stiffness * boost
		wheel.suspension_max_force = _suspension_force * weight * boost
	if any_ground:
		_last_ramp = ramp


## Keeps a car that flies up out of a pipe pointing straight up, so that it falls
## back onto the wall. Without wheels touching the ground nothing else helps.
func _update_vert_air(delta: float) -> void:
	var touching := (_front_wheels + _rear_wheels).any(func(w: VehicleWheel3D) -> bool: return w.is_in_contact())
	if touching:
		_vert_air_ramp = null
		_vert_air_time = 0.0
		return
	if _vert_air_ramp == null:
		# Only just after leaving a ramp's vertical wall, nose up and climbing.
		var ramp := _last_ramp
		_last_ramp = null
		if ramp == null or not ramp.catch_vert_air or global_basis.z.y < 0.85 or linear_velocity.y < 2.0:
			return
		var wall: Array = ramp.wall_at(global_position)
		if wall[0] == Vector3.ZERO:
			return
		_vert_air_ramp = ramp
		_vert_air_distance = wall[1]
	_vert_air_time += delta
	if _vert_air_time > 5.0:
		return
	var keep := exp(-vert_air_damping * delta)
	angular_velocity *= keep
	# Come back down onto the wall, wheels first, a few centimetres off it.
	var wall: Array = _vert_air_ramp.wall_at(global_position)
	var normal: Vector3 = wall[0]
	var away := linear_velocity.dot(normal)
	var wanted := clampf((_vert_air_distance + VERT_AIR_GAP - wall[1]) * 2.0, -1.0, 1.0)
	linear_velocity += normal * (wanted - away) * (1.0 - keep)


## Godot's wheels push only the car up, never down on what they stand on. So that a
## plank or a seesaw reacts to a car on it, each wheel presses on a movable built object
## below it with its share of the weight.
func _press_on_objects() -> void:
	for wheel: VehicleWheel3D in _front_wheels + _rear_wheels:
		if not wheel.is_in_contact():
			continue
		var contact := wheel.get_contact_body()
		var object := contact as BuiltObject if is_instance_valid(contact) else null
		if object == null or object.freeze or not object.is_inside_tree():
			continue
		var normal := wheel.get_contact_normal()
		var point := wheel.get_contact_point()
		# A force alone does not wake a resting body.
		object.sleeping = false
		object.apply_force(-normal * mass * 9.8 / 4.0, point - object.global_position)


func _update_water(delta: float) -> void:
	if water_depth > 0.0:
		var immersed := clampf(water_depth, 0.0, 1.0)
		apply_central_force(-linear_velocity * mass * water_drag * immersed)
		_sunk_time = _sunk_time + delta if water_depth > rescue_depth else 0.0
		if _sunk_time > rescue_delay and not remote:
			_rescue()
			rescued.emit("deep water")
		return
	_sunk_time = 0.0


func _update_trail() -> void:
	var wheels := _front_wheels + _rear_wheels
	var wheels_down := wheels.all(func(w: VehicleWheel3D) -> bool: return w.is_in_contact())
	# A place on a built object that can move, or on a ferry, is wrong once it has moved.
	var on_movable := wheels.any(func(w: VehicleWheel3D) -> bool:
		var body := w.get_contact_body() if w.is_in_contact() else null
		if not is_instance_valid(body):
			return false
		return body is BuiltObject and not (body as BuiltObject).freeze or body is GroundBody and (body as GroundBody).moving)
	wheels_down = wheels_down and not on_movable
	# A car that moves forwards is not stuck, so the place must be a good one.
	if wheels_down and water_depth <= 0.0 and get_forward_speed() > 2.0 and _is_flat(global_basis.y):
		_trail.remember(global_transform)


## Puts the car back to a place where it drove well.
func _rescue() -> void:
	_sunk_time = 0.0
	_place_at(_above_objects(_trail.rescue(global_position)).translated(Vector3.UP * 0.5))


## Set upright where it lies on flat ground, else put back.
func free_from_trouble(reason: String) -> void:
	if _is_tipped_over_on_good_ground():
		_set_upright()
		rescued.emit("set upright, " + reason)
	else:
		_rescue()
		rescued.emit(reason)


## For things in a level that no car may touch, such as lava.
func rescue_from(reason: String) -> void:
	if remote:
		return
	_rescue()
	rescued.emit(reason)


## Whether no built object stands where the car would be put.
func _is_free_of_objects(place: Transform3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.0, 2.3, 6.5)  # room for the biggest vehicle
	query.shape = box
	query.transform = Transform3D(place.basis, place.origin + place.basis.y * 0.85)
	query.collision_mask = BuiltObject.OBJECT_LAYER
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## The place, or on top of what was built there since: the start is the last way out.
func _above_objects(place: Transform3D) -> Transform3D:
	if _is_free_of_objects(place):
		return place
	var from := place.origin + Vector3.UP * 100.0
	var query := PhysicsRayQueryParameters3D.create(from, place.origin, BuiltObject.OBJECT_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		place.origin.y = hit.position.y + 1.0
	return place


func _is_flat(up: Vector3) -> bool:
	return up.y > cos(deg_to_rad(max_rescue_slope))


func _is_tipped_over_on_good_ground() -> bool:
	if global_basis.y.y > 0.7 or water_depth > 0.0:
		return false
	var from := global_position + Vector3.UP
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 4.0, 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and _is_flat(hit.normal)


func _power_left(speed: float, limit_kmh: float) -> float:
	var ratio := clampf(speed * 3.6 / limit_kmh, 0.0, 1.0)
	return 1.0 - ratio * ratio


## Puts the car back on its wheels where it is, keeping its direction.
func _set_upright() -> void:
	var forward := global_basis.z
	forward.y = 0.0
	if forward.length() < 0.1:
		forward = _trail.start.basis.z
	var upright := Basis.looking_at(forward, Vector3.UP, true)
	_place_at(Transform3D(upright, global_position + Vector3.UP))


func _place_at(new_transform: Transform3D) -> void:
	global_transform = new_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	steering = 0.0
	_auto_steer.reset()
	_turbo.reset()
	_vert_air_ramp = null
	_last_ramp = null
	_landing_marks.cancel_jump()
	reset_physics_interpolation()
