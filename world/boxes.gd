class_name Boxes
extends RefCounted
## Collects boxes in one mesh, each a little lighter or darker, for things built in code
## of planks and beams.

var _tool := SurfaceTool.new()


func _init() -> void:
	_tool.begin(Mesh.PRIMITIVE_TRIANGLES)


func add(size: Vector3, at: Vector3, shade := 1.0, turned := Basis()) -> void:
	_tool.set_color(Color(shade, shade, shade))
	for axis in 3:
		for direction: float in [-1, 1]:
			var normal := Vector3.ZERO
			normal[axis] = direction
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := normal.cross(u)
			_tool.set_normal(turned * normal)
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				_tool.add_vertex(at + turned * ((normal + u * corner.x + v * corner.y) * size / 2.0))


func commit(color: Color) -> ArrayMesh:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.9
	var mesh := _tool.commit()
	mesh.surface_set_material(0, material)
	return mesh
