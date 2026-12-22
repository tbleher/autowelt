class_name BuiltObject
extends RigidBody3D
## One object of a player's Bauwerk: a basic shape with free sizes, a material and a colour.
## Builds its mesh and its single collision shape from these. "Fest" (fixed) objects are
## frozen static bodies; the others move like any physics body.
## Its origin is the middle of its box; `size` is width (X), height (Y) and length (Z).

enum Shape { BOX, WEDGE, SPHERE, CYLINDER, HALF_CYLINDER }
enum Stuff { FOAM, WOOD, STONE, RUBBER }
## How it is shown in build mode.
enum Look { NORMAL, SELECTED, PREVIEW, BAD }

## Shown to the player.
const SHAPE_NAMES: Array[String] = ["Quader", "Keil", "Kugel", "Zylinder", "Halbzylinder"]
const STUFF_NAMES: Array[String] = ["Schaumstoff", "Holz", "Stein", "Gummi"]
## Names in the saved files; never change them.
const SHAPE_KEYS: Array[String] = ["box", "wedge", "sphere", "cylinder", "half_cylinder"]
const STUFF_KEYS: Array[String] = ["foam", "wood", "stone", "rubber"]

## kg/m³. Rubber is a hollow ball; solid rubber would be over a tonne per m³.
const DENSITY: Array[float] = [50.0, 500.0, 2500.0, 150.0]
const FRICTION: Array[float] = [0.9, 0.6, 0.7, 0.9]
const BOUNCE: Array[float] = [0.15, 0.1, 0.0, 0.85]
## What the wheels take it for: grip, sound and dust. None of these makes cars dirty.
const GROUND: Array[WheelGround.Ground] = [WheelGround.Ground.COBBLESTONE,
		WheelGround.Ground.COBBLESTONE, WheelGround.Ground.ASPHALT, WheelGround.Ground.ASPHALT]
const ROUGHNESS: Array[float] = [1.0, 0.8, 0.9, 0.45]

const COLORS: Array[Color] = [
	Color(0.85, 0.2, 0.15), Color(0.95, 0.55, 0.1), Color(0.98, 0.85, 0.2), Color(0.55, 0.8, 0.2),
	Color(0.15, 0.55, 0.25), Color(0.2, 0.7, 0.75), Color(0.35, 0.6, 0.95), Color(0.15, 0.3, 0.75),
	Color(0.55, 0.3, 0.75), Color(0.95, 0.5, 0.7), Color(0.92, 0.9, 0.86), Color(0.45, 0.3, 0.18),
]

## Sizes and places snap to this.
const STEP := 0.25
const MIN_SIZE := 0.25
const MAX_SIZE := 30.0
## Very different masses touching each other make the physics jitter.
const MAX_MASS := 40000.0
## Smaller objects get continuous collision detection, so that they do not pass through others.
const CCD_BELOW := 1.0
const ROUND_STEPS := 24
## Collision layers: the ground's; collides with ground, trees, traffic and the ball.
## Also on layer 6, which nothing else uses, so that building can look for objects alone.
const LAYER := 1 | 32
const OBJECT_LAYER := 32
const MASK := 1 | 2 | 4 | 8

const STONE_TEXTURE := "res://world/textures/rock023_alb_ht.png"

const LOOK_COLORS := {
	Look.SELECTED: Color(0.45, 0.75, 1.0, 0.3),
	Look.PREVIEW: Color(0.3, 1.0, 0.4, 0.4),
	Look.BAD: Color(1.0, 0.15, 0.1, 0.55),
}

static var _materials := {}
static var _overlays := {}
static var _physics := {}

var shape := Shape.BOX
var size := Vector3(2.0, 1.0, 2.0)
var stuff := Stuff.WOOD
var color := 1
var fixed := true
## Where it was built: position, turn about the vertical (degrees), and tilt about its X axis.
var home_position := Vector3.ZERO
var home_yaw := 0.0
var home_tilt := 0.0

## Held still while being edited or placed, even if movable.
var held := false:
	set(value):
		held = value
		freeze = fixed or held
		if not freeze:
			sleeping = false

var _mesh := MeshInstance3D.new()
var _collision := CollisionShape3D.new()


func _init() -> void:
	collision_layer = LAYER
	collision_mask = MASK
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	add_child(_mesh)
	add_child(_collision)


## Makes mesh, collision, mass and material match the settings.
func rebuild() -> void:
	size = clamp_size(shape, size)
	var parts := _make_mesh_and_shape()
	_mesh.mesh = parts[0]
	_collision.shape = parts[1]
	_mesh.material_override = get_material(stuff, color)
	mass = clampf(DENSITY[stuff] * get_volume(), 1.0, MAX_MASS)
	physics_material_override = _get_physics_material(stuff)
	continuous_cd = minf(minf(size.x, size.y), size.z) < CCD_BELOW
	freeze = fixed or held


