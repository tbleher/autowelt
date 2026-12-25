class_name TreeBatches
extends Node3D
## Draws all trees of a level in groups: each kind of tree becomes one mesh, shown
## many times by a MultiMesh per area. Otherwise every trunk and crown is a draw
## call of its own, over 1000 in the hills, which is slow in browsers.
## Works on the running game only; in the editor the trees stay single scenes.

const KINDS: PackedStringArray = ["res://nature/pine.tscn", "res://nature/leafy_tree.tscn",
	"res://world/savanna/plants/acacia_1.scn", "res://world/savanna/plants/acacia_2.scn", "res://world/savanna/plants/baobab.scn",
	"res://world/savanna/plants/palm.scn", "res://world/savanna/plants/jungle_tree_1.scn", "res://world/savanna/plants/jungle_tree_2.scn",
	"res://world/savanna/plants/fern.scn", "res://world/savanna/plants/dry_bush.scn", "res://world/savanna/plants/green_bush.scn",
	"res://world/savanna/plants/boulder_1.scn", "res://world/savanna/plants/boulder_2.scn", "res://world/savanna/plants/boulder_3.scn",
	"res://world/savanna/plants/lava_boulder.scn", "res://world/savanna/plants/termite_mound.scn"]
## Small enough to leave out areas that are out of view, large enough to hold many trees.
const AREA_SIZE := 120.0


## Replaces the visible parts of the trees below this node; they stay solid.
static func add_to(level: Node3D) -> void:
	var meshes: Dictionary[String, ArrayMesh] = {}
	var places: Dictionary[Array, Array] = {}
	for tree: Node3D in level.find_children("*", "StaticBody3D", true, false):
		var kind := tree.scene_file_path
		if kind not in KINDS or not tree.is_visible_in_tree():
			continue
		if kind not in meshes:
			meshes[kind] = _merge(tree)
		var at := tree.global_position
		var area := Vector2i(floori(at.x / AREA_SIZE), floori(at.z / AREA_SIZE))
		places.get_or_add([kind, area], []).append(tree.global_transform)
		for part in tree.find_children("*", "MeshInstance3D", true, false):
			part.free()
	if places.is_empty():
		return
	var batches := TreeBatches.new()
	batches.name = "TreeBatches"
	batches.top_level = true
	level.add_child(batches)
	for key in places:
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = meshes[key[0]]
		multimesh.instance_count = places[key].size()
		# Relative to the area, so that its position is right for sorting.
		var area: Vector2i = key[1]
		var origin := Vector3(area.x + 0.5, 0.0, area.y + 0.5) * AREA_SIZE
		for i in places[key].size():
			multimesh.set_instance_transform(i, (places[key][i] as Transform3D).translated(-origin))
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = multimesh
		batch.position = origin
		batches.add_child(batch)


## All parts of a tree as one surface, with their colours in the vertices.
static func _merge(tree: Node3D) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for part: MeshInstance3D in tree.find_children("*", "MeshInstance3D", true, false):
		var to_tree := tree.global_transform.affine_inverse() * part.global_transform
		var to_normal := to_tree.basis.inverse().transposed()
		for surface in part.mesh.get_surface_count():
			var arrays := part.mesh.surface_get_arrays(surface)
			var color := (part.get_active_material(surface) as StandardMaterial3D).albedo_color
			var first := vertices.size()
			for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				vertices.append(to_tree * vertex)
				colors.append(color)
			for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
				normals.append((to_normal * normal).normalized())
			for index: int in arrays[Mesh.ARRAY_INDEX]:
				indices.append(first + index)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 1.0
	# With simpler versions for the distance, which Godot chooses by the size on the screen.
	var mesh := ImporterMesh.new()
	mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, material)
	mesh.generate_lods(60.0, 25.0, [])
	return mesh.get_mesh()
