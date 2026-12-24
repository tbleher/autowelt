class_name GrassField
extends Node3D
## Tall grass in patches, on the ground types given, made at start from the terrain. It is
## only drawn nearby. Animals can hide in it; cars drive through.

const AREA_SIZE := 60.0

@export_range(0, 300, 1) var patches := 95
@export_range(1, 1000, 1) var tufts_per_patch := 130
@export_range(2, 50, 0.5, "suffix:m") var patch_radius := 13.0
## The square around this node that is filled.
@export_range(50, 1024, 1, "suffix:m") var size := 940.0
@export var grounds: Array[WheelGround.Ground] = [WheelGround.Ground.GRASS]
@export var color := Color(0.8, 0.66, 0.32)
@export_range(0.2, 3, 0.05, "suffix:m") var height := 1.5
@export_range(20, 300, 5, "suffix:m") var visible_distance := 110.0
@export var random_seed := 1


func _ready() -> void:
	var found := owner.find_children("*", "Terrain3D", true, false) if owner else []
	if found.is_empty():
		return
	var data := (found[0] as Terrain3D).data
	var random := RandomNumberGenerator.new()
	random.seed = random_seed
	var places: Dictionary[Vector2i, Array] = {}
	var middle := Vector3()
	for i in patches * tufts_per_patch:
		if i % tufts_per_patch == 0:
			middle = global_position + Vector3(random.randf_range(-0.5, 0.5), 0, random.randf_range(-0.5, 0.5)) * size
		var away := patch_radius * sqrt(random.randf()) * random.randf_range(0.6, 1.3)
		var at := middle + Vector3(away, 0, 0).rotated(Vector3.UP, random.randf() * TAU)
		var turn := random.randf() * TAU
		var tall := random.randf_range(0.65, 1.2) * height
		at.y = data.get_height(at)
		if is_nan(at.y) or at.y < 1.0 or data.get_normal(at).y < 0.85:
			continue
		var ground: int = data.get_control_base_id(at)
		if data.get_control_auto(at):
			ground = WheelGround.Ground.GRASS
		elif data.get_control_blend(at) > 0.3:
			ground = data.get_control_overlay_id(at)
		if ground not in grounds:
			continue
		var area := Vector2i(floori(at.x / AREA_SIZE), floori(at.z / AREA_SIZE))
		places.get_or_add(area, []).append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(1.7, tall, 1.7)), at))
	var tuft := _make_tuft()
	for area in places:
		var origin := Vector3(area.x + 0.5, 0.0, area.y + 0.5) * AREA_SIZE
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = tuft
		multimesh.instance_count = places[area].size()
		for i in places[area].size():
			multimesh.set_instance_transform(i, (places[area][i] as Transform3D).translated(-origin))
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multimesh
		instance.top_level = true
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.visibility_range_end = visible_distance
		add_child(instance)
		instance.global_position = origin


## Blades leaning outwards, darker at the foot, 1 m high.
func _make_tuft() -> ArrayMesh:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_normal(Vector3.UP)
	for i in 12:
		var angle := TAU * i / 12.0 + random.randf()
		var out := Vector3(cos(angle), 0, sin(angle))
		var foot := out * random.randf_range(0.05, 0.4)
		var side := Vector3(-out.z, 0, out.x) * 0.05
		var tip := foot + out * random.randf_range(0.1, 0.4) + Vector3.UP * random.randf_range(0.6, 1.0)
		surface.set_color(color.darkened(0.35))
		surface.add_vertex(foot - side)
		surface.add_vertex(foot + side)
		surface.set_color(color.lightened(random.randf_range(0.0, 0.2)))
		surface.add_vertex(tip)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 1.0
	var mesh := surface.commit()
	mesh.surface_set_material(0, material)
	return mesh