func set_look(look: Look) -> void:
	_mesh.material_overlay = _get_overlay(look) if look != Look.NORMAL else null


static func _get_overlay(look: Look) -> StandardMaterial3D:
	if not _overlays.has(look):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = LOOK_COLORS[look]
		_overlays[look] = material
	return _overlays[look]


func get_collision() -> CollisionShape3D:
	return _collision


## The transform it was built with.
func get_home() -> Transform3D:
	return Transform3D(make_basis(home_yaw, home_tilt), home_position)


static func make_basis(yaw: float, tilt: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, deg_to_rad(tilt))


## Whether the car has pushed it away from where it was built.
func is_moved() -> bool:
	var home := get_home()
	return global_position.distance_to(home.origin) > 0.02 \
			or not global_basis.is_equal_approx(home.basis)


## Back to where it was built, at rest.
func go_home() -> void:
	global_transform = get_home()
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


func get_ground() -> WheelGround.Ground:
	return GROUND[stuff]


func get_volume() -> float:
	match shape:
		Shape.WEDGE:
			return size.x * size.y * size.z / 2.0
		Shape.SPHERE:
			return PI / 6.0 * pow(size.x, 3.0)
		Shape.CYLINDER:
			return PI / 4.0 * size.x * size.x * size.z
		Shape.HALF_CYLINDER:
			return PI / 8.0 * size.x * size.x * size.z
	return size.x * size.y * size.z


## The highest point of what is drawn.
func get_top() -> float:
	return (global_transform * _mesh.get_aabb()).end.y


## Half of its height along the world's vertical, at the given rotation.
func get_half_height(basis: Basis) -> float:
	if shape == Shape.SPHERE:
		return size.x / 2.0
	var half := size / 2.0
	return absf(basis.x.y) * half.x + absf(basis.y.y) * half.y + absf(basis.z.y) * half.z


## Sizes that the shape can have: round shapes keep their proportions.
static func clamp_size(kind: Shape, wanted: Vector3) -> Vector3:
	var s := (wanted / STEP).round() * STEP
	s = s.clamp(Vector3.ONE * MIN_SIZE, Vector3.ONE * MAX_SIZE)
	match kind:
		Shape.SPHERE:
			s = Vector3.ONE * s.x
		Shape.CYLINDER:
			s.y = s.x
		Shape.HALF_CYLINDER:
			# The height is half the diameter, so the diameter goes in steps of 0.5 m.
			s.x = maxf(roundf(s.x / (STEP * 2.0)) * STEP * 2.0, STEP * 2.0)
			s.y = s.x / 2.0
	return s


func to_data() -> Dictionary:
	var data := {
		"shape": SHAPE_KEYS[shape],
		"size": [size.x, size.y, size.z],
		"material": STUFF_KEYS[stuff],
		"color": color,
		"fixed": fixed,
		"home": [home_position.x, home_position.y, home_position.z, home_yaw, home_tilt],
	}
	if not fixed and is_moved():
		var q := global_basis.get_rotation_quaternion()
		var p := global_position
		data["now"] = [p.x, p.y, p.z, q.x, q.y, q.z, q.w]
	return data


## Reads what to_data() wrote; returns null for data it cannot use.
static func from_data(data: Dictionary) -> BuiltObject:
	var object := BuiltObject.new()
	object.shape = maxi(SHAPE_KEYS.find(str(data.get("shape", ""))), 0) as Shape
	object.stuff = maxi(STUFF_KEYS.find(str(data.get("material", ""))), 0) as Stuff
	var s: Array = data.get("size", [])
	if s.size() == 3:
		object.size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	object.color = clampi(int(data.get("color", 0)), 0, COLORS.size() - 1)
	object.fixed = bool(data.get("fixed", true))
	var home: Array = data.get("home", [])
	if home.size() != 5:
		object.free()
		return null
	object.home_position = Vector3(float(home[0]), float(home[1]), float(home[2]))
	object.home_yaw = float(home[3])
	object.home_tilt = float(home[4])
	object.rebuild()
	object.transform = object.get_home()
	var now: Array = data.get("now", [])
	if now.size() == 7 and not object.fixed:
		var q := Quaternion(float(now[3]), float(now[4]), float(now[5]), float(now[6])).normalized()
		object.transform = Transform3D(Basis(q), Vector3(float(now[0]), float(now[1]), float(now[2])))
	return object


## Shared by all objects of the same material and colour, so that many stay cheap.
static func get_material(kind: Stuff, color_index: int) -> StandardMaterial3D:
	var key := kind * 100 + color_index
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = COLORS[color_index]
	material.roughness = ROUGHNESS[kind]
	if kind == Stuff.STONE:
		material.albedo_texture = load(STONE_TEXTURE)
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * 0.35
		material.albedo_color = COLORS[color_index].lightened(0.25)
	elif kind == Stuff.RUBBER:
		material.metallic_specular = 0.7
	_materials[key] = material
	return material


