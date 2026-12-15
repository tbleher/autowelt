@tool
class_name CityBuilding
extends Node3D
## A building of the MegaCity, built when the level starts and in the editor.
## Either one of the kit's finished buildings, or assembled from its facade
## parts (2 m wide, one storey high) on all four sides. Its footprint is
## centred on the node; the front, with the door, faces +Z.

enum Style {
	## Red brick, dark shop fronts.
	BRICK,
	## Pale stone with mouldings.
	STONE,
	## Dark metal and large windows.
	METAL,
	## The kit's finished buildings; size settings are ignored.
	LARGE_MODEL,
	MEDIUM_MODEL,
	SMALL_MODEL,
}

const KIT := "res://world/megacity/kit/"
const MODULE := 2.0
const STOREY := 3.0
const MODELS := {
	Style.LARGE_MODEL: "Building_Large_2",
	Style.MEDIUM_MODEL: "Building_Medium_2_001",
	Style.SMALL_MODEL: "Building_Small_1",
}
## Facade parts per style. Each list of upper windows is a choice: one is
## picked per column, so that windows line up from floor to floor.
const PARTS := {
	Style.BRICK: {
		"shop": ["Metal_FirstFloor_Window", "Metal_FirstFloor_Window", "Metal_FirstFloor_Wall"],
		"door": ["DoorFrame_Metal_Single", "Door_2"],
		"windows": ["Brick_Window_Trim_Single", "Brick_Window_Square_Single"],
		"wall": "Brick_Plain_3",
		"cornice": "Cornice_Brick_Center",
		"corner": "Brick_Column_Small",
	},
	Style.STONE: {
		"shop": ["Trim_FirstFloor_Window_001", "Trim_FirstFloor_Window_001", "Trim_FirstFloor_Wall"],
		"door": ["DoorFrame_Trim", "Door_1"],
		"windows": ["Trim_Window"],
		"wall": "Trim_Plain_3",
		"cornice": "Cornice_Trim_Center",
		"corner": "Trim_Column_Center",
	},
	Style.METAL: {
		"shop": ["Metal_FirstFloor_Window", "Metal_FirstFloor_Window", "Metal_FirstFloor_Wall"],
		"door": ["DoorFrame_Metal_Single", "Door_3"],
		"windows": ["Metal_Window_Half", "Metal_FullWindow"],
		"wall": "Metal_Plain_3",
		"cornice": "Cornice_Metal_Center",
		"corner": "Metal_Column_Center",
	},
}
## The kit's windows have rooms behind them, drawn by a shader that only its
## paid version has; here they get pictures of rooms instead.
const ROOMS := {
	"MI_FakeInterior": "T_lit_interior_1.png",
	"MI_FakeInterior_1": "T_lit_interior_1.png",
	"MI_FakeInterior_2": "T_lit_interior_2.png",
	"MI_FakeInterior_3": "T_dark_interior.png",
	"MI_FakeInterior_4": "T_lit_interior_2.png",
}

## Beyond this distance a simpler version is shown: plain walls with pictures
## of rooms where the windows are.
const FAR_DISTANCE := 60.0
## Storeys drawn together. Each such band of a side has its own distance to the
## camera, so that the top of a tower gets simple while its foot is detailed.
const BAND := 4

@export var style := Style.BRICK:
	set(value):
		style = value
		_rebuild()
## Width along X, in facade parts of 2 m.
@export_range(2, 30, 1, "suffix:parts") var width := 8:
	set(value):
		width = value
		_rebuild()
## Depth along Z, in facade parts of 2 m.
@export_range(2, 30, 1, "suffix:parts") var depth := 7:
	set(value):
		depth = value
		_rebuild()
## Number of storeys of 3 m, including the ground floor.
@export_range(1, 40, 1) var floors := 6:
	set(value):
		floors = value
		_rebuild()
## Chooses windows and shop fronts; buildings with the same settings look alike.
@export var variant := 0:
	set(value):
		variant = value
		_rebuild()

## Meshes already built, by settings, shared by all buildings of the level.
static var _cache: Dictionary[String, Array] = {}
static var _parts: Dictionary[String, Mesh] = {}
static var _room_materials: Dictionary[String, StandardMaterial3D] = {}
static var _box: BoxMesh


func _ready() -> void:
	_rebuild()


