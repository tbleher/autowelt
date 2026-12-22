@tool
class_name Tunnel
extends GroundBody
## A straight, flat road tunnel built from its settings, also in the editor: a lit
## concrete arch between two old stone entrances. It runs along Z, with the floor at
## the height of this node. Its materials calculate the light inside themselves,
## because the ground casts no shadow and real lamps would slow down the whole hill.
##
## The terrain needs an opening at each entrance: after moving the tunnel or
## changing its size, run tools/cut_tunnel.gd with the editor closed. Keep the
## entrances on multiples of 8 m, where the coarse distant terrain has its points.

## Distance between the fronts of the two entrances.
@export_range(20, 400, 8, "suffix:m") var length := 112.0:
	set(value):
		length = value
		_rebuild()
@export_range(5, 14, 0.5, "suffix:m") var width := 9.0:
	set(value):
		width = value
		_rebuild()
@export_range(4, 9, 0.25, "suffix:m") var height := 6.0:
	set(value):
		height = value
		_rebuild()

@export_group("Entrances")
## Length of the walls that hold back the hill beside the way in.
@export_range(0, 40, 1, "suffix:m") var wing_length := 16.0:
	set(value):
		wing_length = value
		_rebuild()
## Height of these walls where they meet the entrance.
@export_range(1, 12, 0.25, "suffix:m") var wing_height := 6.5:
	set(value):
		wing_height = value
		_rebuild()

@export_group("Lamps")
@export_range(4, 40, 1, "suffix:m") var lamp_spacing := 14.0:
	set(value):
		lamp_spacing = value
		_rebuild()
@export var lamp_color := Color(1.0, 0.88, 0.68):
	set(value):
		lamp_color = value
		_rebuild()
@export_range(0, 5, 0.1) var lamp_strength := 1.9:
	set(value):
		lamp_strength = value
		_rebuild()

## The road lies a little above the ground, which would hide it.
const LIFT := 0.04
## Height of the straight part of the side walls.
const SIDE_HEIGHT := 2.0
const ARCH_STEPS := 18
## The stone block of an entrance: it reaches so far into the hill that it covers
## the opening in the terrain behind it.
const BLOCK_DEPTH := 5.5
## Depth of the flat part of its roof; the ground begins there.
const ROOF_DEPTH := 3.0
const BLOCK_SIDE := 3.5
const BLOCK_TOP := 2.2
const WING_GAP := 1.8
const WING_THICKNESS := 1.4
## The road continues this far in front of the entrances.
const APRON := 4.0
## From here on a black picture fills the entrance, because the opening in the
## distant, coarse terrain closes.
const FAR := 110.0

const STONE := preload("res://world/tunnel/stone.tres")
const TRIM := preload("res://world/tunnel/trim.tres")
const ASPHALT := preload("res://world/tunnel/asphalt.tres")
## The daylight coming in at the entrances at noon; the shader's own default.
const DAYLIGHT := Color(0.75, 0.82, 0.9)
const INSIDE := preload("res://world/tunnel/inside.gdshader")
const CONCRETE_TEXTURE := preload("res://world/tunnel/textures/concrete.webp")
const ASPHALT_TEXTURE := preload("res://world/textures/asphalt031_alb_ht.webp")

var _faces := PackedVector3Array()
var _inside_materials: Array[ShaderMaterial] = []
var _daylight := 1.0


