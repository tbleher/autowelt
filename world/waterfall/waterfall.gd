@tool
class_name Waterfall
extends GroundBody
## A waterfall in a rocky bay, built from its settings, also in the editor. The water
## falls from an overhanging lip, so that cars can drive behind it, and washes the dirt
## off cars that drive through it (CarDirt asks `shower`).
##
## The floor of the bay is at the height of this node, the rock faces +Z (the bay's
## mouth). In a Terrain3D level the ground behind the rock and in the bay must be shaped
## to fit: after moving it or changing its size, run tools/shape_waterfall.gd with the
## editor closed. In a level without terrain, set `back_depth` to build the hill behind.

const GROUP := &"waterfall"
const GRAVITY := 9.8
## Distance from the face to the hill behind in which the ground lies level with the top.
const BEHIND := 1.5
## The foot of the rock stands this far in front of its line, to hide the ground's step.
const FOOT := 0.5
## A car counts as a circle this large around its middle.
const CAR_RADIUS := 1.8
## Height of a car's roof above its middle.
const ROOF := 1.3

## Height of the lip above the floor of the bay.
@export_range(3, 20, 0.5, "suffix:m") var height := 9.0:
	set(value):
		height = value
		_rebuild()
## Width of the bay.
@export_range(10, 60, 1, "suffix:m") var width := 28.0:
	set(value):
		width = value
		_rebuild()
## How far the ends of the bay reach towards its mouth.
@export_range(0, 20, 0.5, "suffix:m") var bay_depth := 7.0:
	set(value):
		bay_depth = value
		_rebuild()
## How far the lip reaches out over the floor: the room behind the water.
@export_range(0, 8, 0.25, "suffix:m") var overhang := 4.5:
	set(value):
		overhang = value
		_rebuild()
## Width of the falling water.
@export_range(1, 20, 0.5, "suffix:m") var fall_width := 8.0:
	set(value):
		fall_width = value
		_rebuild()
## Speed of the water leaving the lip; faster lands it further out.
@export_range(0, 5, 0.1, "suffix:m/s") var flow_speed := 1.6:
	set(value):
		flow_speed = value
		_rebuild()
## The water lands this far below the floor (on a lake surface there), or on the floor at 0.
@export_range(0, 3, 0.05, "suffix:m") var pool_depth := 0.0:
	set(value):
		pool_depth = value
		_rebuild()
## Length of the stream that feeds it, on top of the rock.
@export_range(0, 40, 1, "suffix:m") var stream_length := 10.0:
	set(value):
		stream_length = value
		_rebuild()
## Builds the hill behind the rock this deep, for levels without terrain. 0 leaves it to the terrain.
@export_range(0, 40, 1, "suffix:m") var back_depth := 0.0:
	set(value):
		back_depth = value
		_rebuild()
## Dirt washed off per second while a car stands fully in the water.
@export_range(0, 3, 0.05, "suffix:1/s") var wash_rate := 0.5
## Shape of the rock; another number gives another rock.
@export var rock_seed := 7:
	set(value):
		rock_seed = value
		_rebuild()

const ROCK := preload("res://world/waterfall/rock.tres")
const CURTAIN := preload("res://world/waterfall/curtain.gdshader")
const FOAM := preload("res://world/waterfall/foam.gdshader")
const STREAM := preload("res://world/waterfall/stream.gdshader")
const SPLASH := preload("res://car/splash_particles.tscn")
const SOUND := preload("res://world/waterfall/waterfall.wav")

var _faces := PackedVector3Array()
var _noise := FastNoiseLite.new()
## Average distance of the lip from the face line where the water falls.
var _lip_z := 0.0
var _roof_splash: GPUParticles3D
var _car: Car


func _init() -> void:
	ground = WheelGround.Ground.ROCK


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	add_to_group(GROUP)


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_car):
		_car = get_tree().get_first_node_in_group("player") as Car
		if not _car:
			return
	var wet := shower(_car.global_position)
	_roof_splash.emitting = wet > 0.05
	if _roof_splash.emitting:
		# Where the curtain meets the roof.
		var at := to_local(_car.global_position)
		var roof := at.y + ROOF
		at.z = clampf(_curtain_z(roof), at.z - CAR_RADIUS, at.z + CAR_RADIUS)
		at.y = roof
		_roof_splash.position = at
		_roof_splash.amount_ratio = wet


