@tool
class_name Water
extends Area3D
## A water surface at the height of this node. Tells cars how deep they are in.
## Runs in the editor too, so that a new size is visible immediately.

const GROUP := &"water"
## Reaches this far below the surface.
const VOLUME_DEPTH := 10.0

## Width and length of the water. The ground hides whatever lies outside the
## shore. Use this instead of scaling the node.
@export_custom(PROPERTY_HINT_RANGE, "5,1000,1,or_greater,suffix:m") var size := Vector2(150, 130):
	set(value):
		size = value.max(Vector2.ONE)
		if is_node_ready():
			_update_size()

var _cars: Array[Car] = []


func _ready() -> void:
	add_to_group(GROUP)
	# Every lake needs its own copies, or resizing one would resize them all.
	$Surface.mesh = $Surface.mesh.duplicate()
	$Volume.shape = $Volume.shape.duplicate()
	_update_size()
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	# Run before the car, which slows down according to the depth.
	process_physics_priority = -2


func _physics_process(_delta: float) -> void:
	for car in _cars:
		car.water_depth = maxf(global_position.y - car.global_position.y, 0.0)


func _update_size() -> void:
	($Surface.mesh as PlaneMesh).size = size
	($Volume.shape as BoxShape3D).size = Vector3(size.x, VOLUME_DEPTH, size.y)
	$Volume.position.y = -VOLUME_DEPTH / 2.0


func _on_body_entered(body: Node3D) -> void:
	if body is Car:
		_cars.append(body)


func _on_body_exited(body: Node3D) -> void:
	if body is Car:
		_cars.erase(body)
		body.water_depth = 0.0
