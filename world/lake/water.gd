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

## A muddy puddle dirties cars like mud instead of washing them.
@export var muddy := false

@export_group("Look")
## Lakes are clear near the shore; a muddy puddle is brown and hides its ground at once.
@export var shallow_color := Color(0.16, 0.42, 0.42):
	set(value):
		shallow_color = value
		if is_node_ready():
			_update_look()
@export var deep_color := Color(0.02, 0.11, 0.17):
	set(value):
		deep_color = value
		if is_node_ready():
			_update_look()
## Depth at which the ground is no longer visible.
@export_range(0.1, 10, 0.1, "suffix:m") var visible_depth := 2.6:
	set(value):
		visible_depth = value
		if is_node_ready():
			_update_look()
@export_range(0, 1, 0.01) var wave_strength := 0.22:
	set(value):
		wave_strength = value
		if is_node_ready():
			_update_look()
## Low for a clear lake that mirrors the sky.
@export_range(0, 1, 0.01) var roughness := 0.08:
	set(value):
		roughness = value
		if is_node_ready():
			_update_look()

var _cars: Array[Car] = []


func _ready() -> void:
	add_to_group(GROUP)
	# Every lake needs its own copies, or resizing one would resize them all.
	$Surface.mesh = $Surface.mesh.duplicate()
	$Surface.mesh.material = $Surface.mesh.material.duplicate()
	$Volume.shape = $Volume.shape.duplicate()
	_update_size()
	_update_look()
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
		car.water_muddy = muddy


func _update_size() -> void:
	($Surface.mesh as PlaneMesh).size = size
	($Volume.shape as BoxShape3D).size = Vector3(size.x, VOLUME_DEPTH, size.y)
	$Volume.position.y = -VOLUME_DEPTH / 2.0


func _update_look() -> void:
	var material := ($Surface.mesh as PlaneMesh).material as ShaderMaterial
	material.set_shader_parameter(&"shallow_color", shallow_color)
	material.set_shader_parameter(&"deep_color", deep_color)
	material.set_shader_parameter(&"visible_depth", visible_depth)
	material.set_shader_parameter(&"wave_strength", wave_strength)
	material.set_shader_parameter(&"roughness", roughness)


func _on_body_entered(body: Node3D) -> void:
	if body is Car:
		_cars.append(body)


func _on_body_exited(body: Node3D) -> void:
	if body is Car:
		_cars.erase(body)
		body.water_depth = 0.0
		body.water_muddy = false