func _ready() -> void:
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child in get_children():
		if child.has_meta("generated"):
			remove_child(child)
			child.queue_free()
	_faces.clear()
	_inside_materials.clear()
	var outline := _outline(0.0)
	_add_inside(outline)
	_add_lamps()
	for end: float in [-1.0, 1.0]:
		# Each entrance is built facing +Z and turned into place.
		var place := Transform3D(Basis(Vector3.UP, 0.0 if end > 0.0 else PI), Vector3(0, 0, end * length / 2.0))
		_add_entrance(outline, place)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(_faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	_add(collision)


## The arch from the bottom left to the bottom right, seen from +Z.
func _outline(margin: float) -> PackedVector2Array:
	var half := width / 2.0 + margin
	var points := PackedVector2Array([Vector2(-half, 0.0)])
	for i in ARCH_STEPS + 1:
		var angle := PI - PI * i / ARCH_STEPS
		points.append(Vector2(cos(angle) * half, SIDE_HEIGHT + sin(angle) * (height - SIDE_HEIGHT + margin)))
	points.append(Vector2(half, 0.0))
	return points


func _add_inside(outline: PackedVector2Array) -> void:
	var half := length / 2.0
	var arch := SurfaceTool.new()
	arch.begin(Mesh.PRIMITIVE_TRIANGLES)
	var along := 0.0
	for i in outline.size() - 1:
		var a := outline[i]
		var b := outline[i + 1]
		var next := along + a.distance_to(b)
		_quad(arch, Vector3(a.x, a.y, half), Vector3(a.x, a.y, -half), Vector3(b.x, b.y, -half), Vector3(b.x, b.y, half),
				[Vector2(half, along), Vector2(-half, along), Vector2(-half, next), Vector2(half, next)])
		along = next
	var arch_mesh := _finish(arch, _inside_material(CONCRETE_TEXTURE, 2.7, false))
	# It also keeps the sun off the cars inside.
	arch_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED

	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := width / 2.0
	_quad(road, Vector3(-side, LIFT, half), Vector3(side, LIFT, half), Vector3(side, LIFT, -half), Vector3(-side, LIFT, -half),
			[Vector2(-side, half), Vector2(side, half), Vector2(side, -half), Vector2(-side, -half)])
	var road_mesh := _finish(road, _inside_material(ASPHALT_TEXTURE, 4.0, true))
	road_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _inside_material(texture: Texture2D, texture_size: float, is_road: bool) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = INSIDE
	material.set_shader_parameter("surface", texture)
	material.set_shader_parameter("texture_size", texture_size)
	material.set_shader_parameter("is_road", is_road)
	material.set_shader_parameter("half_length", length / 2.0)
	material.set_shader_parameter("half_width", width / 2.0)
	material.set_shader_parameter("lamp_height", height - 0.3)
	material.set_shader_parameter("lamp_spacing", _real_lamp_spacing())
	material.set_shader_parameter("lamp_color", lamp_color)
	material.set_shader_parameter("lamp_strength", lamp_strength)
	material.set_shader_parameter("daylight", DAYLIGHT * _daylight)
	_inside_materials.append(material)
	return material


## The daylight coming in at the entrances, compared to noon (TimeOfDay).
func set_daylight(brightness: float) -> void:
	_daylight = brightness
	for material in _inside_materials:
		material.set_shader_parameter("daylight", DAYLIGHT * brightness)


## Spaced evenly, with half a space before the entrances.
func _real_lamp_spacing() -> float:
	return length / maxf(roundf(length / lamp_spacing), 1.0)


func _add_lamps() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.45, 0.14, 1.6)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = lamp_color.lerp(Color.WHITE, 0.55)
	box.material = material
	var spacing := _real_lamp_spacing()
	var lamps := MultiMesh.new()
	lamps.transform_format = MultiMesh.TRANSFORM_3D
	lamps.mesh = box
	lamps.instance_count = roundi(length / spacing)
	for i in lamps.instance_count:
		lamps.set_instance_transform(i, Transform3D(Basis(), Vector3(0, height - 0.12, (i + 0.5) * spacing - length / 2.0)))
	var node := MultiMeshInstance3D.new()
	node.multimesh = lamps
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(node)


