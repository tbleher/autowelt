class_name Water
extends Area3D
## A water surface at the height of this node. Tells cars how deep they are in.

var _cars: Array[Car] = []


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	# Run before the car, which slows down according to the depth.
	process_physics_priority = -2


func _physics_process(_delta: float) -> void:
	for car in _cars:
		car.water_depth = maxf(global_position.y - car.global_position.y, 0.0)


func _on_body_entered(body: Node3D) -> void:
	if body is Car:
		_cars.append(body)


func _on_body_exited(body: Node3D) -> void:
	if body is Car:
		_cars.erase(body)
		body.water_depth = 0.0
