class_name BuiltObject
extends RigidBody3D
## One object of a player's Bauwerk: a basic shape with free sizes, a material and a colour.
## Builds its mesh and its single collision shape from these. "Fest" (fixed) objects are
## frozen static bodies; the others move like any physics body.
## Its origin is the middle of its box; `size` is width (X), height (Y) and length (Z).

enum Shape { BOX, WEDGE, RAMP, SPHERE, CYLINDER, HILL }
enum Stuff { FOAM, WOOD, STONE, RUBBER }
## How it is shown in build mode.
enum Look { NORMAL, SELECTED, BAD }

## Shown to the player.
const SHAPE_NAMES: Array[String] = ["Quader", "Keil", "Schanze", "Kugel", "Zylinder", "Hügel"]
const STUFF_NAMES: Array[String] = ["Schaumstoff", "Holz", "Stein", "Gummi"]
## Names in the saved files; never change them.
const SHAPE_KEYS: Array[String] = ["box", "wedge", "ramp", "sphere", "cylinder", "hill"]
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
## Steps of the ramp's curve; its straight part is one more.
const RAMP_STEPS := 12
## The highest ramp, compared with its depth: a lip of 30°.
const RAMP_MAX_HEIGHT := 0.375
## Collision layers: the ground's; collides with ground, trees, traffic and the ball.
## Also on layer 6, which nothing else uses, so that building can look for objects alone.
const LAYER := 1 | 32
const OBJECT_LAYER := 32
const MASK := 1 | 2 | 4 | 8

## What a turbo adds to a car's speed, in km/h; the first is none.
const TURBOS: Array[int] = [0, 10, 20, 40]
const TURBO_COLORS: Array[Color] = [Color.BLACK, Color(1.0, 0.85, 0.2), Color(1.0, 0.5, 0.08), Color(1.0, 0.15, 0.3)]
const TURBO_SHADER := preload("res://world/building/turbo.gdshader")

const STONE_TEXTURE := "res://world/textures/rock023_alb_ht.png"

const LOOK_COLORS := {
	Look.SELECTED: Color(0.45, 0.75, 1.0, 0.3),
	Look.BAD: Color(1.0, 0.15, 0.1, 0.55),
}

static var _materials := {}
static var _see_through := {}
static var _overlays := {}
static var _physics := {}

var shape := Shape.BOX
var size := Vector3(2.0, 1.0, 2.0)
var stuff := Stuff.WOOD
var color := 1
var fixed := true
## One of TURBOS. Works only while it is fixed; see Turbo.
var turbo := 0
## Where it was built: position, turn about the vertical (degrees), and tilt about its X axis.
var home_position := Vector3.ZERO
var home_yaw := 0.0
var home_tilt := 0.0

## Its name in a common Bauwerk (BuildShare), or "".
var part := ""
## It came from another player while a car is here: see-through and not solid until there is room.
var waiting := false:
	set(value):
		waiting = value
		freeze = fixed or held or waiting
		collision_layer = OBJECT_LAYER if waiting else LAYER
		_update_material()

## Held still while being edited or placed, even if movable.
var held := false:
	set(value):
		held = value
		freeze = fixed or held or waiting
		if not freeze:
			sleeping = false

var _mesh := MeshInstance3D.new()
var _collision := CollisionShape3D.new()
## The arrows of a turbo, or null.
var _arrows: MeshInstance3D
## Further convex pieces of a shape that is not convex (the ramp).
var _more_collisions: Array[CollisionShape3D] = []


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
	var shapes: Array = parts[1] if parts[1] is Array else [parts[1]]
	_collision.shape = shapes[0]
	while _more_collisions.size() < shapes.size() - 1:
		var piece := CollisionShape3D.new()
		add_child(piece)
		_more_collisions.append(piece)
	while _more_collisions.size() > shapes.size() - 1:
		_more_collisions.pop_back().free()
	for i in _more_collisions.size():
		_more_collisions[i].shape = shapes[i + 1]
	_update_material()
	mass = clampf(DENSITY[stuff] * get_volume(), 1.0, MAX_MASS)
	physics_material_override = _get_physics_material(stuff)
	continuous_cd = minf(minf(size.x, size.y), size.z) < CCD_BELOW
	freeze = fixed or held or waiting
	_update_arrows()