## The stone block with the arch, the walls beside the way in and the road there.
## Facing +Z, with the front at 0.
func _add_entrance(outline: PackedVector2Array, place: Transform3D) -> void:
	var stone := SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := width / 2.0 + BLOCK_SIDE
	var top := height + BLOCK_TOP
	# The front left and right of the opening, and above each piece of the arch.
	for i in outline.size() - 1:
		var a := outline[i]
		var b := outline[i + 1]
		if is_equal_approx(a.x, b.x):
			var outer := side * signf(a.x)
			_wall(stone, place, Vector3(minf(a.x, outer), 0, 0), Vector3(maxf(a.x, outer), 0, 0), top)
		else:
			_quad(stone, place * Vector3(a.x, a.y, 0), place * Vector3(b.x, b.y, 0), place * Vector3(b.x, top, 0), place * Vector3(a.x, top, 0),
					[Vector2(a.x, -a.y), Vector2(b.x, -b.y), Vector2(b.x, -top), Vector2(a.x, -top)], true)
	# Sides and roof of the block. Behind the opening in the terrain the roof dives
	# into the ground, or a car coming down the hill would catch on its edge.
	var low := top - 0.8
	for part: Array in [[0.0, -ROOF_DEPTH, top, top], [-ROOF_DEPTH, -BLOCK_DEPTH, top, low]]:
		var z0: float = part[0]
		var z1: float = part[1]
		var y0: float = part[2]
		var y1: float = part[3]
		_quad(stone, place * Vector3(side, 0, z0), place * Vector3(side, 0, z1), place * Vector3(side, y1, z1), place * Vector3(side, y0, z0),
				[Vector2(-z0, 0), Vector2(-z1, 0), Vector2(-z1, -y1), Vector2(-z0, -y0)], true)
		_quad(stone, place * Vector3(-side, 0, z1), place * Vector3(-side, 0, z0), place * Vector3(-side, y0, z0), place * Vector3(-side, y1, z1),
				[Vector2(z1, 0), Vector2(z0, 0), Vector2(z0, -y0), Vector2(z1, -y1)], true)
		_quad(stone, place * Vector3(-side, y0, z0), place * Vector3(side, y0, z0), place * Vector3(side, y1, z1), place * Vector3(-side, y1, z1),
				[Vector2(-side, z0), Vector2(side, z0), Vector2(side, z1), Vector2(-side, z1)], true)
	_wall(stone, place, Vector3(side, 0, -BLOCK_DEPTH), Vector3(-side, 0, -BLOCK_DEPTH), low, height + 0.5)

	var trim := SurfaceTool.new()
	trim.begin(Mesh.PRIMITIVE_TRIANGLES)
	if wing_length > 0.0:
		for x: float in [-1.0, 1.0]:
			_add_wing(stone, trim, place, x)
	_add_trim(trim, place, outline, side, top)
	_finish(stone, STONE)
	_finish(trim, TRIM)

	var apron := SurfaceTool.new()
	apron.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := width / 2.0
	_quad(apron, place * Vector3(-half, -0.02, APRON), place * Vector3(half, -0.02, APRON), place * Vector3(half, LIFT, 0), place * Vector3(-half, LIFT, 0),
			[Vector2(-half, APRON) / 4.0, Vector2(half, APRON) / 4.0, Vector2(half, 0) / 4.0, Vector2(-half, 0) / 4.0])
	_finish(apron, ASPHALT).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var dark := SurfaceTool.new()
	dark.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, outline.size() - 2):
		for point: Vector2 in [outline[i], outline[i + 1], Vector2(outline[i + 1].x, 0.0), outline[i], Vector2(outline[i + 1].x, 0.0), Vector2(outline[i].x, 0.0)]:
			dark.add_vertex(place * Vector3(point.x, point.y, 0.02))
	var black := StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color(0.05, 0.04, 0.03)
	var far := _finish(dark, black)
	far.visibility_range_begin = FAR
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## One of the walls along the way in; its top falls towards the end.
func _add_wing(stone: SurfaceTool, trim: SurfaceTool, place: Transform3D, x: float) -> void:
	var near := width / 2.0 + WING_GAP
	var far := near + WING_THICKNESS
	var low := 0.6
	var inner := [Vector3(near * x, 0, 0), Vector3(near * x, 0, wing_length), Vector3(near * x, low, wing_length), Vector3(near * x, wing_height, 0)]
	var outer := [Vector3(far * x, 0, wing_length), Vector3(far * x, 0, 0), Vector3(far * x, wing_height, 0), Vector3(far * x, low, wing_length)]
	for corners: Array in [inner, outer]:
		var points: Array = corners.map(func(p: Vector3) -> Vector3: return place * p)
		var uvs: Array = corners.map(func(p: Vector3) -> Vector2: return Vector2(p.z, -p.y))
		if x < 0.0:
			points.reverse()
			uvs.reverse()
		_quad(stone, points[0], points[1], points[2], points[3], uvs, true)
	# The end, and coping stones along the top.
	_wall(stone, place, Vector3(minf(near * x, far * x), 0, wing_length), Vector3(maxf(near * x, far * x), 0, wing_length), low)
	var slope := Vector3(0, low - wing_height, wing_length)
	var direction := slope.normalized()
	var up := direction.cross(Vector3.RIGHT).normalized()
	var middle := Vector3((near + far) / 2.0 * x, (wing_height + low) / 2.0, wing_length / 2.0)
	_box(trim, place * Transform3D(Basis(Vector3.RIGHT, up, Vector3.RIGHT.cross(up)), middle + up * 0.08), Vector3(WING_THICKNESS + 0.25, 0.3, slope.length() + 0.2), 0.92)