## Size of the footprint and height, in metres.
func get_size() -> Vector3:
	if MODELS.has(style):
		var box := _model_box()
		return box.size
	return Vector3(width * MODULE, floors * STOREY, depth * MODULE)


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child in get_children():
		if child.has_meta("generated"):
			remove_child(child)
			child.queue_free()
	var box: AABB
	if MODELS.has(style):
		box = _model_box()
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = _part(MODELS[style])
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Centre the footprint on the node.
		mesh_instance.position = -Vector3(box.get_center().x, 0.0, box.get_center().z)
		box.position -= Vector3(box.get_center().x, 0.0, box.get_center().z)
		_add(mesh_instance)
	else:
		var batches := _built_batches()
		for multimesh: MultiMesh in batches[0]:
			var near := MultiMeshInstance3D.new()
			near.multimesh = multimesh
			near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			near.visibility_range_end = FAR_DISTANCE
			near.visibility_range_end_margin = 5.0
			_add(near)
		for multimesh: MultiMesh in batches[1]:
			var far := MultiMeshInstance3D.new()
			far.multimesh = multimesh
			far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			far.visibility_range_begin = FAR_DISTANCE
			far.visibility_range_begin_margin = 5.0
			_add(far)
		for multimesh: MultiMesh in batches[2]:
			var always := MultiMeshInstance3D.new()
			always.multimesh = multimesh
			always.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_add(always)
		var size := get_size()
		box = AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size)
	_add_collision(box)


func _add(node: Node) -> void:
	node.set_meta("generated", true)
	add_child(node)


func _add_collision(box: AABB) -> void:
	var body := GroundBody.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = box.size
	shape.position = box.get_center()
	body.add_child(shape)
	_add(body)
	# The shadow comes from a plain box: thousands of window parts would cost
	# far more to draw into the shadow map, and look the same from the street.
	var shadow := MeshInstance3D.new()
	shadow.mesh = _shadow_box()
	shadow.scale = box.size - Vector3(0.4, 0.2, 0.4)
	shadow.position = box.get_center() - Vector3(0.0, 0.1, 0.0)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_add(shadow)
	# Hides what is behind it from the renderer: most of a city is.
	var occluder := OccluderInstance3D.new()
	occluder.occluder = BoxOccluder3D.new()
	occluder.occluder.size = box.size - Vector3(1.0, 1.0, 1.0)
	occluder.position = box.get_center()
	_add(occluder)


func _model_box() -> AABB:
	var box := _part(MODELS[style]).get_aabb()
	box.size.y += box.position.y
	box.position.y = 0.0
	return box


## The parts of the near and of the far version, one batch per part.
func _built_batches() -> Array:
	var key := "%d %d %d %d %d" % [style, width, depth, floors, variant]
	if not _cache.has(key):
		_cache[key] = _assemble()
	return _cache[key]


## Puts the facade parts together, once with all details and once as seen
## from far away, and the roof, which looks the same from everywhere. Each kind
## of part in each band of storeys of a side is drawn in one batch.
func _assemble() -> Array:
	var parts: Dictionary = PARTS[style]
	var random := RandomNumberGenerator.new()
	random.seed = hash([style, width, depth, floors, variant])
	var pieces: Array = []  # [part name, transform, band]
	var roof: Array = []
	var half := Vector2(width, depth) * MODULE / 2.0
	var height := floors * STOREY
	# Each side: the direction it faces and its number of parts.
	var sides := [[0.0, width], [PI / 2.0, depth], [PI, width], [-PI / 2.0, depth]]
	var windows: Array = parts.windows
	for side_index in sides.size():
		var side: Array = sides[side_index]
		var basis := Basis(Vector3.UP, float(side[0]))
		var count: int = side[1]
		var outward := basis.z
		var along := basis.x
		var reach := half.y if absf(outward.z) > 0.5 else half.x
		var front: bool = side[0] == 0.0
		# Windows per column, so that they line up.
		var columns := []
		for i in count:
			columns.append(windows[random.randi() % windows.size()] if random.randf() < 0.85 else parts.wall)
		for i in count:
			var offset := (-count / 2.0 + 0.5 + i) * MODULE
			for floor_index in floors:
				var place := Transform3D(basis, outward * reach + along * offset + Vector3.UP * floor_index * STOREY)
				var band := Vector2i(side_index, floor_index / BAND)
				if floor_index == 0:
					if front and i == count / 2:
						for name: String in parts.door:
							pieces.append([name, place, band])
					else:
						var shops: Array = parts.shop
						pieces.append([shops[(i + variant) % shops.size()], place, band])
				else:
					pieces.append([columns[i], place, band])
			var top := Vector2i(side_index, (floors - 1) / BAND)
			pieces.append([parts.cornice, Transform3D(basis, outward * reach + along * offset + Vector3.UP * height), top])
		# A column hides the seam at each corner.
		var corner := outward * reach + along * count / 2.0 * MODULE
		for floor_index in floors:
			pieces.append([parts.corner, Transform3D(basis, corner + Vector3.UP * floor_index * STOREY), Vector2i(side_index, floor_index / BAND)])
	# Flat roof, just below the top of the cornice.
	for x in width:
		for z in depth:
			var centre := Vector3((x + 0.5) * MODULE - half.x, height + 0.2, (z + 0.5) * MODULE - half.y)
			roof.append(["Roof_2x2", Transform3D(Basis(), centre), Vector2i.ZERO])
	for i in random.randi_range(0, 3):
		var spot := Vector3(random.randf_range(-half.x + 2.0, half.x - 2.0), height, random.randf_range(-half.y + 2.0, half.y - 2.0))
		roof.append(["Prop_ACUnit", Transform3D(Basis(Vector3.UP, random.randi_range(0, 3) * PI / 2.0), spot), Vector2i.ZERO])
	var far_pieces := []
	var facade: Array = parts.shop + parts.door + parts.windows
	for piece: Array in pieces:
		if piece[0] in facade:
			far_pieces.append(["far:%s:%s" % [piece[0], parts.wall], piece[1], piece[2]])
		elif piece[0] != parts.corner:
			far_pieces.append(piece)
	return [_batch(pieces), _batch(far_pieces), _batch(roof)]