## How much of a car whose middle is at this place stands in the falling water, 0 to 1.
func shower(place: Vector3) -> float:
	var at := to_local(place)
	var roof := at.y + ROOF
	if roof < -pool_depth or roof > height:
		return 0.0
	var across := clampf(fall_width / 2.0 + 0.5 - absf(at.x), 0.0, 1.0)
	var water := _curtain_z(roof)
	var along := minf(at.z + CAR_RADIUS, water + 0.7) - maxf(at.z - CAR_RADIUS, water - 0.5)
	return across * clampf(along / 1.2, 0.0, 1.0)


## Distance of the falling water from the face line at this height.
func _curtain_z(y: float) -> float:
	var fall := sqrt(2.0 * maxf(height - y, 0.0) / GRAVITY)
	return _lip_z + flow_speed * fall


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child in get_children():
		if child.has_meta("generated"):
			remove_child(child)
			child.queue_free()
	_faces.clear()
	_noise.seed = rock_seed
	_noise.frequency = 0.16
	_noise.fractal_octaves = 3
	_add_rock()
	_add_curtain()
	_add_stream()
	_add_foam_and_spray()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(_faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	_add(collision)


## Where the face line runs at x: straight in the middle, curving forward at the ends.
func face_line(x: float) -> float:
	return bay_depth * pow(_bend(x), 2.0)


## Height of the rock at x: full in the middle, low at the ends of the bay.
func rock_height(x: float) -> float:
	return height * (1.0 - 0.8 * smoothstep(_bend_start(), width / 2.0, absf(x)))


## Signed distance from the face line at this place (x, z), positive in front.
func distance_from_face(x: float, z: float) -> float:
	var slope := _slope(x)
	return (z - face_line(x)) / sqrt(1.0 + slope * slope)


## Distance of the lip from the face line at x.
func lip(x: float) -> float:
	return _face_point(x, 1.0).z


## Distance from the face line to where the water lands.
func landing() -> float:
	return _lip_z + flow_speed * sqrt(2.0 * (height + pool_depth) / GRAVITY)


func _bend_start() -> float:
	return fall_width / 2.0 + 3.0


func _bend(x: float) -> float:
	var start := _bend_start()
	return clampf((absf(x) - start) / maxf(width / 2.0 - start, 0.1), 0.0, 1.0)


func _slope(x: float) -> float:
	var start := _bend_start()
	return signf(x) * bay_depth * 2.0 * _bend(x) / maxf(width / 2.0 - start, 0.1)


## The face's way out from its line (in x and z) at x.
func _normal(x: float) -> Vector3:
	return Vector3(-_slope(x), 0.0, 1.0).normalized()


func _overhang(x: float) -> float:
	return overhang * (1.0 - smoothstep(fall_width / 2.0 + 1.0, _bend_start() + 3.0, absf(x))) + 0.4


## A point of the face: x along the bay, up from 0 at the foot to 1 at the lip.
func _face_point(x: float, up: float) -> Vector3:
	var top := rock_height(x) + 0.15
	var lean := _overhang(x) * pow(smoothstep(0.25, 1.0, up), 1.6)
	var y := up * top
	var bump := _noise.get_noise_2d(x * 0.5, y * 0.5) * 1.1 + _noise.get_noise_2d(x * 1.3, y * 1.3 + 40.0) * 0.4 \
			+ _noise.get_noise_2d(x * 3.1, y * 3.1 + 80.0) * 0.15
	# Less at the foot, which must stay in front of the ground's step behind it.
	bump *= lerpf(0.3, 1.0, smoothstep(0.0, 0.5, up))
	return Vector3(x, y, face_line(x)) + _normal(x) * (FOOT + lean + bump)


func _add_rock() -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var columns := ceili(width * 1.2)
	const ROWS := 16
	var grid: Array[PackedVector3Array] = []
	for i in columns + 1:
		var x := -width / 2.0 + width * i / columns
		var line := PackedVector3Array()
		for j in ROWS + 1:
			line.append(_face_point(x, float(j) / ROWS))
		# The top: level back to the ground, then diving into it.
		var n := _normal(x)
		var top := rock_height(x) + 0.15
		var base := Vector3(x, 0.0, face_line(x))
		if back_depth > 0.0:
			line.append(Vector3(x, top, -back_depth))
			line.append(Vector3(x, 0.0, -back_depth))
		else:
			line.append(base + n * -(BEHIND + 1.0) + Vector3.UP * top)
			line.append(base + n * -(BEHIND + 2.0) + Vector3.UP * (top - 0.75))
		grid.append(line)
	for i in columns:
		for j in grid[i].size() - 1:
			_quad(tool, grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])
	# Close both ends, down into the ground, so that the rock is solid seen from the side.
	for i: int in [0, columns]:
		_add_end(tool, grid[i], -1.0 if i == 0 else 1.0)
	tool.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = tool.commit()
	mesh.material_override = _rock_material()
	_add(mesh)
	var middle := []
	for x in range(-int(fall_width / 2.0), int(fall_width / 2.0) + 1):
		middle.append(_face_point(x, 1.0).z)
	_lip_z = middle.reduce(func(a: float, b: float) -> float: return a + b) / middle.size()