static func _get_physics_material(kind: Stuff) -> PhysicsMaterial:
	if not _physics.has(kind):
		var material := PhysicsMaterial.new()
		material.friction = FRICTION[kind]
		material.bounce = BOUNCE[kind]
		_physics[kind] = material
	return _physics[kind]


## [Mesh, Shape3D] for the current shape and size.
func _make_mesh_and_shape() -> Array:
	var half := size / 2.0
	_collision.basis = Basis()
	match shape:
		Shape.WEDGE:
			# Flat on the ground, rising towards +Z.
			var points := PackedVector3Array([
				Vector3(-half.x, -half.y, -half.z), Vector3(half.x, -half.y, -half.z),
				Vector3(half.x, -half.y, half.z), Vector3(-half.x, -half.y, half.z),
				Vector3(-half.x, half.y, half.z), Vector3(half.x, half.y, half.z)])
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			_quad(tool, points[0], points[1], points[2], points[3])  # bottom
			_quad(tool, points[0], points[4], points[5], points[1])  # slope
			_quad(tool, points[3], points[2], points[5], points[4])  # back
			_triangle(tool, points[0], points[3], points[4])  # left side
			_triangle(tool, points[1], points[5], points[2])  # right side
			return [tool.commit(), _convex(points)]
		Shape.SPHERE:
			var mesh := SphereMesh.new()
			mesh.radius = half.x
			mesh.height = size.x
			mesh.radial_segments = ROUND_STEPS
			mesh.rings = ROUND_STEPS / 2
			var sphere := SphereShape3D.new()
			sphere.radius = half.x
			return [mesh, sphere]
		Shape.CYLINDER, Shape.HALF_CYLINDER:
			return _make_round(shape == Shape.HALF_CYLINDER)
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	var box := BoxShape3D.new()
	box.size = size
	return [box_mesh, box]


## A cylinder lying along Z, or its upper half with the flat side down.
func _make_round(half_only: bool) -> Array:
	var radius := size.x / 2.0
	var half_length := size.z / 2.0
	# The middle of the box: the axis of a half cylinder lies at its bottom.
	var axis_y := -size.y / 2.0 if half_only else 0.0
	var steps := ROUND_STEPS / 2 if half_only else ROUND_STEPS
	var arc := PI if half_only else TAU
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim: Array[Vector2] = []
	for i in steps + 1:
		var angle := arc * i / steps
		rim.append(Vector2(cos(angle), sin(angle)))
	var hull := PackedVector3Array()
	for i in steps:
		var a := rim[i]
		var b := rim[i + 1]
		var pa := Vector3(a.x * radius, axis_y + a.y * radius, 0.0)
		var pb := Vector3(b.x * radius, axis_y + b.y * radius, 0.0)
		var na := Vector3(a.x, a.y, 0.0)
		var nb := Vector3(b.x, b.y, 0.0)
		var front := Vector3(0, 0, half_length)
		# Round surface with smooth normals.
		# Clockwise seen from outside, which Godot draws as the front.
		for v: Array in [[pa - front, na], [pb + front, nb], [pb - front, nb],
				[pa - front, na], [pa + front, na], [pb + front, nb]]:
			tool.set_normal(v[1])
			tool.add_vertex(v[0])
		# Ends.
		var middle := Vector3(0.0, axis_y, 0.0)
		_triangle(tool, middle + front, pa + front, pb + front)
		_triangle(tool, middle - front, pb - front, pa - front)
		hull.append(pa - front)
		hull.append(pa + front)
	var last := Vector3(rim[steps].x * radius, axis_y + rim[steps].y * radius, 0.0)
	hull.append(last - Vector3(0, 0, half_length))
	hull.append(last + Vector3(0, 0, half_length))
	if half_only:
		_quad(tool, Vector3(-radius, axis_y, -half_length), Vector3(radius, axis_y, -half_length),
				Vector3(radius, axis_y, half_length), Vector3(-radius, axis_y, half_length))
		return [tool.commit(), _convex(hull)]
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = size.z
	# The shape stands along Y; this one lies along Z.
	_collision.basis = Basis(Vector3.RIGHT, PI / 2.0)
	return [tool.commit(), cylinder]


static func _convex(points: PackedVector3Array) -> ConvexPolygonShape3D:
	var convex := ConvexPolygonShape3D.new()
	convex.points = points
	return convex


## Give the corners counter-clockwise seen from outside; Godot draws clockwise ones as
## the front, so they are added the other way round.
static func _triangle(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	for v in [a, c, b]:
		tool.set_normal(normal)
		tool.add_vertex(v)


static func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_triangle(tool, a, b, c)
	_triangle(tool, a, c, d)
