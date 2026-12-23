@tool
class_name CarWash
extends GroundBody
## A drive-through car wash, built from its settings, also in the editor. It starts when a
## car comes near: the side brushes move in to the car's width, the top brush comes down to
## its roof, and the dirt is washed off (CarDirt asks `shower`).
##
## Stands on flat ground at the height of this node; cars drive through along Z, either way.

const SPLASH := preload("res://car/splash_particles.tscn")
const SOUND := preload("res://world/waterfall/waterfall.wav")
const WALL := 0.25
const ROOF := 0.45
const PLINTH := 1.0
const BRUSH_RADIUS := 0.5
## Distance from an entrance at which the machine starts.
const START_DISTANCE := 5.0
const WHITE := Color(0.93, 0.94, 0.95)
const METAL := Color(0.5, 0.54, 0.58)
const BRISTLES: Array[Color] = [Color(0.12, 0.4, 0.8), Color(0.9, 0.93, 0.96)]

## Length of the hall, the way a car drives through.
@export_range(10, 30, 0.5, "suffix:m") var length := 14.0:
	set(value):
		length = value
		_rebuild()
## Width between the walls.
@export_range(5, 10, 0.25, "suffix:m") var width := 6.5:
	set(value):
		width = value
		_rebuild()
## Height below the roof. The camera follows the car inside, so leave it room.
@export_range(4.5, 8, 0.25, "suffix:m") var height := 5.5:
	set(value):
		height = value
		_rebuild()
## Colour of the roof edge and the posts.
@export var color := Color(0.1, 0.45, 0.75):
	set(value):
		color = value
		_rebuild()
## Shown to the player above both entrances and on both sides.
@export var title := "Waschanlage":
	set(value):
		title = value
		_rebuild()
## Dirt washed off per second; 1 is a completely dirty car.
@export_range(0, 3, 0.05, "suffix:1/s") var wash_rate := 0.35
## Turns of the brushes per second.
@export_range(0, 5, 0.1, "suffix:1/s") var brush_speed := 1.6
## How fast the brushes move to the car and back.
@export_range(0.2, 6, 0.1, "suffix:m/s") var brush_travel := 2.5

## 0 stopped, 1 running.
var _power := 0.0
var _car: Car
var _side_brushes: Array[Node3D] = []
var _top_brush: Node3D
var _water: Array[GPUParticles3D] = []
var _sound: AudioStreamPlayer3D
var _lamp: OmniLight3D


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	add_to_group(CarDirt.WASHERS)


## How much of a car whose middle is at this place is being washed, 0 to 1.
func shower(place: Vector3) -> float:
	var at := to_local(place)
	if absf(at.x) > width / 2.0 or at.y < -1.0 or at.y > height:
		return 0.0
	return clampf(length / 2.0 - absf(at.z), 0.0, 1.0)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_car):
		_car = get_tree().get_first_node_in_group("player") as Car
		if not _car:
			return
	var at := to_local(_car.global_position)
	var near := absf(at.x) < width / 2.0 and at.y > -1.0 and at.y < height \
			and absf(at.z) < length / 2.0 + START_DISTANCE
	_lamp.visible = TimeOfDay.brightness < 0.6
	if not near and _power == 0.0:
		return
	_power = move_toward(_power, 1.0 if near else 0.0, delta / 0.8)
	for water in _water:
		water.emitting = near
	_sound.volume_db = linear_to_db(maxf(_power, 0.001)) - 6.0
	if _power > 0.0 and not _sound.playing:
		_sound.play(randf() * SOUND.get_length())
	elif _power == 0.0:
		_sound.stop()
	_move_brushes(at, near, delta)