func _update_material() -> void:
	var material := get_material(stuff, color)
	if waiting:
		if not _see_through.has(material):
			var copy := material.duplicate() as StandardMaterial3D
			copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			copy.albedo_color.a = 0.4
			_see_through[material] = copy
		material = _see_through[material]
	_mesh.material_override = material


## Becomes the object that the data describe, where it was built.
func become(data: Dictionary) -> void:
	var other := from_data(data)
	if other == null:
		return
	for property: String in ["shape", "size", "stuff", "color", "fixed", "turbo", "home_position", "home_yaw", "home_tilt"]:
		set(property, other.get(property))
	other.free()
	rebuild()
	go_home()


## Whether this kind of object can have a turbo: it needs a way up or along.
func can_have_turbo() -> bool:
	return fixed and shape in [Shape.BOX, Shape.WEDGE, Shape.RAMP]


func has_turbo() -> bool:
	return turbo > 0 and can_have_turbo()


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


## Its collision shapes: one convex shape, or several for the ramp.
func get_collisions() -> Array[CollisionShape3D]:
	var list: Array[CollisionShape3D] = [_collision]
	list.append_array(_more_collisions)
	return list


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
		Shape.RAMP:
			var profile := ramp_profile(size.z, size.y)
			profile.append(Vector2(size.z / 2.0, -size.y / 2.0))
			return absf(_area(profile)) * size.x
		Shape.SPHERE:
			return PI / 6.0 * pow(size.x, 3.0)
		Shape.CYLINDER:
			return PI / 4.0 * size.x * size.x * size.z
		Shape.HILL:
			var arc := _get_arc()
			return arc.radius * arc.radius / 2.0 * (2.0 * arc.angle - sin(2.0 * arc.angle)) * size.x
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
		Shape.RAMP:
			# The lip gets steeper with the height. Above 30° (3/8 of the depth) the front of the
			# fire engine caught on the slope before its wheels climbed it.
			s.z = maxf(s.z, STEP * 3.0)
			s.y = minf(s.y, floorf(s.z * RAMP_MAX_HEIGHT / STEP) * STEP)
		Shape.HILL:
			# A slice of a circle: at most half as high as it is deep, which is a half cylinder.
			s.z = maxf(s.z, STEP * 2.0)
			s.y = minf(s.y, floorf(s.z / 2.0 / STEP) * STEP)
	return s


func to_data() -> Dictionary:
	var data := to_shared_data()
	if not fixed and is_moved():
		var q := global_basis.get_rotation_quaternion()
		var p := global_position
		data["now"] = [p.x, p.y, p.z, q.x, q.y, q.z, q.w]
	return data


## What players share of it: how it was built. Where a movable one is now, PartsShare looks after.
func to_shared_data() -> Dictionary:
	var data := {
		"shape": SHAPE_KEYS[shape],
		"size": [size.x, size.y, size.z],
		"material": STUFF_KEYS[stuff],
		"color": color,
		"fixed": fixed,
		"home": [home_position.x, home_position.y, home_position.z, home_yaw, home_tilt],
	}
	if turbo > 0:
		data["turbo"] = turbo
	return data


## What another device sent, as to_data() writes it, or {} if it is not a part that can be shared.
static func check_data(data: Dictionary) -> Dictionary:
	if not data.get("shape") is String or not data.get("material") is String \
			or data.shape not in SHAPE_KEYS or data.material not in STUFF_KEYS \
			or not data.get("color") is float or not _are_numbers(data.get("size"), 3) or not _are_numbers(data.get("home"), 5) \
			or not data.get("turbo", 0.0) is float or not data.get("fixed") is bool:
		return {}
	var checked := {"shape": data.shape, "material": data.material, "color": clampf(data.color, 0.0, COLORS.size() - 1.0),
			"size": data.size, "home": data.home, "fixed": bool(data.fixed)}
	if data.has("turbo"):
		checked.turbo = clampf(data.turbo, 0.0, 1000.0)
	return checked


static func _are_numbers(list: Variant, count: int) -> bool:
	return list is Array and list.size() == count \
			and list.all(func(value: Variant) -> bool: return value is float and absf(value) < 10000.0)


