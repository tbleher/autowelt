class_name WheelSplash
extends Node3D
## Water spray from the wheels, stronger the faster the car drives through.

## Speed at which the spray is strongest.
@export_range(5, 100, 5, "suffix:km/h") var full_speed_kmh := 35.0

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"


func _physics_process(_delta: float) -> void:
	var speed := _car.linear_velocity.length() * 3.6
	var amount := clampf(speed / full_speed_kmh, 0.0, 1.0)
	# One emitter per wheel, in the same order.
	for i in mini(get_child_count(), _ground.wheels.size()):
		var emitter := get_child(i) as GPUParticles3D
		var depth := _ground.wheels[i].water_depth
		emitter.emitting = depth > 0.03 and amount > 0.08
		if emitter.emitting:
			var hub := _ground.wheels[i].node.global_position
			emitter.global_position = Vector3(hub.x, _ground.wheels[i].water_height, hub.z)
			emitter.amount_ratio = amount
