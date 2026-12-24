extends SceneTree
## Makes the plants and rocks of the Dino-Savanne, in the simple style of the other trees:
##   $G --headless --path . -s tools/savanna/make_plants.gd
## Each is a scene in world/savanna/plants/ whose colours are surfaces of one mesh, as
## TreeBatches needs it. Trunks are on layer 2 (trees); boulders and termite mounds also on
## layer 1 (ground), so that the camera and the ball respect them. Bushes are not solid.

const FOLDER := "res://world/savanna/plants"
const BARK := Color(0.36, 0.29, 0.23)
const ACACIA := Color(0.36, 0.42, 0.17)
const DRY := Color(0.52, 0.47, 0.24)
const JUNGLE := Color(0.13, 0.31, 0.11)
const FRESH := Color(0.27, 0.45, 0.15)
const STONE := Color(0.56, 0.4, 0.31)
const LAVA_STONE := Color(0.17, 0.155, 0.16)
const EARTH := Color(0.52, 0.33, 0.22)

var _random := RandomNumberGenerator.new()
var _tools: Dictionary[Color, SurfaceTool] = {}
var _shapes: Array[Array] = []


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for i in 2:
		_begin(10 + i)
		_acacia(1.0 + 0.15 * i)
		_save("acacia_%d" % (i + 1), 2)
	_begin(20)
	_baobab()
	_save("baobab", 2)
	_begin(30)
	_palm()
	_save("palm", 2)
	for i in 2:
		_begin(40 + i)
		_jungle_tree()
		_save("jungle_tree_%d" % (i + 1), 2)
	_begin(50)
	_fern()
	_save("fern", 0)
	_begin(60)
	_bush(DRY, 26, 60)
	_save("dry_bush", 0)
	_begin(61)
	_bush(FRESH, 18, 95)
	_save("green_bush", 0)
	for i in 3:
		_begin(70 + i)
		_boulder(STONE)
		_save("boulder_%d" % (i + 1), 3)
	_begin(71)
	_boulder(LAVA_STONE)
	_save("lava_boulder", 3)
	_begin(80)
	_termite_mound()
	_save("termite_mound", 3)
	quit()


func _begin(number: int) -> void:
	_random.seed = number
	_tools.clear()
	_shapes.clear()


func _save(title: String, layer: int) -> void:
	var mesh := ArrayMesh.new()
	var triangles := 0
	for color in _tools:
		var part := _tools[color]
		part.index()
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 1.0
		part.set_material(material)
		part.commit(mesh)
		triangles += mesh.surface_get_array_index_len(mesh.get_surface_count() - 1) / 3
	var body := StaticBody3D.new()
	body.name = title.to_pascal_case()
	body.collision_layer = layer
	body.collision_mask = 0
	for entry in _shapes:
		var shape := CollisionShape3D.new()
		shape.shape = entry[0]
		shape.transform = entry[1]
		body.add_child(shape, true)
		shape.owner = body
	var instance := MeshInstance3D.new()
	instance.name = "Mesh"
	instance.mesh = mesh
	body.add_child(instance)
	instance.owner = body
	var scene := PackedScene.new()
	scene.pack(body)
	ResourceSaver.save(scene, FOLDER.path_join(title + ".scn"), ResourceSaver.FLAG_COMPRESS)
	print("%-14s %4d triangles" % [title, triangles])
	body.free()


func _acacia(size: float) -> void:
	var fork := Vector3(0.25, 2.3, 0.1) * size
	_tube([Vector3(0, -0.4, 0), Vector3(0.05, 1.0, 0) * size, fork], [0.36, 0.26, 0.22], BARK)
	var arms := 4
	for i in arms:
		var angle := TAU * i / arms + _random.randf_range(-0.4, 0.4)
		var out := Vector3(cos(angle), 0, sin(angle))
		var reach := _random.randf_range(1.9, 2.9) * size
		var tip := fork + out * reach + Vector3.UP * _random.randf_range(2.5, 3.3) * size
		_tube([fork, fork + out * reach * 0.45 + Vector3.UP * 1.3 * size, tip], [0.17, 0.12, 0.07], BARK)
		_blob(tip + Vector3.UP * 0.15, Vector3(2.3, 0.55, 2.0) * size * _random.randf_range(0.85, 1.15), ACACIA if i % 2 else ACACIA.lightened(0.07), 0.35)
	_blob(fork + Vector3.UP * 3.6 * size, Vector3(2.2, 0.6, 2.2) * size, ACACIA.lightened(0.07), 0.35)
	_solid_trunk(0.32, 4.0)