## Brushes beside the car touch it, the others wait at the walls and below the roof.
func _move_brushes(at: Vector3, near: bool, delta: float) -> void:
	var body := _car.get_node("BodyShape") as CollisionShape3D
	var cabin := _car.get_node("CabinShape") as CollisionShape3D
	var size := (body.shape as BoxShape3D).size
	var top := at.y + cabin.position.y + (cabin.shape as BoxShape3D).size.y / 2.0 + 0.24
	var step := brush_travel * delta
	var turn := TAU * brush_speed * _power * delta
	for brush in _side_brushes:
		var side := signf(brush.position.x)
		var goal := _side_rest()
		if near and absf(brush.position.z - at.z) < size.z / 2.0 + 0.3:
			goal = clampf(side * at.x + size.x / 2.0 + BRUSH_RADIUS * 0.85, BRUSH_RADIUS, goal)
		brush.position.x = side * move_toward(absf(brush.position.x), goal, step)
		(brush.get_child(0) as Node3D).rotate_object_local(Vector3.UP, side * turn)
	var goal_y := _top_rest()
	if near and absf(_top_brush.position.z - at.z) < size.z / 2.0 + 0.3:
		goal_y = clampf(top + BRUSH_RADIUS * 0.8, BRUSH_RADIUS, goal_y)
	_top_brush.position.y = move_toward(_top_brush.position.y, goal_y, step)
	(_top_brush.get_child(0) as Node3D).rotate_object_local(Vector3.UP, turn)


func _side_rest() -> float:
	return width / 2.0 - BRUSH_RADIUS - 0.05


func _top_rest() -> float:
	return height - BRUSH_RADIUS - 0.15


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child in get_children():
		if child.has_meta("generated"):
			remove_child(child)
			child.queue_free()
	_side_brushes.clear()
	_water.clear()
	_add_hall()
	_add_brushes()
	_add_water()
	_add_signs()
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(0, height - 1.0, 0)
	_lamp.omni_range = length * 0.8
	_lamp.light_color = Color(0.85, 0.94, 1.0)
	_lamp.light_energy = 1.5
	_lamp.visible = false
	_add(_lamp)
	if not Engine.is_editor_hint():
		_sound = AudioStreamPlayer3D.new()
		_sound.stream = SOUND
		_sound.pitch_scale = 1.35
		_sound.position = Vector3(0, 2, 0)
		_sound.unit_size = 6.0
		_sound.max_distance = 60.0
		_add(_sound)


func _add_hall() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var out := width / 2.0 + WALL
	var glass_height := height - PLINTH
	for side: float in [-1.0, 1.0]:
		var x := side * (width + WALL) / 2.0
		_box(tool, Vector3(x, PLINTH / 2.0, 0), Vector3(WALL, PLINTH, length), WHITE)
		_solid(Vector3(x, height / 2.0, 0), Vector3(WALL, height, length))
		# Posts between the panes, thicker at the entrances.
		for i in 5:
			var post := 0.45 if i == 0 or i == 4 else 0.2
			var z := lerpf(-1.0, 1.0, i / 4.0) * (length - post) / 2.0
			_box(tool, Vector3(x, PLINTH + glass_height / 2.0, z), Vector3(WALL, glass_height, post), color)
		var pane := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.04, glass_height, length - 0.5)
		pane.mesh = box
		pane.material_override = _glass()
		pane.position = Vector3(x, PLINTH + glass_height / 2.0, 0)
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add(pane)
	var roof := Vector3(out * 2.0 + 0.4, ROOF, length + 0.4)
	_box(tool, Vector3(0, height + ROOF / 2.0, 0), roof, color)
	_box(tool, Vector3(0, height + ROOF + 0.05, 0), roof - Vector3(0.5, ROOF - 0.1, 0.5), WHITE)
	_solid(Vector3(0, height + ROOF / 2.0, 0), roof)
	# The arches the water comes from.
	for z in _arches():
		for side: float in [-1.0, 1.0]:
			_box(tool, Vector3(side * (width / 2.0 - 0.08), height / 2.0, z), Vector3(0.16, height, 0.2), METAL)
		_box(tool, Vector3(0, height - 0.08, z), Vector3(width, 0.16, 0.2), METAL)
	var hall := MeshInstance3D.new()
	hall.mesh = tool.commit()
	hall.material_override = _paint(0.6)
	_add(hall)
	# The wet floor, only drawn: the ground below is what cars drive on.
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(width, length)
	floor_mesh.mesh = plane
	var wet := StandardMaterial3D.new()
	wet.albedo_color = Color(0.2, 0.24, 0.28)
	wet.roughness = 0.15
	floor_mesh.material_override = wet
	floor_mesh.position.y = 0.03
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(floor_mesh)


func _arches() -> Array[float]:
	return [-length * 0.36, length * 0.36]


