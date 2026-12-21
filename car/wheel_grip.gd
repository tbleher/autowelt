class_name WheelGrip
extends Node
## Gives each wheel the grip of the ground below it and slows the car on soft
## ground. Dirt is the reference: there the wheels keep their own settings.
## Each vehicle adds its own tyre grip and copes differently with loose ground.

const MIN_GRIP := 0.15

## Grip compared with dirt. Ground that is not listed counts as 1.
@export var grip: Dictionary[WheelGround.Ground, float] = {
	WheelGround.Ground.GRASS: 0.9,
	WheelGround.Ground.SAND: 0.6,
	WheelGround.Ground.GRAVEL: 0.7,
	WheelGround.Ground.MUD: 0.4,
	WheelGround.Ground.FOREST: 0.75,
	WheelGround.Ground.SNOW: 0.32,
	WheelGround.Ground.COBBLESTONE: 1.1,
	WheelGround.Ground.ASPHALT: 1.25,
}
## Grip of ice compared with dirt. The same for every vehicle: tyres for loose
## ground do not help there.
@export_range(0.02, 1, 0.01) var ice_grip := 0.16
## How strongly ice slows the car, for each m/s of speed. It sets how fast a long
## slide gets: where the slope pulls with 2.5 m/s², 0.04 ends at 62 m/s.
@export_range(0, 1, 0.01, "suffix:1/s") var ice_drag := 0.04
## On ice the nose turns towards the way the car slides, like a car whose front is heavier.
## Weak in a small slide, strongest when the car slides backwards: a spin is costly, but
## does not end in a long ride backwards. Angular acceleration at 180 degrees.
@export_range(0, 10, 0.1, "suffix:rad/s²") var ice_straighten := 4.0
## How strongly the ground slows the car, in m/s². Not listed means 0.
@export var drag: Dictionary[WheelGround.Ground, float] = {
	WheelGround.Ground.GRASS: 0.3,
	WheelGround.Ground.SAND: 1.5,
	WheelGround.Ground.GRAVEL: 0.5,
	WheelGround.Ground.MUD: 1.5,
	WheelGround.Ground.FOREST: 0.4,
	WheelGround.Ground.SNOW: 0.4,
}

var _base_friction: Array[float] = []

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"


func _physics_process(_delta: float) -> void:
	if _base_friction.is_empty():
		for wheel in _ground.wheels:
			_base_friction.append(wheel.node.wheel_friction_slip)

	var total_drag := 0.0
	var run_off := 0.0
	var ice := 0.0
	var ice_share := 0.0
	var speed_kmh := _car.linear_velocity.length() * 3.6
	var grip_sum := 0.0
	for i in _ground.wheels.size():
		var wheel := _ground.wheels[i]
		var wheel_grip: float = grip.get(wheel.ground, 1.0)
		if wheel_grip < 1.0:
			wheel_grip = maxf(1.0 - (1.0 - wheel_grip) * _car.spec.loose_ground_loss, MIN_GRIP)
		var on_ice := wheel.ground == WheelGround.Ground.ICE
		if on_ice:
			wheel_grip = ice_grip
		wheel.node.wheel_friction_slip = _base_friction[i] * _car.spec.grip * wheel_grip
		if wheel.touching:
			total_drag += drag.get(wheel.ground, 0.0) / _ground.wheels.size()
			if on_ice:
				ice += ice_drag / _ground.wheels.size()
				ice_share += 1.0 / _ground.wheels.size()
		if wheel.body:
			run_off += wheel.body.slowing * maxf(speed_kmh - wheel.body.slow_above, 0.0) / _ground.wheels.size()
		grip_sum += wheel_grip
	total_drag *= _car.spec.loose_ground_loss
	_car.ground_grip = grip_sum / _ground.wheels.size()

	# Fades out near standstill, so that it only slows and never pushes.
	var velocity := _car.linear_velocity
	_car.apply_central_force(-velocity.limit_length(2.0) / 2.0 * total_drag * _car.mass)
	_car.apply_central_force(-velocity * ice * _car.mass)
	if ice_share > 0.0 and ice_straighten > 0.0:
		_straighten(ice_share)
	# Run-off areas of race tracks (GroundBody.slowing): the same for every
	# vehicle, as a rule of the track rather than a property of the ground.
	if run_off > 0.0:
		_car.apply_central_force(-velocity.normalized() * run_off * _car.mass)


## Turns the nose towards the way the car slides (see `ice_straighten`).
func _straighten(share: float) -> void:
	var up := _car.global_basis.y
	var velocity := _car.linear_velocity
	velocity -= up * velocity.dot(up)
	var speed := velocity.length()
	if speed < 1.0:
		return
	var nose := _car.global_basis.z
	nose -= up * nose.dot(up)
	var slide := nose.signed_angle_to(velocity, up)
	# sin²(slide / 2): 0.07 at 30 degrees, 0.5 sideways, 1 backwards.
	var strength := ice_straighten * pow(sin(slide / 2.0), 2) * signf(slide) * share * clampf(speed / 5.0, 0.0, 1.0)
	_car.apply_torque(up * strength * _car.inertia.y)