func _batch(pieces: Array) -> Array[MultiMesh]:
	var places := {}
	for piece: Array in pieces:
		var key := [piece[0], piece[2]]
		if not places.has(key):
			places[key] = []
		places[key].append(piece[1])
	var result: Array[MultiMesh] = []
	for key: Array in places:
		var name: String = key[0]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = _part(name)
		multimesh.instance_count = places[key].size()
		for i in multimesh.instance_count:
			multimesh.set_instance_transform(i, places[key][i])
		result.append(multimesh)
	return result


static func _part(name: String) -> Mesh:
	if name.begins_with("far:") and not _parts.has(name):
		_parts[name] = _far_part(name.get_slice(":", 1), name.get_slice(":", 2))
	if not _parts.has(name):
		var scene: Node = load(KIT + name + ".gltf").instantiate()
		var mesh_instance: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
		_parts[name] = _prepare(mesh_instance.mesh, mesh_instance.transform)
		scene.free()
	return _parts[name]


## Takes out the glass and gives the rooms behind it their pictures. Glass
## would be drawn in the slow transparent pass, and a city has thousands of
## windows. Some parts are also rotated in their file.
static func _prepare(source: Mesh, place: Transform3D) -> Mesh:
	var surfaces := range(source.get_surface_count())
	var glass := surfaces.any(func(surface: int) -> bool: return _material_name(source, surface) == "MI_Glass")
	var mesh := source
	if glass or place != Transform3D.IDENTITY:
		var result := ImporterMesh.new()
		for surface: int in surfaces:
			if _material_name(source, surface) == "MI_Glass":
				continue
			var piece := SurfaceTool.new()
			piece.begin(Mesh.PRIMITIVE_TRIANGLES)
			piece.append_from(source, surface, place)
			piece.index()
			var arrays := piece.commit_to_arrays()
			# Extra channels for the kit's own shaders, unused here.
			for channel in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
				arrays[channel] = null
			result.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, source.surface_get_material(surface))
		# The glTF import made levels of detail; they are lost with the glass.
		result.generate_lods(25.0, 60.0, [])
		mesh = result.get_mesh()
	elif surfaces.any(func(surface: int) -> bool: return ROOMS.has(_material_name(source, surface))):
		mesh = source.duplicate()
	for surface in mesh.get_surface_count():
		var material_name := _material_name(mesh, surface)
		if ROOMS.has(material_name):
			mesh.surface_set_material(surface, _room_material(ROOMS[material_name]))
	return mesh


static func _material_name(mesh: Mesh, surface: int) -> String:
	var material := mesh.surface_get_material(surface)
	return material.resource_name if material else ""


## A plain wall with the window's room picture on its surface.
static func _far_part(name: String, wall: String) -> Mesh:
	var result := ImporterMesh.new()
	var wall_mesh := _part(wall)
	for surface in wall_mesh.get_surface_count():
		result.add_surface(Mesh.PRIMITIVE_TRIANGLES, wall_mesh.surface_get_arrays(surface), [], {}, wall_mesh.surface_get_material(surface))
	var source := _part(name)
	for surface in source.get_surface_count():
		var material := source.surface_get_material(surface)
		if not material in _room_materials.values():
			continue
		var arrays := source.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for k in points.size():
			points[k].z = 0.02
			normals[k] = Vector3.BACK
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TANGENT] = null
		result.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, material)
	return result.get_mesh()


static func _shadow_box() -> BoxMesh:
	if _box == null:
		_box = BoxMesh.new()
	return _box


static func _room_material(texture: String) -> StandardMaterial3D:
	if not _room_materials.has(texture):
		var material := StandardMaterial3D.new()
		material.resource_name = texture.get_basename()
		material.albedo_texture = load(KIT + texture)
		# Lit from inside, also in the shade.
		material.emission_enabled = true
		material.emission_texture = material.albedo_texture
		material.emission_energy_multiplier = 0.4
		material.roughness = 1.0
		_room_materials[texture] = material
	return _room_materials[texture]
