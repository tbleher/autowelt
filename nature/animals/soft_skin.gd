class_name SoftSkin
extends Node
## Draws animated models on devices where Godot's own way fails. In the browser Godot moves the
## vertices with "transform feedback", which Firefox on phones with Mali graphics chips refuses
## (godotengine/godot#126259, Mozilla bug 1372149): there every mesh with bones stays invisible.
## web_head.html notices that when the first one is to be drawn. Then each such mesh gets
## an ordinary vertex shader that is told the bones' places. Costs some time in the script,
## so it is used nowhere else.

const GROUP := &"skinned_models"
const SHADER := preload("soft_skin.gdshader")
const MAX_BONES := 64

## Whether Godot's own way is known to fail here.
static var broken := false
static var _callback: JavaScriptObject
static var _fading: Shader
## The converted meshes by the original ones, so that a herd shares them.
static var _meshes := {}

var _instance: MeshInstance3D
var _skeleton: Skeleton3D
var _material := ShaderMaterial.new()
var _bones: PackedInt32Array = []
var _binds: Array[Transform3D] = []
var _rows: PackedVector4Array = []


## Lets the page tell when skinning fails. Call it once at start.
static func watch_page(tree: SceneTree) -> void:
	var page := BuildInfo.get_page()
	if page == null:
		return
	_callback = JavaScriptBridge.create_callback(func(_arguments: Array) -> void: use(tree))
	page.whenSkinningFails(_callback)


## From now on all registered models are drawn this way.
static func use(tree: SceneTree) -> void:
	if broken:
		return
	broken = true
	for model in tree.get_nodes_in_group(GROUP):
		convert_model(model)


## Call this for every animated model that is put into the world.
static func register(model: Node3D) -> void:
	model.add_to_group(GROUP)
	if broken:
		convert_model(model)


static func convert_model(model: Node3D) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D
		if mesh.skin and skeleton and mesh.skin.get_bind_count() <= MAX_BONES:
			var soft := SoftSkin.new()
			soft._take_over(mesh, skeleton)
			mesh.add_child(soft)


func _take_over(mesh: MeshInstance3D, skeleton: Skeleton3D) -> void:
	_instance = mesh
	_skeleton = skeleton
	var skin := mesh.skin
	for i in skin.get_bind_count():
		var bone_name := skin.get_bind_name(i)
		_bones.append(skeleton.find_bone(bone_name) if bone_name else skin.get_bind_bone(i))
		_binds.append(skin.get_bind_pose(i))
	_rows.resize(MAX_BONES * 3)

	var look := mesh.get_active_material(0) as BaseMaterial3D
	_material.shader = SHADER
	if look and look.emission_enabled:
		var glow := look.emission * look.emission_energy_multiplier
		_material.set_shader_parameter("glow", Vector3(glow.r, glow.g, glow.b))
	if look and look.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED:
		if _fading == null:
			_fading = Shader.new()
			_fading.code = SHADER.code.replace("//FADE", "#define FADE")
		_material.shader = _fading
		_material.set_shader_parameter("fade_from", look.distance_fade_min_distance)
		_material.set_shader_parameter("fade_to", look.distance_fade_max_distance)

	if not _meshes.has(mesh.mesh):
		_meshes[mesh.mesh] = _convert_mesh(mesh)
	mesh.custom_aabb = _measure()
	mesh.mesh = _meshes[mesh.mesh]
	mesh.skin = null
	mesh.skeleton = NodePath()
	mesh.material_override = _material
	_update_bones()
	skeleton.skeleton_updated.connect(_on_skeleton_updated)


## Draws the model in this colour alone, without light.
func show_only(color: Color) -> void:
	_material.set_shader_parameter("only_color", Vector4(color.r, color.g, color.b, 1.0))


func _on_skeleton_updated() -> void:
	# What is behind the camera can wait: it is brought up to date when it comes into view.
	var camera := _instance.get_viewport().get_camera_3d() if _instance.is_inside_tree() else null
	if camera:
		var way := _instance.global_position - camera.global_position
		if way.length_squared() > 400.0 and way.dot(camera.global_basis.z) > 0.0:
			return
	_update_bones()


