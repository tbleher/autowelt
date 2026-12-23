class_name CarModel
extends Node3D
## Shows the model of the current vehicle and fits the collision boxes to it.
## Works with Kenney's Car Kit, whose wheels are separate meshes.

const WHEELS := {
	"wheel-front-left": "WheelFrontLeft",
	"wheel-front-right": "WheelFrontRight",
	"wheel-back-left": "WheelRearLeft",
	"wheel-back-right": "WheelRearRight",
}

@export var body_scale := Vector3(1.45, 1.4, 1.55)
## Matches the radius of the physics wheels.
@export_range(0.5, 3, 0.05) var wheel_scale := 1.4
## Height of the road surface above the car's origin at rest.
@export var ground_offset := 0.047

var _body: Node3D
var _upright: Transform3D
var _lean := 0.0
var _force := Vector2.ZERO
var _last_speed := 0.0
# Wheel mesh -> physics wheel
var _wheels: Dictionary[Node3D, VehicleWheel3D] = {}

@onready var _car: Car = get_parent()
@onready var _blue_lights: BlueLights = $BlueLights
@onready var _body_shape: CollisionShape3D = $"../BodyShape"
@onready var _cabin_shape: CollisionShape3D = $"../CabinShape"


func _physics_process(delta: float) -> void:
	_update_wheels()
	_update_lean(delta)


## lean is the tilt of the body in degrees per 1 g of force.
func show_model(scene: PackedScene, lean: float) -> void:
	_lean = lean
	_force = Vector2.ZERO
	_blue_lights.transform = Transform3D.IDENTITY
	if _body:
		_body.queue_free()
		remove_child(_body)
		for mesh in _wheels:
			mesh.queue_free()
		_wheels.clear()

	_body = scene.instantiate()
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
	_upright = _body.transform
	_fit_collision(_get_bounds())
	for mesh in _wheels:
		var place := _body.transform * mesh.position
		mesh.owner = null
		mesh.get_parent().remove_child(mesh)
		add_child(mesh)
		mesh.position = place
	add_child(_body)
	_blue_lights.attach(_body)
	var lights := CarLights.new()
	_body.add_child(lights)
	lights.attach(_body)
	_update_wheels()
	for mesh in _wheels:
		mesh.reset_physics_interpolation()


## The average colour of the vehicle's paint.
func get_paint() -> Color:
	var image := _get_palette()
	return _average(image, _field_area(image, _car.spec.paint_fields[0])) if image else Color.WHITE


## The same as the car looks now, repainted or not.
func get_shown_paint() -> Color:
	var mesh := _body.find_child("body", true, false) as MeshInstance3D
	var image := (mesh.get_active_material(0) as BaseMaterial3D).albedo_texture.get_image()
	if image.is_compressed():
		image.decompress()
	return _average(image, _field_area(image, _car.spec.paint_fields[0]))


## Gives the paint another colour, keeping its shades. The palette is copied for this car
## alone, so it costs one small texture and nothing more per frame.
func paint(color: Color) -> void:
	var image := _get_palette()
	if image == null:
		return
	for field in _car.spec.paint_fields:
		var area := _field_area(image, field)
		var usual := _average(image, area).get_luminance()
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var shade := image.get_pixel(x, y).get_luminance() / maxf(usual, 0.01)
				image.set_pixel(x, y, Color(color.r * shade, color.g * shade, color.b * shade).clamp())
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	var painted: Dictionary[Material, Material] = {}
	for mesh: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface) as BaseMaterial3D
			if material == null or material.albedo_texture == null:
				continue
			if not painted.has(material):
				painted[material] = material.duplicate()
				(painted[material] as BaseMaterial3D).albedo_texture = texture
			mesh.set_surface_override_material(surface, painted[material])


## A copy of the model's palette texture that can be changed, or null.
func _get_palette() -> Image:
	var mesh := _body.find_child("body", true, false) as MeshInstance3D
	var material := mesh.mesh.surface_get_material(0) as BaseMaterial3D if mesh else null
	var image := material.albedo_texture.get_image() if material and material.albedo_texture else null
	if image == null:
		return null
	image = image.duplicate() as Image
	if image.is_compressed():
		image.decompress()
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	return image


