class_name Car
extends VehicleBody3D
## Drivable car. The front of the car points along its local +Z axis.

const GRIP_RESERVE := 1.6

@export_group("Engine")
## Total drive force in newtons, shared by the driven wheels.
@export_range(1000, 20000, 100) var max_engine_force := 7000.0
@export_range(1000, 20000, 100) var max_reverse_force := 4000.0
## Engine force fades to zero towards this speed.
@export_range(20, 300, 5, "suffix:km/h") var top_speed_kmh := 130.0
@export_range(5, 100, 5, "suffix:km/h") var top_reverse_speed_kmh := 35.0

@export_group("Brakes")
@export_range(1, 200, 1) var brake_strength := 40.0
@export_range(1, 200, 1) var handbrake_strength := 60.0
## Slight braking when no pedal is pressed.
@export_range(0, 20, 0.5) var rolling_resistance := 3.0

@export_group("Steering")
## Maximum steering angle when driving slowly.
@export_range(5, 50, 1, "suffix:°") var steer_angle_slow := 32.0
## Cornering force allowed at speed, in multiples of gravity. The steering angle
## shrinks with speed to stay within it. Higher turns tighter but may spin.
@export_range(0.3, 3.0, 0.05, "suffix:g") var max_cornering := 1.2
## How quickly the front wheels turn.
@export_range(10, 300, 5, "suffix:°/s") var steer_speed := 90.0

@export_group("Water")
## How strongly water brakes the car once it is about 1 m deep.
@export_range(0, 10, 0.1) var water_drag := 2.2
## Deeper than this the car is rescued and put back on dry land.
@export_range(0.5, 5, 0.1, "suffix:m") var rescue_depth := 1.3
@export_range(0, 10, 0.1, "suffix:s") var rescue_delay := 1.2

@export_group("Reset")
## Falling below this height puts the car back at its starting point.
@export var fall_height := -30.0

## How hard the engine is pulling, from 0 to 1. Used by the engine sound.
var engine_load := 0.0

## Depth of the car's wheels below the water surface, set by the water.
var water_depth := 0.0

## Average grip of the wheels compared with dirt, set by WheelGrip.
var ground_grip := 1.0

var _start_transform: Transform3D
var _dry_transform: Transform3D
var _newest_dry_transform: Transform3D
var _dry_time := 0.0
var _sunk_time := 0.0

@onready var _rear_wheels: Array[VehicleWheel3D] = [$WheelRearLeft, $WheelRearRight]
@onready var _wheelbase: float = absf($WheelFrontLeft.position.z - $WheelRearLeft.position.z)


func _ready() -> void:
	_start_transform = global_transform
	_dry_transform = global_transform
	_newest_dry_transform = global_transform


func _physics_process(delta: float) -> void:
	if global_position.y < fall_height:
		_place_at(_start_transform)
	elif Input.is_action_just_pressed("reset_car"):
		if water_depth > rescue_depth:
			_rescue()
		else:
			_set_upright()

	_update_water(delta)
	_update_steering(delta)
	_update_pedals()


## Signed speed along the car's nose in m/s; negative when reversing.
func get_forward_speed() -> float:
	return linear_velocity.dot(global_basis.z)


func get_speed_kmh() -> float:
	return absf(get_forward_speed()) * 3.6


func _update_steering(delta: float) -> void:
	# Cornering force is speed² / turn radius, and radius is wheelbase / tan(angle).
	var speed := maxf(absf(get_forward_speed()), 1.0)
	# With more grip the wheels may turn further. With less they keep their angle
	# and slide, so that slippery ground can be felt.
	var cornering := max_cornering * maxf(ground_grip, 1.0)
	var grip_angle := atan(_wheelbase * cornering * 9.8 / (speed * speed))
	var max_angle := minf(deg_to_rad(steer_angle_slow), grip_angle)
	# Positive steering turns left.
	var target := Input.get_axis("steer_right", "steer_left") * max_angle
	steering = move_toward(steering, target, deg_to_rad(steer_speed) * delta)


func _update_pedals() -> void:
	var throttle := Input.get_action_strength("accelerate")
	var reverse := Input.get_action_strength("brake_reverse")
	var speed := get_forward_speed()
	var force := 0.0
	var braking := 0.0
	engine_load = 0.0

	# Each pedal brakes first if the car is still rolling the other way.
	if throttle > 0.0:
		if speed < -1.0:
			braking = throttle * brake_strength
		else:
			engine_load = throttle
			force = throttle * max_engine_force * _power_left(speed, top_speed_kmh)
	elif reverse > 0.0:
		if speed > 1.0:
			braking = reverse * brake_strength
		else:
			engine_load = reverse
			force = -reverse * max_reverse_force * _power_left(-speed, top_reverse_speed_kmh)
	else:
		braking = rolling_resistance

	# Godot ignores grip when driving or braking in a straight line, so limit the
	# forces here. On dirt the tyres could take GRIP_RESERVE times as much.
	var traction := minf(ground_grip * GRIP_RESERVE, 1.0)
	force *= traction
	# Brakes bite harder where the tyres can take it, such as on asphalt.
	var bite := traction * maxf(ground_grip, 1.0)

	# Godot applies engine_force to every driven wheel separately.
	engine_force = force / _rear_wheels.size()
	brake = braking * bite
	if Input.is_action_pressed("handbrake"):
		engine_force = 0.0
		engine_load = 0.0
		for wheel in _rear_wheels:
			wheel.brake = handbrake_strength


func _update_water(delta: float) -> void:
	if water_depth > 0.0:
		_dry_time = 0.0
		var immersed := clampf(water_depth, 0.0, 1.0)
		apply_central_force(-linear_velocity * mass * water_drag * immersed)
		_sunk_time = _sunk_time + delta if water_depth > rescue_depth else 0.0
		if _sunk_time > rescue_delay:
			_rescue()
		return
	_sunk_time = 0.0
	# Remember a place from one to two seconds ago, safely away from the shore.
	var wheels_down := _rear_wheels.all(func(w: VehicleWheel3D) -> bool: return w.is_in_contact())
	if wheels_down and global_basis.y.y > 0.8:
		_dry_time += delta
		if _dry_time > 1.0:
			_dry_time = 0.0
			_dry_transform = _newest_dry_transform
			_newest_dry_transform = global_transform


func _rescue() -> void:
	_sunk_time = 0.0
	_newest_dry_transform = _dry_transform
	_place_at(_dry_transform.translated(Vector3.UP * 0.5))


func _power_left(speed: float, limit_kmh: float) -> float:
	var ratio := clampf(speed * 3.6 / limit_kmh, 0.0, 1.0)
	return 1.0 - ratio * ratio


## Puts the car back on its wheels where it is, keeping its direction.
func _set_upright() -> void:
	var forward := global_basis.z
	forward.y = 0.0
	if forward.length() < 0.1:
		forward = _start_transform.basis.z
	var upright := Basis.looking_at(forward, Vector3.UP, true)
	_place_at(Transform3D(upright, global_position + Vector3.UP))


func _place_at(new_transform: Transform3D) -> void:
	global_transform = new_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	steering = 0.0
	reset_physics_interpolation()
