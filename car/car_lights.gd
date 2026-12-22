class_name CarLights
extends Node3D
## Headlights and tail lights. The lamps are found by their colour field in the model's
## palette texture, like the blue lights: yellow at the front, salmon at the back. Models
## without them get small lamps at the corners. When it is dark (TimeOfDay.brightness) the
## lamps glow and one spot light without shadows lights the road; braking lights the tail
## lights brightly at any time. The player may leave out the light cone, or all of it, in
## the menu: each light costs a pass over everything it touches in the browser.

enum Mode { ON, LAMPS, OFF }

## Shown in the menu, in the order of Mode.
const MODE_NAMES: Array[String] = ["An", "Nur Lampen", "Aus"]
const HEADLIGHT := Vector2i(3, 3)
const TAIL_LIGHT := Vector2i(5, 3)
const PALETTE_FIELDS := Vector2(16, 4)
## Below this TimeOfDay.brightness the lights are on.
const DARK := 0.6

## What the player chose in the menu, for every vehicle.
static var mode: Mode = Settings.read("car", "lights", Mode.ON) as Mode

@export var head_color := Color(1.0, 0.93, 0.78)
@export var tail_color := Color(0.9, 0.06, 0.04)
## Energy of the light cone.
@export_range(0, 20, 0.1) var beam_energy := 9.0
@export_range(5, 100, 1, "suffix:m") var beam_range := 60.0
## Half the opening of the cone.
@export_range(5, 80, 1, "suffix:°") var beam_angle := 32.0

var _car: Car
var _head: MeshInstance3D
var _tail: MeshInstance3D
var _head_material := _lamp_material()
var _tail_material := _lamp_material()
var _flares: Array[Sprite3D] = []
var _beam: SpotLight3D
static var _flare_texture: Texture2D


## Sets and keeps the player's choice.
static func choose(value: Mode) -> void:
	mode = value
	Settings.write("car", "lights", value)


func _ready() -> void:
	_car = owner as Car if owner is Car else _find_car()


func _process(_delta: float) -> void:
	var dark := TimeOfDay.brightness < DARK and mode != Mode.OFF
	var braking := _car != null and _car.braking > 0.1 and mode != Mode.OFF
	if _head:
		_head.visible = dark
	# The glow only shows from the front; from behind it stood out above the roof.
	var facing := 0.0
	var camera := get_viewport().get_camera_3d()
	if dark and camera and _flares.size() > 0:
		var towards := (camera.global_position - _flares[0].global_position).normalized()
		facing = smoothstep(0.1, 0.5, towards.dot(global_basis.z.normalized()))
	for flare in _flares:
		flare.visible = facing > 0.0
		flare.modulate.a = 0.55 * facing
	if _beam:
		_beam.visible = dark and mode == Mode.ON
	if _tail:
		_tail.visible = dark or braking
		_tail_material.albedo_color = Color(1.0, 0.3, 0.25) if braking else tail_color.darkened(0.45)