func _update_bones() -> void:
	for i in _bones.size():
		var pose := _skeleton.get_bone_global_pose(_bones[i]) * _binds[i]
		var x := pose.basis.x
		var y := pose.basis.y
		var z := pose.basis.z
		var origin := pose.origin
		_rows[i * 3] = Vector4(x.x, y.x, z.x, origin.x)
		_rows[i * 3 + 1] = Vector4(x.y, y.y, z.y, origin.y)
		_rows[i * 3 + 2] = Vector4(x.z, y.z, z.z, origin.z)
	_material.set_shader_parameter("bones", _rows)


## A box that has room for every pose, for culling.
func _measure() -> AABB:
	var box := AABB()
	for bone in _skeleton.get_bone_count():
		var place := _skeleton.get_bone_global_rest(bone).origin
		box = box.expand(place) if bone > 0 else AABB(place, Vector3.ZERO)
	return box.grow(box.get_longest_axis_size() * 0.5)


## All surfaces as one, with the materials' colours in the vertices, and bones and weights
## where the shader can read them.
static func _convert_mesh(instance: MeshInstance3D) -> ArrayMesh:
	var places: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var colors: PackedColorArray = []
	var bones: PackedFloat32Array = []
	var weights: PackedFloat32Array = []
	var indices: PackedInt32Array = []
	for surface in instance.mesh.get_surface_count():
		var arrays := instance.mesh.surface_get_arrays(surface)
		var first := places.size()
		var count: int = arrays[Mesh.ARRAY_VERTEX].size()
		places.append_array(arrays[Mesh.ARRAY_VERTEX])
		normals.append_array(arrays[Mesh.ARRAY_NORMAL])

		var look := instance.get_active_material(surface) as BaseMaterial3D
		var color := look.albedo_color if look else Color.WHITE
		var own_colors: PackedColorArray = []
		if look and look.vertex_color_use_as_albedo and arrays[Mesh.ARRAY_COLOR] != null:
			own_colors = arrays[Mesh.ARRAY_COLOR]
			for i in own_colors.size():
				own_colors[i] *= color
		else:
			own_colors.resize(count)
			own_colors.fill(color)
		colors.append_array(own_colors)

		_append_strongest(arrays[Mesh.ARRAY_BONES], arrays[Mesh.ARRAY_WEIGHTS], count, bones, weights)
		if arrays[Mesh.ARRAY_INDEX] != null:
			for index: int in arrays[Mesh.ARRAY_INDEX]:
				indices.append(first + index)
		else:
			for i in count:
				indices.append(first + i)
	var result := []
	result.resize(Mesh.ARRAY_MAX)
	result[Mesh.ARRAY_VERTEX] = places
	result[Mesh.ARRAY_NORMAL] = normals
	result[Mesh.ARRAY_COLOR] = colors
	result[Mesh.ARRAY_CUSTOM0] = bones
	result[Mesh.ARRAY_CUSTOM1] = weights
	result[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			| Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	return mesh


## Four bones for each vertex; of eight, the four strongest.
static func _append_strongest(from_bones: PackedInt32Array, from_weights: PackedFloat32Array, count: int,
		bones: PackedFloat32Array, weights: PackedFloat32Array) -> void:
	@warning_ignore("integer_division")
	var each := from_bones.size() / count
	if each == 4:
		bones.append_array(PackedFloat32Array(Array(from_bones)))
		weights.append_array(from_weights)
		return
	for vertex in count:
		var order := range(vertex * each, (vertex + 1) * each)
		order.sort_custom(func(a: int, b: int) -> bool: return from_weights[a] > from_weights[b])
		var total := 0.0
		for i in 4:
			total += from_weights[order[i]]
		for i in 4:
			bones.append(from_bones[order[i]])
			weights.append(from_weights[order[i]] / maxf(total, 0.0001))
