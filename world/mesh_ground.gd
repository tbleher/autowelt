class_name MeshGround
extends Node3D
## Makes all meshes below this node solid when the game starts, so that levels
## can be built from models without adding collision shapes by hand.
## The name of a mesh's material decides which ground the car feels there.

## Material name -> ground.
@export var grounds: Dictionary[String, WheelGround.Ground] = {}
## Ground for all other materials.
@export var default_ground := WheelGround.Ground.ASPHALT


func _ready() -> void:
	var faces: Dictionary[WheelGround.Ground, PackedVector3Array] = {}
	var to_local_space := global_transform.affine_inverse()
	for node: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		# Scenes such as trees bring their own collision.
		if node.mesh == null or _has_own_collision(node):
			continue
		var place := to_local_space * node.global_transform
		for surface in node.mesh.get_surface_count():
			var material := node.get_active_material(surface)
			var ground: WheelGround.Ground = grounds.get(material.resource_name if material else "", default_ground)
			var points := place * _get_triangles(node.mesh, surface)
			if not faces.has(ground):
				faces[ground] = PackedVector3Array()
			faces[ground].append_array(points)
	for ground in faces:
		_add_body(ground, faces[ground])


func _add_body(ground: WheelGround.Ground, triangles: PackedVector3Array) -> void:
	var shape := ConcavePolygonShape3D.new()
	# Models from the web often have faces that point the wrong way.
	shape.backface_collision = true
	shape.set_faces(triangles)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	var body := GroundBody.new()
	body.name = "Collision" + (WheelGround.Ground.find_key(ground) as String).to_pascal_case()
	body.ground = ground
	body.add_child(collision)
	add_child(body)


func _get_triangles(mesh: Mesh, surface: int) -> PackedVector3Array:
	var arrays := mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_INDEX] == null:
		return points
	var result := PackedVector3Array()
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		result.append(points[index])
	return result


func _has_own_collision(node: Node) -> bool:
	while node != self:
		if node is CollisionObject3D:
			return true
		node = node.get_parent()
	return false
