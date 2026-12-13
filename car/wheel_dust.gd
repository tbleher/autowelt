class_name WheelDust
extends Node3D
## Dust behind the rear wheels on dirt, sand and gravel, thicker when fast or sliding.

## Speeds between which the rolling dust builds up.
@export_range(0, 100, 5, "suffix:km/h") var start_speed_kmh := 10.0
@export_range(10, 200, 5, "suffix:km/h") var full_speed_kmh := 65.0
## Amount of dust at full speed without sliding.
@export_range(0, 1, 0.05) var rolling_amount := 0.6
## Amount of dust when sliding on other ground; rolling there makes none.
@export_range(0, 1, 0.05) var other_slide_amount := 0.2

var _emitters := {}

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"


func _ready() -> void:
	_emitters = {
		$"../WheelRearLeft": $Left,
		$"../WheelRearRight": $Right,
	}


func _physics_process(_delta: float) -> void:
	var speed := _car.linear_velocity.length() * 3.6
	var pace := smoothstep(start_speed_kmh, full_speed_kmh, speed)
	for wheel in _ground.wheels:
		var emitter: GPUParticles3D = _emitters.get(wheel.node)
		if emitter == null:
			continue
		var amount := 0.0
		if wheel.touching:
			emitter.global_position = wheel.contact_point + Vector3.UP * 0.15
			if wheel.dusty:
				amount = maxf(pace * rolling_amount, wheel.slide)
			else:
				amount = wheel.slide * other_slide_amount
			if wheel.water_depth > 0.0:
				amount = 0.0
		emitter.amount_ratio = clampf(amount, 0.0, 1.0)
		emitter.emitting = amount > 0.02