## Reads what to_data() wrote; returns null for data it cannot use.
static func from_data(data: Dictionary) -> BuiltObject:
	var object := BuiltObject.new()
	object.shape = maxi(SHAPE_KEYS.find(str(data.get("shape", ""))), 0) as Shape
	# Before the hill, its highest form was a half cylinder lying along Z.
	var half_cylinder := str(data.get("shape", "")) == "half_cylinder"
	if half_cylinder:
		object.shape = Shape.HILL
	object.stuff = maxi(STUFF_KEYS.find(str(data.get("material", ""))), 0) as Stuff
	var s: Array = data.get("size", [])
	if s.size() == 3:
		object.size = Vector3(float(s[0]), float(s[1]), float(s[2]))
	object.color = clampi(int(data.get("color", 0)), 0, COLORS.size() - 1)
	object.fixed = bool(data.get("fixed", true))
	object.turbo = int(data.get("turbo", 0))
	if object.turbo not in TURBOS:
		object.turbo = 0
	var home: Array = data.get("home", [])
	if home.size() != 5:
		object.free()
		return null
	object.home_position = Vector3(float(home[0]), float(home[1]), float(home[2]))
	object.home_yaw = float(home[3])
	object.home_tilt = float(home[4])
	if half_cylinder:
		# Its axis becomes the ridge, which runs along X: turned a quarter, it stands as
		# before. (A tilt would now turn it about the other axis; none was used.)
		object.size = Vector3(object.size.z, object.size.y, object.size.x)
		object.home_yaw = wrapf(object.home_yaw + 90.0, -180.0, 180.0)
	object.rebuild()
	object.transform = object.get_home()
	var now: Array = data.get("now", [])
	if now.size() == 7 and not object.fixed:
		var q := Quaternion(float(now[3]), float(now[4]), float(now[5]), float(now[6])).normalized()
		var basis := Basis(q) * (Basis(Vector3.UP, PI / 2.0) if half_cylinder else Basis())
		object.transform = Transform3D(basis, Vector3(float(now[0]), float(now[1]), float(now[2])))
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
		Shape.RAMP:
			return _make_ramp()
		Shape.SPHERE:
			var mesh := SphereMesh.new()
			mesh.radius = half.x
			mesh.height = size.x
			mesh.radial_segments = ROUND_STEPS
			mesh.rings = ROUND_STEPS / 2
			var sphere := SphereShape3D.new()
			sphere.radius = half.x
			return [mesh, sphere]
		Shape.CYLINDER:
			return _make_cylinder()
		Shape.HILL:
			return _make_hill()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	var box := BoxShape3D.new()
	box.size = size
	return [box_mesh, box]


## Arrows along the top, towards +Z: up the wedge and the ramp.
func _update_arrows() -> void:
	if not has_turbo():
		if _arrows:
			_arrows.queue_free()
			_arrows = null
		return
	if _arrows == null:
		_arrows = MeshInstance3D.new()
		_arrows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_arrows)
	var profile := PackedVector2Array([Vector2(-size.z, size.y) / 2.0, Vector2(size.z, size.y) / 2.0])
	if shape == Shape.WEDGE:
		profile[0].y = -size.y / 2.0
	elif shape == Shape.RAMP:
		profile = ramp_profile(size.z, size.y)
	# A margin shows the object's own colour.
	var half := size.x / 2.0 - minf(0.15, size.x * 0.1)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var way := 0.0
	for i in profile.size() - 1:
		var step := profile[i + 1] - profile[i]
		var lift := Vector2(-step.y, step.x).normalized() * 0.015
		var a := profile[i] + lift
		var b := profile[i + 1] + lift
		for corner: Array in [[a, -1.0, way], [b, 1.0, way + step.length()], [b, -1.0, way + step.length()],
				[a, -1.0, way], [a, 1.0, way], [b, 1.0, way + step.length()]]:
			tool.set_normal(Vector3(0.0, lift.y, lift.x).normalized())
			tool.set_uv(Vector2(corner[1] * half, corner[2]))
			tool.add_vertex(Vector3(corner[1] * half, corner[0].y, corner[0].x))
		way += step.length()
	_arrows.mesh = tool.commit()
	var material := ShaderMaterial.new()
	material.shader = TURBO_SHADER
	material.set_shader_parameter(&"color", TURBO_COLORS[TURBOS.find(turbo)])
	material.set_shader_parameter(&"speed", 1.5 + turbo * 0.08)
	material.set_shader_parameter(&"reach", minf(half * 0.8, 1.2))
	_arrows.material_override = material


