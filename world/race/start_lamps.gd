class_name StartLamps
extends Node3D
## The lamps above the start line, taken from the level's model: found by the names of their
## materials and sorted into columns, which Race switches on one after another.

const RED := Color(1.0, 0.1, 0.06)
const GREEN := Color(0.12, 1.0, 0.25)
const DARK := Color(0.06, 0.045, 0.045)
## Lamps of one column are nearer together than this, across the road.
const COLUMN_GAP := 0.4
## Width of the glow around a lit lamp, which is small from the last place of the grid.
const GLOW_SIZE := 2.0

var _columns: Array[StandardMaterial3D] = []
## The glows of each column.
var _glows: Array[Array] = []
## From the lamps to the waiting cars.
var _towards_grid := Vector3.ZERO


## Takes over the lamps of the level: its own ones are hidden. Call it when the level's
## MeshGround has merged its meshes, which leaves one mesh per material.
func take_over(level: Node, materials: Array[String], towards_grid: Vector3) -> void:
	_towards_grid = towards_grid
	var triangles: Array[PackedVector3Array] = []
	for node: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or node.is_queued_for_deletion() or node.mesh.get_surface_count() != 1:
			continue
		var material := node.get_active_material(0)
		if material == null or material.resource_name not in materials:
			continue
		var points := node.global_transform * node.mesh.get_faces()
		for i in range(0, points.size(), 3):
			triangles.append(points.slice(i, i + 3))
		node.hide()
	if triangles.is_empty():
		push_warning("No start lamps with the materials %s" % [materials])
		return
	# Across the road is where they reach furthest.
	var box := AABB(triangles[0][0], Vector3.ZERO)
	for triangle in triangles:
		for point in triangle:
			box = box.expand(point)
	var across := Vector3.RIGHT if box.size.x > box.size.z else Vector3.BACK
	triangles.sort_custom(func(a: PackedVector3Array, b: PackedVector3Array) -> bool:
		return (a[0] + a[1] + a[2]).dot(across) < (b[0] + b[1] + b[2]).dot(across))
	var tool: SurfaceTool = null
	var last := -INF
	for triangle in triangles:
		var at := (triangle[0] + triangle[1] + triangle[2]).dot(across) / 3.0
		if at - last > COLUMN_GAP:
			_add_column(tool)
			tool = SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		last = at
		for point in triangle:
			tool.add_vertex(to_local(point))
	_add_column(tool)
	show_state(0, false)


func get_count() -> int:
	return _columns.size()


## The first `lit` columns shine, green or red; the others are dark.
func show_state(lit: int, green: bool) -> void:
	for i in _columns.size():
		_columns[i].albedo_color = DARK if i >= lit else GREEN if green else RED
		for glow: Sprite3D in _glows[i]:
			glow.visible = i < lit
			glow.modulate = Color(GREEN if green else RED, 0.75)


func _add_column(tool: SurfaceTool) -> void:
	if tool == null:
		return
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_columns.append(material)
	tool.set_material(material)
	var column := MeshInstance3D.new()
	column.mesh = tool.commit()
	column.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(column)
	# Two lamps, one above the other.
	var box := column.get_aabb()
	var glows: Array[Sprite3D] = []
	for part: float in [0.2, 0.8]:
		var glow := Sprite3D.new()
		glow.texture = CarLights.get_flare()
		glow.pixel_size = GLOW_SIZE / glow.texture.get_width()
		glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		glow.position = box.position + box.size * Vector3(0.5, part, 0.5) + _towards_grid * 0.4
		add_child(glow)
		glows.append(glow)
	_glows.append(glows)