func _field_area(image: Image, field: Vector2i) -> Rect2i:
	var fields := Vector2i(BlueLights.PALETTE_FIELDS)
	return Rect2i(field * image.get_size() / fields, image.get_size() / fields)


func _average(image: Image, area: Rect2i) -> Color:
	var sum := Vector3.ZERO
	var count := 0
	for y in range(area.position.y, area.end.y, 4):
		for x in range(area.position.x, area.end.x, 4):
			var pixel := image.get_pixel(x, y)
			sum += Vector3(pixel.r, pixel.g, pixel.b)
			count += 1
	sum /= count
	return Color(sum.x, sum.y, sum.z)


## The meshes copy height, steering and spin from the physics wheels but keep
## the axle positions of the model, so that they stay inside the wheel arches.
func _update_wheels() -> void:
	for mesh in _wheels:
		var wheel := _wheels[mesh]
		var place := Vector3(mesh.position.x, wheel.position.y, mesh.position.z)
		mesh.transform = Transform3D(wheel.basis.orthonormalized().scaled_local(Vector3.ONE * wheel_scale), place)


## Floats in get_pose(): the body's tilt, then each wheel's height and turn.
const POSE_SIZE := 4 + 5 * 4


## The current look of the body and wheels, for ghost cars to replay.
func get_pose() -> PackedFloat32Array:
	var pose := PackedFloat32Array()
	var tilt := _body.basis.get_rotation_quaternion()
	pose.append_array([tilt.x, tilt.y, tilt.z, tilt.w])
	for mesh in _wheels:
		var turn := mesh.basis.get_rotation_quaternion()
		pose.append_array([mesh.position.y, turn.x, turn.y, turn.z, turn.w])
	return pose


## A copy of the visible model, without collision or lights: the body first,
## then the wheels in the order of get_pose().
func copy_model() -> Array[Node3D]:
	# The ghost shows no lights: they are left out while copying.
	var lights := _body.get_children().filter(func(child: Node) -> bool: return child is CarLights)
	for child: Node in lights:
		_body.remove_child(child)
	var body := _body.duplicate() as Node3D
	for child: Node in lights:
		_body.add_child(child)
	var parts: Array[Node3D] = [body]
	for mesh in _wheels:
		parts.append(mesh.duplicate() as Node3D)
	return parts


## Puts parts from copy_model() into a pose from get_pose(), or a blend of two.
func apply_pose(parts: Array[Node3D], from: PackedFloat32Array, to: PackedFloat32Array, weight: float) -> void:
	parts[0].transform = Transform3D(Basis(_quat(from, 0).slerp(_quat(to, 0), weight)).scaled_local(body_scale),
			_upright.origin)
	for i in parts.size() - 1:
		var at := 4 + i * 5
		var wheel := parts[i + 1]
		wheel.basis = Basis(_quat(from, at + 1).slerp(_quat(to, at + 1), weight)).scaled_local(Vector3.ONE * wheel_scale)
		wheel.position.y = lerpf(from[at], to[at], weight)


static func _quat(pose: PackedFloat32Array, at: int) -> Quaternion:
	return Quaternion(pose[at], pose[at + 1], pose[at + 2], pose[at + 3]).normalized()


## Tilts only the visible body, so that heavy vehicles look heavy without ever
## tipping over.
func _update_lean(delta: float) -> void:
	var speed := _car.get_forward_speed()
	var sideways := _car.angular_velocity.dot(_car.global_basis.y) * speed / 9.8
	var forward := (speed - _last_speed) / delta / 9.8
	_last_speed = speed
	var target := Vector2(sideways, forward).limit_length(1.5)
	_force = _force.lerp(target, 1.0 - exp(-6.0 * delta))
	var angle := deg_to_rad(_lean)
	# In a left turn the roof moves to the right; when braking it moves forward.
	var tilt := Transform3D(Basis.from_euler(Vector3(-_force.y * 0.5, 0.0, _force.x) * angle), Vector3.ZERO)
	_body.transform = tilt * _upright
	_blue_lights.transform = tilt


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