## A cylinder lying along Z.
func _make_cylinder() -> Array:
	var radius := size.x / 2.0
	var half_length := size.z / 2.0
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var front := Vector3(0, 0, half_length)
	for i in ROUND_STEPS:
		var a := Vector2.from_angle(TAU * i / ROUND_STEPS)
		var b := Vector2.from_angle(TAU * (i + 1) / ROUND_STEPS)
		var pa := Vector3(a.x, a.y, 0.0) * radius
		var pb := Vector3(b.x, b.y, 0.0) * radius
		_smooth_quad(tool, [pa - front, pb - front, pb + front, pa + front],
				[Vector3(a.x, a.y, 0.0), Vector3(b.x, b.y, 0.0), Vector3(b.x, b.y, 0.0), Vector3(a.x, a.y, 0.0)])
		_face(tool, [front, pa + front, pb + front], Vector3.BACK)
		_face(tool, [-front, pa - front, pb - front], Vector3.FORWARD)
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = size.z
	# The shape stands along Y; this one lies along Z.
	_collision.basis = Basis(Vector3.RIGHT, PI / 2.0)
	return [tool.commit(), cylinder]


## The circle that the top of a hill is part of: its radius, the height of its middle
## above the middle of the box, and the angle from the top to each end.
func _get_arc() -> Dictionary:
	var depth := size.z / 2.0
	var height := minf(size.y, depth)
	var radius := (depth * depth + height * height) / (2.0 * height)
	return {"radius": radius, "middle": size.y / 2.0 - radius, "angle": asin(clampf(depth / radius, 0.0, 1.0))}


## A hump: its profile along Z is a slice of a circle, flat side down; the ridge runs
## along X. At its greatest height, half its depth, it is a half cylinder.
func _make_hill() -> Array:
	var arc := _get_arc()
	var side := Vector3(size.x / 2.0, 0.0, 0.0)
	var bottom := -size.y / 2.0
	var steps := ROUND_STEPS / 2
	var profile: Array[Vector3] = []
	var normals: Array[Vector3] = []
	for i in steps + 1:
		var angle: float = lerpf(-arc.angle, arc.angle, float(i) / steps)
		normals.append(Vector3(0.0, cos(angle), sin(angle)))
		profile.append(Vector3(0.0, arc.middle + arc.radius * cos(angle), arc.radius * sin(angle)))
	# The ends lie exactly on the ground.
	profile[0].y = bottom
	profile[steps].y = bottom
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull := PackedVector3Array()
	for i in steps:
		_smooth_quad(tool, [profile[i] - side, profile[i + 1] - side, profile[i + 1] + side, profile[i] + side],
				[normals[i], normals[i + 1], normals[i + 1], normals[i]])
	for i in steps + 1:
		hull.append(profile[i] - side)
		hull.append(profile[i] + side)
	for end: float in [1.0, -1.0]:
		var ring: Array[Vector3] = []
		for point in profile:
			ring.append(point + side * end)
		_face(tool, ring, Vector3.RIGHT * end)
	var front := Vector3(0.0, bottom, size.z / 2.0)
	var back := Vector3(0.0, bottom, -size.z / 2.0)
	_face(tool, [front - side, front + side, back + side, back - side], Vector3.DOWN)
	return [tool.commit(), _convex(hull)]


## The top of a ramp seen from its side (Z, Y), from the front edge on the ground to the lip,
## in the middle of its box: curved like a circle over the first two thirds of its depth,
## then straight at the angle the curve ends in. A curved lip lets cars leave turning backwards.
static func ramp_profile(depth: float, height: float) -> PackedVector2Array:
	var angle := ramp_angle(depth, height)
	var radius := depth * 2.0 / 3.0 / sin(angle)
	var front := Vector2(-depth / 2.0, -height / 2.0)
	var points := PackedVector2Array()
	for i in RAMP_STEPS + 1:
		var a := angle * i / RAMP_STEPS
		points.append(front + Vector2(sin(a), 1.0 - cos(a)) * radius)
	points.append(Vector2(depth / 2.0, height / 2.0))
	return points