## The cross-section of the rock at one end, facing along the bay's edge, away from it.
func _add_end(tool: SurfaceTool, line: PackedVector3Array, side: float) -> void:
	var x := line[0].x
	var out := Vector3(1.0, 0.0, _slope(x)).normalized() * side
	var across := _normal(x)
	var points := line.duplicate()
	var bottom := -0.5 - pool_depth
	points.append(Vector3(points[points.size() - 1].x, bottom, points[points.size() - 1].z))
	points.append(Vector3(points[0].x, bottom, points[0].z))
	var flat := PackedVector2Array()
	for point in points:
		flat.append(Vector2(point.dot(across), point.y))
	var triangles := Geometry2D.triangulate_polygon(flat)
	for k in range(0, triangles.size(), 3):
		var a := points[triangles[k]]
		var b := points[triangles[k + 1]]
		var c := points[triangles[k + 2]]
		# Godot wants clockwise triangles seen from outside.
		if (b - a).cross(c - a).dot(out) > 0.0:
			var swap := b
			b = c
			c = swap
		for point: Vector3 in [a, b, c]:
			tool.add_vertex(point)
			_faces.append(point)


## The browser's renderer draws dark stripes on the rock with the normal map on.
static func _rock_material() -> Material:
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return ROCK
	var plain := ROCK.duplicate() as StandardMaterial3D
	plain.normal_enabled = false
	return plain


## Two sheets of water falling from the lip, in a curve.
func _add_curtain() -> void:
	var fall := sqrt(2.0 * (height + 0.15 + pool_depth) / GRAVITY)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var columns := ceili(fall_width * 2.0)
	const ROWS := 18
	for layer in 2:
		var grid: Array[PackedVector3Array] = []
		var uvs: Array[PackedVector2Array] = []
		for i in columns + 1:
			var x := -fall_width / 2.0 + fall_width * i / columns
			var lip := _face_point(x, 1.0)
			var line := PackedVector3Array()
			var uv := PackedVector2Array()
			for j in ROWS + 1:
				# Rows closer together at the top, where the water is slow.
				var time := fall * pow(float(j) / ROWS, 1.4)
				var spread := 1.0 + 0.06 * time + 0.04 * layer
				line.append(Vector3(x * spread, lip.y - 0.5 * GRAVITY * time * time,
						lip.z + flow_speed * time + layer * (0.2 + 0.25 * time)))
				uv.append(Vector2(x * spread, time))
			grid.append(line)
			uvs.append(uv)
		for i in columns:
			for j in ROWS:
				var points := [grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]]
				var coords := [uvs[i][j], uvs[i + 1][j], uvs[i + 1][j + 1], uvs[i][j + 1]]
				for k: int in [0, 1, 2, 0, 2, 3]:
					tool.set_uv(coords[k])
					tool.set_uv2(Vector2(layer, 0.0))
					tool.add_vertex(points[k])
	tool.generate_normals()
	var material := ShaderMaterial.new()
	material.shader = CURTAIN
	material.set_shader_parameter("half_width", fall_width / 2.0)
	material.set_shader_parameter("fall_time", fall)
	var mesh := MeshInstance3D.new()
	mesh.mesh = tool.commit()
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(mesh)