func _baobab() -> void:
	_tube([Vector3(0, -0.5, 0), Vector3(0, 0.8, 0), Vector3(0.1, 4.0, 0), Vector3(0, 6.6, 0.1), Vector3(0, 7.3, 0.1)], [1.9, 1.6, 1.45, 1.15, 0.7], Color(0.47, 0.38, 0.32), 9)
	for i in 7:
		var angle := TAU * i / 7.0 + _random.randf_range(-0.3, 0.3)
		var out := Vector3(cos(angle), 0, sin(angle))
		var from := Vector3(0, 6.5, 0) + out * 0.6
		var middle := from + out * 1.5 + Vector3.UP * _random.randf_range(0.7, 1.3)
		var tip := middle + out * _random.randf_range(0.7, 1.4) + Vector3.UP * _random.randf_range(0.8, 1.6)
		_tube([from, middle, tip], [0.42, 0.24, 0.08], Color(0.47, 0.38, 0.32))
		_blob(tip, Vector3(1.0, 0.55, 1.0) * _random.randf_range(0.8, 1.2), ACACIA.lightened(0.04), 0.3)
	_solid_trunk(1.6, 6.5)


func _palm() -> void:
	var top := Vector3(1.1, 7.2, 0.2)
	_tube([Vector3(0, -0.4, 0), Vector3(0.15, 2.4, 0), Vector3(0.55, 5.0, 0.1), top], [0.3, 0.2, 0.17, 0.15], Color(0.45, 0.36, 0.26))
	for i in 10:
		var angle := TAU * i / 10.0 + _random.randf_range(-0.2, 0.2)
		_frond(top, angle, _random.randf_range(2.6, 3.3), _random.randf_range(0.4, 1.3), 0.42, FRESH if i % 2 else FRESH.darkened(0.15))
	_solid_trunk(0.26, 4.0)


func _jungle_tree() -> void:
	var height := _random.randf_range(8.0, 10.0)
	_tube([Vector3(0, -0.5, 0), Vector3(0.1, 0.9, 0), Vector3(0, height * 0.6, 0.2), Vector3(0.2, height, 0)], [0.75, 0.36, 0.28, 0.16], BARK.darkened(0.15))
	for i in 5:
		var angle := TAU * i / 5.0 + _random.randf_range(-0.3, 0.3)
		var out := Vector3(cos(angle), 0, sin(angle)) * _random.randf_range(1.5, 2.3)
		_blob(Vector3(0, height - _random.randf_range(0.0, 2.2), 0) + out, Vector3(2.3, 1.4, 2.3) * _random.randf_range(0.8, 1.15), JUNGLE if i % 2 else JUNGLE.lightened(0.08), 0.3)
	_blob(Vector3(0.1, height + 1.0, 0), Vector3(2.4, 1.5, 2.4), JUNGLE.lightened(0.08), 0.3)
	_solid_trunk(0.4, 5.0)


func _fern() -> void:
	for i in 9:
		_frond(Vector3(0, 0.05, 0), TAU * i / 9.0 + _random.randf_range(-0.2, 0.2), _random.randf_range(1.1, 1.6), _random.randf_range(0.9, 1.7), 0.24, FRESH if i % 2 else JUNGLE.lightened(0.05))


## Bare twigs with loose leaves. Cars drive through bushes, so they must not look like rocks:
## as smooth lumps they did.
func _bush(color: Color, twigs: int, leaves: int) -> void:
	var tips: Array[Vector3] = []
	for i in twigs:
		var angle := TAU * i / twigs + _random.randf_range(-0.25, 0.25)
		var steep := _random.randf_range(0.25, 1.35)
		var way := Vector3(cos(angle) * cos(steep), sin(steep), sin(angle) * cos(steep))
		var from := Vector3(cos(angle) * 0.25, -0.1, sin(angle) * 0.25)
		var tip := from + way * _random.randf_range(1.15, 1.65)
		_tube([from, from.lerp(tip, 0.5) + Vector3.UP * 0.12, tip], [0.05, 0.035, 0.012], BARK.lightened(0.12), 3)
		tips.append(tip)
	for i in leaves:
		var tip := tips[i % twigs]
		var at := tip * _random.randf_range(0.6, 1.0) + Vector3(_random.randf_range(-0.2, 0.2), _random.randf_range(-0.05, 0.2), _random.randf_range(-0.2, 0.2))
		var out := (tip + Vector3(_random.randf_range(-0.9, 0.9), _random.randf_range(-0.3, 0.9), _random.randf_range(-0.9, 0.9))).normalized()
		var side := out.cross(Vector3(_random.randf_range(-0.5, 0.5), 1.0, _random.randf_range(-0.5, 0.5))).normalized() * _random.randf_range(0.1, 0.16)
		var length := _random.randf_range(0.36, 0.58)
		var middle := at + out * length * 0.45
		var end := at + out * length
		var shade: Color = [color, color.darkened(0.14), color.lightened(0.1)][i % 3]
		for face: Array in [[at, middle + side, end], [at, end, middle - side]]:
			_triangle(shade, face[0], face[1], face[2])
			_triangle(shade, face[0], face[2], face[1])