## The angle of the lip: the curve rises by tan(a/2) of its two thirds, the straight part by tan(a)
## of its third.
static func ramp_angle(depth: float, height: float) -> float:
	var low := 0.0
	var high := PI / 2.0 - 0.01
	for i in 40:
		var a := (low + high) / 2.0
		if depth * (2.0 / 3.0 * tan(a / 2.0) + tan(a) / 3.0) < height:
			low = a
		else:
			high = a
	return (low + high) / 2.0


## A ramp: a curved, then straight slope rising towards +Z, upright at the back like the wedge.
## Physics gets one convex column below each step of the slope.
func _make_ramp() -> Array:
	var profile := ramp_profile(size.z, size.y)
	var angle := ramp_angle(size.z, size.y)
	var side := Vector3(size.x / 2.0, 0.0, 0.0)
	var bottom := -size.y / 2.0
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shapes: Array = []
	for i in profile.size() - 1:
		var a := Vector3(0.0, profile[i].y, profile[i].x)
		var b := Vector3(0.0, profile[i + 1].y, profile[i + 1].x)
		var na := angle * mini(i, RAMP_STEPS) / RAMP_STEPS
		var nb := angle * mini(i + 1, RAMP_STEPS) / RAMP_STEPS
		var normal_a := Vector3(0.0, cos(na), -sin(na))
		var normal_b := Vector3(0.0, cos(nb), -sin(nb))
		_smooth_quad(tool, [a - side, b - side, b + side, a + side], [normal_a, normal_b, normal_b, normal_a])
		var a_low := Vector3(0.0, bottom, a.z)
		var b_low := Vector3(0.0, bottom, b.z)
		shapes.append(_convex(PackedVector3Array([a - side, a + side, b - side, b + side,
				a_low - side, a_low + side, b_low - side, b_low + side])))
	var back := Vector3(0.0, bottom, size.z / 2.0)
	var front := Vector3(0.0, bottom, -size.z / 2.0)
	for end: float in [1.0, -1.0]:
		# A fan from the bottom of the back stays below the slope, which curves upwards.
		var face: Array[Vector3] = [back + side * end]
		for point in profile:
			face.append(Vector3(0.0, point.y, point.x) + side * end)
		_face(tool, face, Vector3.RIGHT * end)
	var lip := Vector3(0.0, size.y / 2.0, size.z / 2.0)
	_face(tool, [back - side, back + side, lip + side, lip - side], Vector3.BACK)
	_face(tool, [front - side, front + side, back + side, back - side], Vector3.DOWN)
	return [tool.commit(), shapes]


static func _area(polygon: PackedVector2Array) -> float:
	var sum := 0.0
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		sum += a.x * b.y - b.x * a.y
	return sum / 2.0


## A flat polygon, drawn as a fan, facing `outwards`.
static func _face(tool: SurfaceTool, points: Array, outwards: Vector3) -> void:
	for i in range(1, points.size() - 1):
		var a: Vector3 = points[0]
		var b: Vector3 = points[i]
		var c: Vector3 = points[i + 1]
		if (b - a).cross(c - a).dot(outwards) < 0.0:
			var swap := b
			b = c
			c = swap
		_triangle(tool, a, b, c)


## A quad of a round surface with a normal per corner; its front is where the normals point.
static func _smooth_quad(tool: SurfaceTool, points: Array, normals: Array) -> void:
	var order := [0, 1, 2, 0, 2, 3]
	var outwards: Vector3 = normals[0] + normals[1] + normals[2] + normals[3]
	var a: Vector3 = points[0]
	if (points[1] - a).cross(points[2] - a).dot(outwards) > 0.0:
		# Counter-clockwise seen from outside; Godot draws clockwise ones as the front.
		order = [0, 2, 1, 0, 3, 2]
	for i in order:
		tool.set_normal(normals[i])
		tool.add_vertex(points[i])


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
