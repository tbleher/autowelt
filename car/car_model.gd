class_name CarModel
extends Node3D
## Shows one of several car models and switches between them with the number
## keys. All models share the same physics; only look and collision box differ.
## Works with Kenney's Car Kit, whose wheels are separate meshes.

const WHEELS := {
	"wheel-front-left": "WheelFrontLeft",
	"wheel-front-right": "WheelFrontRight",
	"wheel-back-left": "WheelRearLeft",
	"wheel-back-right": "WheelRearRight",
}

## The models in the order of the number keys.
@export var models: Array[PackedScene] = []
## The model shown at the start, counted from 0.
@export var selected := 0
@export var body_scale := Vector3(1.45, 1.4, 1.55)
## Matches the radius of the physics wheels.
@export_range(0.5, 3, 0.05) var wheel_scale := 1.4
## Height of the road surface above the car's origin at rest.
@export var ground_offset := 0.047

var _body: Node3D
# Wheel mesh -> physics wheel
var _wheels: Dictionary[Node3D, VehicleWheel3D] = {}

@onready var _car: Car = get_parent()
@onready var _blue_lights: BlueLights = $BlueLights
@onready var _body_shape: CollisionShape3D = $"../BodyShape"
@onready var _cabin_shape: CollisionShape3D = $"../CabinShape"


func _ready() -> void:
	show_model(selected)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("next_car"):
		show_model(wrapi(selected + 1, 0, models.size()))
	elif event.is_action_pressed("previous_car"):
		show_model(wrapi(selected - 1, 0, models.size()))
	elif event is InputEventKey and event.pressed and not event.echo:
		var index: int = event.physical_keycode - KEY_1
		if index >= 0 and index < models.size() and index != selected:
			show_model(index)


func _physics_process(_delta: float) -> void:
	_update_wheels()


func show_model(index: int) -> void:
	if index < 0 or index >= models.size():
		return
	selected = index
	if _body:
		_body.queue_free()
		remove_child(_body)
		for mesh in _wheels:
			mesh.queue_free()
		_wheels.clear()

	_body = models[index].instantiate()
	var axle_center := 0.0
	for mesh_name: String in WHEELS:
		var mesh := _body.find_child(mesh_name, true, false) as Node3D
		if mesh == null:
			push_warning("Car model has no wheel named " + mesh_name)
			continue
		axle_center += mesh.position.z / WHEELS.size()
		_wheels[mesh] = _car.get_node(WHEELS[mesh_name])
	# Centre the axles on the physics wheels.
	_body.scale = body_scale
	_body.position = Vector3(0.0, ground_offset, -axle_center * body_scale.z)
	_fit_collision(_get_bounds())
	for mesh in _wheels:
		var place := _body.transform * mesh.position
		mesh.owner = null
		mesh.get_parent().remove_child(mesh)
		add_child(mesh)
		mesh.position = place
	add_child(_body)
	_blue_lights.attach(_body)
	_update_wheels()
	for mesh in _wheels:
		mesh.reset_physics_interpolation()


## The meshes copy height, steering and spin from the physics wheels but keep
## the axle positions of the model, so that they stay inside the wheel arches.
func _update_wheels() -> void:
	for mesh in _wheels:
		var wheel := _wheels[mesh]
		var place := Vector3(mesh.position.x, wheel.position.y, mesh.position.z)
		mesh.transform = Transform3D(wheel.basis.orthonormalized().scaled_local(Vector3.ONE * wheel_scale), place)


func _get_bounds() -> AABB:
	var bounds := AABB()
	for mesh: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		var box := _body.transform * mesh.transform * mesh.get_aabb()
		bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	return bounds


## Two boxes: a low one for the body, clear of the ground, and one for the cabin.
func _fit_collision(bounds: AABB) -> void:
	var middle := bounds.get_center().z
	var body := _body_shape.shape as BoxShape3D
	body.size = Vector3(bounds.size.x - 0.085, 0.5, bounds.size.z - 0.22)
	_body_shape.position = Vector3(0.0, 0.6, middle)
	var cabin := _cabin_shape.shape as BoxShape3D
	var cabin_height := maxf(bounds.end.y - 0.24 - 0.85, 0.1)
	cabin.size = Vector3(bounds.size.x - 0.385, cabin_height, bounds.size.z * 0.45)
	_cabin_shape.position = Vector3(0.0, 0.85 + cabin_height / 2.0, middle - 0.3)