## About 2 m across; the scene makes them bigger.
func _boulder(color: Color) -> void:
	var corners := _blob(Vector3(0, 0.45, 0), Vector3(1.15, 0.85, 0.95), color, 0.0, 0.3)
	var shape := ConvexPolygonShape3D.new()
	shape.points = corners
	_shapes.append([shape, Transform3D()])


func _termite_mound() -> void:
	_tube([Vector3(0, -0.3, 0), Vector3(0.05, 0.6, 0), Vector3(-0.05, 1.7, 0.05), Vector3(0.05, 2.6, 0)], [0.9, 0.7, 0.4, 0.08], EARTH, 7)
	_tube([Vector3(0.5, -0.2, 0.3), Vector3(0.55, 0.8, 0.35), Vector3(0.5, 1.4, 0.35)], [0.45, 0.3, 0.06], EARTH.darkened(0.08), 6)
	var shape := ConvexPolygonShape3D.new()
	var points := PackedVector3Array([Vector3(0, 2.6, 0)])
	for i in 8:
		points.append(Vector3(cos(TAU * i / 8), 0, sin(TAU * i / 8)) * 0.8)
	shape.points = points
	_shapes.append([shape, Transform3D()])


func _solid_trunk(radius: float, height: float) -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	_shapes.append([shape, Transform3D(Basis(), Vector3.UP * (height / 2.0 - 0.3))])


func _triangle(color: Color, a: Vector3, b: Vector3, c: Vector3) -> void:
	if color not in _tools:
		_tools[color] = SurfaceTool.new()
		_tools[color].begin(Mesh.PRIMITIVE_TRIANGLES)
	var normal := (c - a).cross(b - a).normalized()
	for corner: Vector3 in [a, b, c]:
		_tools[color].set_normal(normal)
		_tools[color].add_vertex(corner)


func _tube(points: Array, radii: Array, color: Color, sides := 6) -> void:
	var rings: Array[PackedVector3Array] = []
	for i in points.size():
		var along: Vector3 = (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		var x := along.cross(Vector3.BACK if absf(along.z) < 0.8 else Vector3.RIGHT).normalized()
		var y := along.cross(x)
		var ring := PackedVector3Array()
		for k in sides:
			ring.append(points[i] + (x * cos(TAU * k / sides) + y * sin(TAU * k / sides)) * radii[i])
		rings.append(ring)
	for i in rings.size() - 1:
		for k in sides:
			var n := (k + 1) % sides
			_triangle(color, rings[i][k], rings[i + 1][k], rings[i][n])
			_triangle(color, rings[i][n], rings[i + 1][k], rings[i + 1][n])


## A rounded, uneven lump with flat faces. `flat` cuts its underside off, 0 to 1.
func _blob(middle: Vector3, radii: Vector3, color: Color, flat: float, uneven := 0.16) -> PackedVector3Array:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	var arrays := sphere.get_mesh_arrays()
	var moved: Dictionary[Vector3i, Vector3] = {}
	var corners := PackedVector3Array()
	for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		var key := Vector3i((vertex * 100.0).round())
		if key not in moved:
			var place := vertex * (1.0 + _random.randf_range(-uneven, uneven))
			place.y = maxf(place.y, -1.0 + flat)
			moved[key] = middle + place * radii
			corners.append(moved[key])
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in range(0, indices.size(), 3):
		var t: Array[Vector3] = []
		for k in 3:
			t.append(moved[Vector3i((arrays[Mesh.ARRAY_VERTEX][indices[i + k]] * 100.0).round())])
		if (t[1] - t[0]).cross(t[2] - t[0]).length() > 0.0001:
			_triangle(color, t[0], t[1], t[2])
	return corners


## An arching leaf, folded along its middle, seen from both sides.
func _frond(from: Vector3, angle: float, length: float, lift: float, width: float, color: Color) -> void:
	var out := Vector3(cos(angle), 0, sin(angle))
	var side := Vector3(-out.z, 0, out.x)
	var before: Array[Vector3] = []
	for i in 5:
		var t := i / 4.0
		var middle := from + out * length * t + Vector3.UP * (lift * 2.4 * t - (lift * 1.6 + length * 0.55) * t * t)
		var half := width * [0.25, 1.0, 0.95, 0.6, 0.02][i] as float
		var now: Array[Vector3] = [middle - side * half - Vector3.UP * half * 0.5, middle, middle + side * half - Vector3.UP * half * 0.5]
		if before:
			for k in 2:
				for quad: Array in [[before[k], now[k], before[k + 1]], [before[k + 1], now[k], now[k + 1]]]:
					_triangle(color, quad[0], quad[1], quad[2])
					_triangle(color, quad[0], quad[2], quad[1])
		before = now