## The stream on top that runs to the lip.
func _add_stream() -> void:
	if stream_length <= 0.0:
		return
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	const STEPS := 12
	var start := -minf(stream_length, back_depth - 1.0) if back_depth > 0.0 else -stream_length
	for j in STEPS:
		var a := float(j) / STEPS
		var b := float(j + 1) / STEPS
		var za := lerpf(start, 0.0, a)
		var zb := lerpf(start, 0.0, b)
		# Narrow at the spring, as wide as the fall at the lip.
		var wa := lerpf(1.0, fall_width / 2.0, sqrt(a))
		var wb := lerpf(1.0, fall_width / 2.0, sqrt(b))
		var points := [Vector3(-wa, 0, za), Vector3(wa, 0, za), Vector3(wb, 0, zb), Vector3(-wb, 0, zb)]
		var coords := [Vector2(-wa, za), Vector2(wa, za), Vector2(wb, zb), Vector2(-wb, zb)]
		var fades := [a, a, b, b]
		var sides := [-1.0, 1.0, 1.0, -1.0]
		for k: int in [0, 2, 1, 0, 3, 2]:
			var point: Vector3 = points[k]
			# Up to the lip, which leans out.
			var lip := _face_point(point.x, 1.0)
			point.y = rock_height(point.x) + 0.22
			if b == 1.0 and k >= 2:
				point.z = lip.z
			tool.set_uv(coords[k])
			tool.set_color(Color(1, 1, 1, fades[k]))
			tool.set_uv2(Vector2(sides[k], 0.0))
			tool.set_normal(Vector3.UP)
			tool.add_vertex(point)
	var material := ShaderMaterial.new()
	material.shader = STREAM
	var mesh := MeshInstance3D.new()
	mesh.mesh = tool.commit()
	mesh.material_override = material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(mesh)


func _add_foam_and_spray() -> void:
	var land := landing()
	var level := -pool_depth + 0.04
	var foam := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(fall_width + 5.0, 6.0)
	foam.mesh = plane
	foam.position = Vector3(0, level, land + 0.5)
	var material := ShaderMaterial.new()
	material.shader = FOAM
	material.set_shader_parameter("half_size", plane.size / 2.0)
	material.set_shader_parameter("half_width", fall_width / 2.0)
	foam.material_override = material
	foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(foam)

	# Spray where the water lands, and mist rising from it.
	for mist: bool in [false, true]:
		var particles := SPLASH.instantiate() as GPUParticles3D
		var process := particles.process_material.duplicate() as ParticleProcessMaterial
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(fall_width / 2.0, 0.1, 0.4)
		process.inherit_velocity_ratio = 0.0
		if mist:
			process.initial_velocity_min = 0.6
			process.initial_velocity_max = 1.6
			process.spread = 60.0
			process.gravity = Vector3(0, 0.15, 0)
			process.scale_min = 1.2
			process.scale_max = 2.6
			process.color = Color(0.92, 0.96, 1.0, 0.45)
			particles.amount = 26
			particles.lifetime = 3.0
		else:
			process.initial_velocity_min = 1.5
			process.initial_velocity_max = 4.0
			process.spread = 35.0
			process.scale_min = 0.4
			process.scale_max = 1.1
			particles.amount = 70
			particles.lifetime = 1.0
		particles.process_material = process
		particles.position = Vector3(0, level, land)
		particles.emitting = true
		particles.visibility_aabb = AABB(Vector3(-fall_width, -2, -6), Vector3(fall_width * 2.0, 12, 12))
		_add(particles)

	_roof_splash = SPLASH.instantiate()
	_add(_roof_splash)

	if not Engine.is_editor_hint():
		var sound := AudioStreamPlayer3D.new()
		sound.stream = SOUND
		sound.position = Vector3(0, level + 2.0, land)
		sound.unit_size = 10.0
		sound.max_distance = 140.0
		sound.volume_db = -2.0
		sound.autoplay = true
		_add(sound)


## Corners counter-clockwise as seen from the visible side. Godot wants its
## triangles clockwise.
func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for point: Vector3 in [a, c, b, a, d, c]:
		tool.add_vertex(point)
		_faces.append(point)


func _add(node: Node) -> void:
	node.set_meta("generated", true)
	add_child(node)