func _add_brushes() -> void:
	for z: float in [-length * 0.19, length * 0.19]:
		for side: float in [-1.0, 1.0]:
			var brush := _brush(2.9)
			brush.position = Vector3(side * _side_rest(), 1.6, z)
			_side_brushes.append(brush)
			_add(brush)
	_top_brush = _brush(width - 1.0)
	(_top_brush.get_child(0) as Node3D).rotation.z = PI / 2.0
	_top_brush.position = Vector3(0, _top_rest(), 0)
	_add(_top_brush)


## A holder with the brush that turns in it: a shaft with fins of bristles, in rings of
## two colours. All fins together are one mesh.
func _brush(long: float) -> Node3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(tool, Vector3.ZERO, Vector3(0.14, long + 0.2, 0.14), METAL)
	const FINS := 18
	var rings := maxi(roundi(long / 0.35), 1)
	for ring in rings:
		var bottom := -long / 2.0 + long * ring / rings
		var top := bottom + long / rings
		tool.set_color(BRISTLES[ring % 2])
		for fin in FINS:
			var angle := TAU * (fin + 0.5 * (ring % 2)) / FINS
			var out := Vector3(cos(angle), 0, sin(angle))
			var reach := BRUSH_RADIUS * (1.0 if fin % 2 == 0 else 0.86)
			# Light them like a cylinder, or the fins would flicker while turning.
			tool.set_normal(out)
			var a := out * 0.05 + Vector3.UP * bottom
			var b := out * reach + Vector3.UP * bottom
			var c := out * reach + Vector3.UP * top
			var d := out * 0.05 + Vector3.UP * top
			for point: Vector3 in [a, b, c, a, c, d]:
				tool.add_vertex(point)
	var mesh := MeshInstance3D.new()
	mesh.mesh = tool.commit()
	mesh.material_override = _paint(1.0)
	(mesh.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	var holder := Node3D.new()
	holder.add_child(mesh)
	return holder


func _add_water() -> void:
	for z in _arches():
		var water := SPLASH.instantiate() as GPUParticles3D
		var process := water.process_material.duplicate() as ParticleProcessMaterial
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(width / 2.0 - 0.3, 0.05, 0.1)
		process.inherit_velocity_ratio = 0.0
		process.direction = Vector3.DOWN
		process.spread = 12.0
		process.initial_velocity_min = 5.0
		process.initial_velocity_max = 7.0
		process.scale_min = 0.25
		process.scale_max = 0.7
		water.process_material = process
		water.amount = 80
		water.lifetime = 0.65
		water.position = Vector3(0, height - 0.25, z)
		water.visibility_aabb = AABB(Vector3(-width, -height, -3), Vector3(width * 2.0, height * 2.0, 6))
		_water.append(water)
		_add(water)


func _add_signs() -> void:
	var out := width / 2.0 + WALL + 0.23
	var end := length / 2.0 + 0.23
	for place: Array in [[Vector3(0, 0, end), 0.0], [Vector3(0, 0, -end), PI],
			[Vector3(out, 0, 0), PI / 2.0], [Vector3(-out, 0, 0), -PI / 2.0]]:
		var sign := Label3D.new()
		sign.text = title
		sign.font_size = 96
		sign.outline_size = 20
		sign.pixel_size = 0.0125
		sign.modulate = Color(1, 0.97, 0.88)
		sign.outline_modulate = Color(0.12, 0.14, 0.18)
		sign.position = place[0] + Vector3.UP * (height + ROOF + 0.45)
		sign.rotation.y = place[1]
		sign.double_sided = false
		_add(sign)


func _paint(roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = roughness
	return material


func _glass() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.65, 0.85, 0.95, 0.22)
	material.roughness = 0.1
	return material


func _box(tool: SurfaceTool, middle: Vector3, size: Vector3, paint: Color) -> void:
	tool.set_color(paint)
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var out := Vector3.ZERO
			out[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = size[(axis + 1) % 3] / 2.0
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = side * size[(axis + 2) % 3] / 2.0
			var face := middle + out * size[axis] / 2.0
			tool.set_normal(out)
			for point: Vector3 in [face - u - v, face + u + v, face + u - v, face - u - v, face - u + v, face + u + v]:
				tool.add_vertex(point)


func _solid(middle: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = middle
	_add(collision)


func _add(node: Node) -> void:
	node.set_meta("generated", true)
	add_child(node)