## Arch stones, pilasters, cornice and a plate above the arch.
func _add_trim(trim: SurfaceTool, place: Transform3D, outline: PackedVector2Array, side: float, top: float) -> void:
	const OUT := 0.16
	var outer := _outline(0.7)
	for i in outline.size() - 1:
		var a := outline[i]
		var b := outline[i + 1]
		var c := outer[i + 1]
		var d := outer[i]
		var shade := 0.8 + 0.2 * fposmod(i * 0.618, 1.0)
		var quad := [a, b, c, d]
		var front: Array = quad.map(func(p: Vector2) -> Vector3: return place * Vector3(p.x, p.y, OUT))
		var back: Array = quad.map(func(p: Vector2) -> Vector3: return place * Vector3(p.x, p.y, 0.0))
		var uvs: Array = quad.map(func(p: Vector2) -> Vector2: return Vector2(p.x, -p.y) / 2.7 + Vector2(i * 0.37, i * 0.21))
		_quad(trim, front[0], front[1], front[2], front[3], uvs, false, shade)
		_quad(trim, back[0], back[1], front[1], front[0], uvs, false, shade * 0.8)
		_quad(trim, front[3], front[2], back[2], back[3], uvs, false, shade)
	for x: float in [-1.0, 1.0]:
		var middle := (width / 2.0 + 0.7 + width / 2.0 + WING_GAP) / 2.0 * x
		_box(trim, place * Transform3D(Basis(), Vector3(middle, top / 2.0, 0.1)), Vector3(0.85, top, 0.7), 0.95)
		_box(trim, place * Transform3D(Basis(), Vector3(middle, top + 0.2, 0.1)), Vector3(1.2, 0.5, 1.0), 1.0)
	_box(trim, place * Transform3D(Basis(), Vector3(0, top - 0.45, 0.05)), Vector3(side * 2.0 + 0.3, 0.3, 0.7), 0.9)
	_box(trim, place * Transform3D(Basis(), Vector3(0, top + 0.08, -0.2)), Vector3(side * 2.0 + 0.3, 0.3, 1.0), 1.0)
	_box(trim, place * Transform3D(Basis(), Vector3(0, height + 1.2, 0.05)), Vector3(2.6, 0.7, 0.4), 1.0)


## An upright wall that faces to the right of the way from one point to the other.
func _wall(tool: SurfaceTool, place: Transform3D, from: Vector3, to: Vector3, top: float, bottom := 0.0) -> void:
	var size := from.distance_to(to)
	var start := from.x + from.z
	_quad(tool, place * (from + Vector3.UP * bottom), place * (to + Vector3.UP * bottom), place * (to + Vector3.UP * top), place * (from + Vector3.UP * top),
			[Vector2(start, -bottom), Vector2(start + size, -bottom), Vector2(start + size, -top), Vector2(start, -top)], true)


func _box(tool: SurfaceTool, place: Transform3D, size: Vector3, shade: float) -> void:
	for axis in 3:
		for sign: float in [-1.0, 1.0]:
			var normal := Vector3.ZERO
			normal[axis] = sign
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := normal.cross(u)
			var half := size / 2.0
			var corners := [-u - v, u - v, u + v, -u + v].map(func(c: Vector3) -> Vector3: return place * ((c + normal) * half))
			var across := absf((u * size).dot(u)) / 2.7
			var up := absf((v * size).dot(v)) / 2.7
			_quad(tool, corners[0], corners[1], corners[2], corners[3], [Vector2(0, 0), Vector2(across, 0), Vector2(across, up), Vector2(0, up)], false, shade)


## Corners counter-clockwise as seen from the visible side. Godot wants its
## triangles clockwise.
func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uvs: Array, stone := false, shade := 1.0) -> void:
	var points := [a, b, c, d]
	var normal := (c - a).cross(d - b).normalized()
	for i: int in [0, 2, 1, 0, 3, 2]:
		tool.set_normal(normal)
		tool.set_uv(uvs[i] / 2.5 if stone else uvs[i])
		tool.set_color(Color(shade, shade, shade))
		tool.add_vertex(points[i])
		_faces.append(points[i])


func _finish(tool: SurfaceTool, material: Material) -> MeshInstance3D:
	tool.index()
	if material == STONE or material == TRIM:
		tool.generate_tangents()
	var node := MeshInstance3D.new()
	node.mesh = tool.commit()
	node.material_override = material
	_add(node)
	return node


func _add(node: Node) -> void:
	node.set_meta("generated", true)
	add_child(node)