## Builds the lamps for a new model (`body`, in whose space this node lies).
func attach(body: Node3D) -> void:
	for child in get_children():
		child.queue_free()
	_head = null
	_tail = null
	_beam = null
	_flares.clear()
	var mesh := body.find_child("body", true, false) as MeshInstance3D
	if mesh == null:
		return
	var box := mesh.mesh.get_aabb()
	var place := mesh.transform
	var head := _find(mesh.mesh, HEADLIGHT, true, place)
	var tail := _find(mesh.mesh, TAIL_LIGHT, false, place)
	if head.is_empty():
		head = _corner_lamps(box, place, true)
	if tail.is_empty():
		tail = _corner_lamps(box, place, false)
	_head_material.albedo_color = head_color
	_head = _make_lamp(head, _head_material)
	_tail = _make_lamp(tail, _tail_material)
	for side: float in [-1.0, 1.0]:
		var middle := _middle(head, side)
		var flare := Sprite3D.new()
		flare.texture = _get_flare()
		flare.pixel_size = 0.6 / _flare_texture.get_width()
		flare.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		flare.modulate = Color(head_color, 0.7)
		flare.position = middle + Vector3(0, 0, 0.05)
		# The lamps stand out of the bodywork a little: no flare inside the car.
		flare.no_depth_test = false
		add_child(flare)
		_flares.append(flare)
	_beam = SpotLight3D.new()
	_beam.light_color = head_color
	_beam.light_energy = beam_energy
	_beam.spot_range = beam_range
	_beam.spot_angle = beam_angle
	_beam.spot_attenuation = 0.5
	_beam.shadow_enabled = false
	# Out of the front, a little down, so that the road ahead is lit and not the sky.
	var front := (_middle(head, -1.0) + _middle(head, 1.0)) / 2.0
	_beam.position = front + Vector3(0, 0.1, 0.2)
	_beam.basis = Basis.looking_at(Vector3(0, -0.07, 1), Vector3.UP)
	# The car's scale must not shrink the cone.
	_beam.scale = Vector3.ONE / body.scale
	add_child(_beam)
	_process(0.0)


## Triangles of one palette field in the front or the rear part, in the space of `place`'s parent.
func _find(mesh: Mesh, field: Vector2i, front: bool, place: Transform3D) -> PackedVector3Array:
	var result := PackedVector3Array()
	var box := mesh.get_aabb()
	var middle := box.get_center().z
	var reach := box.size.z * 0.3
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			if Vector2i((uvs[indices[i]] * PALETTE_FIELDS).floor()) != field:
				continue
			var z := (points[indices[i]].z + points[indices[i + 1]].z + points[indices[i + 2]].z) / 3.0
			# The police car's red roof lamp has the tail lights' colour, but stands in the middle.
			if (z - middle > reach) if front else (middle - z > reach):
				for j in 3:
					result.append(place * points[indices[i + j]])
	return result


## Two small square lamps at the corners, for models without lamps of their own.
func _corner_lamps(box: AABB, place: Transform3D, front: bool) -> PackedVector3Array:
	var result := PackedVector3Array()
	var z := box.end.z + 0.01 if front else box.position.z - 0.01
	var y := box.position.y + box.size.y * 0.4
	for side: float in [-1.0, 1.0]:
		var x := box.get_center().x + side * box.size.x * 0.33
		var size := 0.09
		var corners := [Vector3(x - size, y - size * 0.6, z), Vector3(x + size, y - size * 0.6, z),
				Vector3(x + size, y + size * 0.6, z), Vector3(x - size, y + size * 0.6, z)]
		for index: int in [0, 1, 2, 0, 2, 3]:
			result.append(place * (corners[index] as Vector3))
	return result


## The middle of the lamps on one side (-1 right, 1 left).
func _middle(triangles: PackedVector3Array, side: float) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for point in triangles:
		if point.x * side >= 0.0:
			sum += point
			count += 1
	return sum / count if count > 0 else Vector3.ZERO


func _make_lamp(triangles: PackedVector3Array, material: Material) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for point in triangles:
		tool.add_vertex(point)
	tool.generate_normals()
	var lamp := MeshInstance3D.new()
	lamp.mesh = tool.commit()
	lamp.material_override = material
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamp)
	return lamp


static func _lamp_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Slightly larger than the lamp below, to cover it.
	material.grow = true
	material.grow_amount = 0.008
	return material


static func _get_flare() -> Texture2D:
	if not _flare_texture:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 0.9))
		gradient.set_color(1, Color(1, 1, 1, 0))
		gradient.add_point(0.15, Color(1, 1, 1, 0.45))
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(1.0, 0.5)
		texture.width = 64
		texture.height = 64
		_flare_texture = texture
	return _flare_texture


func _find_car() -> Car:
	var node := get_parent()
	while node and not node is Car:
		node = node.get_parent()
	return node as Car
