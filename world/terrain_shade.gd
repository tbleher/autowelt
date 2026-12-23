class_name TerrainShade
extends Node3D
## Lets the hills of a Terrain3D cast shadows while the sun is low. The terrain's own shadow
## casting fills every shadow map with lit ground, which is slow and shades nothing. This is
## a coarse copy that is never seen: only its slopes facing away from the sun cast shadows,
## which is enough, because every shadow of a hill begins at one. Built when first needed.

## Below this height of the sun in degrees the hills cast shadows; higher up only the
## steepest rocks would.
const LOW_SUN := 35.0
## Distance between the copy's grid points in metres; must divide the size of a region.
const STEP := 4
## The copy lies this far below the ground, so that it does not shade the ground it copies.
const DEPTH := 0.1


## Shows or hides the shadows of the level's terrain for a height of the sun in degrees.
static func update(level: Node, sun_height: float) -> void:
	var shade := level.get_node_or_null("TerrainShade") as TerrainShade
	var low := sun_height < LOW_SUN
	if shade:
		shade.visible = low
		return
	var terrains := level.find_children("*", "Terrain3D", true, false)
	if not low or terrains.is_empty():
		return
	shade = TerrainShade.new()
	shade.name = "TerrainShade"
	shade.top_level = true
	shade._build(terrains[0])
	level.add_child(shade)


func _build(terrain: Node) -> void:
	var size: int = terrain.region_size
	var spacing: float = terrain.vertex_spacing
	var maps: Dictionary[Vector2i, PackedFloat32Array] = {}
	for location: Vector2i in terrain.data.region_locations:
		maps[location] = terrain.data.get_region(location).height_map.get_data().to_float32_array()
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_FRONT
	for location in maps:
		var part := MeshInstance3D.new()
		part.mesh = _make_part(maps, location, size, spacing)
		part.material_override = material
		part.position = Vector3(location.x, 0.0, location.y) * size * spacing
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		add_child(part)


## The copy of one region. Its last row of points is the first of the next region.
func _make_part(maps: Dictionary[Vector2i, PackedFloat32Array], location: Vector2i,
		size: int, spacing: float) -> ArrayMesh:
	var cells := size / STEP
	var row := cells + 1
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for z in row:
		for x in row:
			var next := location + Vector2i(int(x == cells), int(z == cells))
			var height := 0.0
			if maps.has(next):
				height = maps[next][(z % cells) * STEP * size + (x % cells) * STEP]
			else:
				# The edge of the map: its last points.
				height = maps[location][mini(z * STEP, size - 1) * size + mini(x * STEP, size - 1)]
			vertices.append(Vector3(x * STEP * spacing, height - DEPTH, z * STEP * spacing))
			if x < cells and z < cells:
				var i := z * row + x
				indices.append_array([i, i + 1, i + row, i + 1, i + row + 1, i + row])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
