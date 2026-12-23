class_name MeshGround
extends Node3D
## Makes all meshes below this node solid when the game starts, so that levels
## can be built from models without adding collision shapes by hand.
## The name of a mesh's material decides which ground the car feels there.

## Material name -> ground.
@export var grounds: Dictionary[String, WheelGround.Ground] = {}
## Ground for all other materials.
@export var default_ground := WheelGround.Ground.ASPHALT
## Extra braking per ground for the run-off areas of a race track, in m/s²
## per km/h (see GroundBody.slowing). Empty for ordinary levels.
@export var slowing: Dictionary[WheelGround.Ground, float] = {}
## Speed per ground up to which that braking does nothing.
@export var slow_above: Dictionary[WheelGround.Ground, float] = {}
## Off for meshes that only need merging, such as road markings lying a few
## centimetres above the asphalt, which would make bumps.
@export var solid := true
## Materials that are only drawn, never solid, such as leaves and bushes.
@export var not_solid: Array[String] = []
## Draws all meshes below with one mesh per material and area, which is much
## faster for levels built from hundreds of small pieces. Flat planes larger than an
## area and the lamps of traffic lights stay as they are.
@export var merge_meshes := false
## Size of the areas merged into one mesh. Smaller areas are culled better.
@export_range(20, 500, 10, "suffix:m") var merge_area := 100.0
## Whether the merged meshes cast shadows; flat streets need not.
@export var merged_shadows := true


func _ready() -> void:
	var faces: Dictionary[WheelGround.Ground, PackedVector3Array] = {}
	var merged := {}  # [area, material] -> SurfaceTool
	var replaced: Array[MeshInstance3D] = []
	var same: Dictionary[Material, Material] = {}
	var known: Dictionary[Array, Material] = {}
	var to_local_space := global_transform.affine_inverse()
	for node: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		# Scenes such as trees bring their own collision.
		if node.mesh == null or _has_own_collision(node):
			continue
		var place := to_local_space * node.global_transform
		var merge := merge_meshes and _can_merge(node)
		if merge:
			replaced.append(node)
		var area := Vector2i(floori(place.origin.x / merge_area), floori(place.origin.z / merge_area))
		for surface in node.mesh.get_surface_count():
			var material := node.get_active_material(surface)
			if merge:
				if material and not same.has(material):
					same[material] = known.get_or_add(_describe(material), material)
				var key := [area, same.get(material)]
				if not merged.has(key):
					merged[key] = SurfaceTool.new()
					merged[key].begin(Mesh.PRIMITIVE_TRIANGLES)
				merged[key].append_from(node.mesh, surface, place)
			var material_name := material.resource_name if material else ""
			if not solid or material_name in not_solid:
				continue
			var ground: WheelGround.Ground = grounds.get(material_name, default_ground)
			var points := place * _get_triangles(node.mesh, surface)
			if not faces.has(ground):
				faces[ground] = PackedVector3Array()
			faces[ground].append_array(points)
	for ground in faces:
		_add_body(ground, faces[ground])
	for node in replaced:
		node.queue_free()
	_merge(merged)


## All settings of a material. Every imported model brings its own copy of the same one.
func _describe(material: Material) -> Array:
	var settings := [material.get_class()]
	for property in material.get_property_list():
		if property.usage & PROPERTY_USAGE_STORAGE and property.name not in ["resource_path", "resource_scene_unique_id"]:
			settings.append(material.get(property.name))
	return settings


func _can_merge(node: MeshInstance3D) -> bool:
	if node.get_parent() is TrafficLight:
		return false
	var plane := node.mesh as PlaneMesh
	return plane == null or maxf(plane.size.x, plane.size.y) <= merge_area


func _merge(merged: Dictionary) -> void:
	for key: Array in merged:
		var tool: SurfaceTool = merged[key]
		tool.set_material(key[1])
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = "Merged"
		mesh_instance.mesh = tool.commit()
		if not merged_shadows:
			mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mesh_instance)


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
	body.slowing = slowing.get(ground, 0.0)
	body.slow_above = slow_above.get(ground, body.slow_above)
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
