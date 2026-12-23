class_name StreetLights
extends Node3D
## Switches on the town's street lamps when it is dark. Finds every lamp model in the level
## at start, so lamps added in the editor need no setup. Their light casts no shadows and
## fades out far away, where it would only cost time.

## The lamp model, and in its space the middle and size of the lit plate below its head.
const LAMP := "res://world/town/parts/roads/light-curved.glb"
const PLATE := Vector3(0, 7.82, -1.8)
const PLATE_SIZE := Vector3(0.56, 0.03, 1.15)
## Below this TimeOfDay.brightness the lamps are on, like the vehicles' lights.
const DARK := 0.6

@export var color := Color(1.0, 0.82, 0.55)
@export_range(0, 20, 0.1) var energy := 5.0
@export_range(5, 40, 0.5, "suffix:m") var reach := 15.0
## Half the angle of the cone.
@export_range(10, 85, 1, "suffix:°") var angle := 62.0
## The light on the ground fades out between these distances from the camera; the lamps glow on.
@export_range(20, 400, 5, "suffix:m") var fade_begin := 110.0
@export_range(0, 200, 5, "suffix:m") var fade_length := 40.0

## The browser's renderer adds light in screen colours, which looks brighter, and phones are
## slower: there the energy is multiplied by this and the light fades out nearer.
@export_group("Compatibility renderer")
@export_range(0.0, 1.0, 0.05) var energy_factor := 0.6
@export_range(20, 400, 5, "suffix:m") var fade_begin_there := 70.0

## That renderer lights an object with 8 lights at most (project setting
## `max_lights_per_object`). Leaves some for headlights and the car wash.
const LIGHTS_PER_GROUND := 5
const SMALLEST_GROUND := 10.0

var _lights: Array[SpotLight3D] = []


func _ready() -> void:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		energy *= energy_factor
		fade_begin = fade_begin_there
	var places: Array[Transform3D] = []
	for node: Node3D in owner.find_children("*", "Node3D", true, false):
		if node.scene_file_path == LAMP:
			places.append(global_transform.affine_inverse() * node.global_transform)
	for place in places:
		_add_light(place)
	_add_plates(places)
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		split_grounds()
	_process(0.0)


func _process(_delta: float) -> void:
	visible = TimeOfDay.brightness < DARK


func _add_light(place: Transform3D) -> void:
	var light := SpotLight3D.new()
	light.position = place * PLATE
	light.rotation.x = -PI / 2.0
	light.light_color = color
	light.light_energy = energy
	light.light_specular = 0.2
	light.spot_range = reach
	light.spot_angle = angle
	light.spot_attenuation = 0.8
	light.spot_angle_attenuation = 0.7
	light.distance_fade_enabled = true
	light.distance_fade_begin = fade_begin
	light.distance_fade_length = fade_length
	add_child(light)
	_lights.append(light)


## The glowing plates of all lamps, drawn at once.
func _add_plates(places: Array[Transform3D]) -> void:
	var box := BoxMesh.new()
	box.size = PLATE_SIZE
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color.lerp(Color.WHITE, 0.5)
	box.material = material
	var plates := MultiMesh.new()
	plates.transform_format = MultiMesh.TRANSFORM_3D
	plates.mesh = box
	plates.instance_count = places.size()
	for i in places.size():
		plates.set_instance_transform(i, places[i].translated_local(PLATE))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = plates
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


## Cuts large flat grounds, such as the meadow, into pieces that few enough lamps reach.
## Otherwise most lamps would leave them dark in the browser. Returns the pieces.
func split_grounds() -> Array[MeshInstance3D]:
	var pieces: Array[MeshInstance3D] = []
	for ground: MeshInstance3D in owner.find_children("*", "MeshInstance3D", true, false):
		var plane := ground.mesh as PlaneMesh
		if plane == null:
			continue
		var whole := Rect2(-plane.size / 2.0, plane.size)
		if _count_lights(ground, whole) <= LIGHTS_PER_GROUND:
			continue
		var open: Array[Rect2] = [whole]
		while not open.is_empty():
			var part: Rect2 = open.pop_back()
			if _count_lights(ground, part) > LIGHTS_PER_GROUND and part.size[part.size.max_axis_index()] > SMALLEST_GROUND:
				# In two, across the longer side.
				var half := part.size
				half[half.max_axis_index()] /= 2.0
				open.append(Rect2(part.position, half))
				open.append(Rect2(part.end - half, half))
				continue
			var piece := MeshInstance3D.new()
			var mesh := PlaneMesh.new()
			mesh.size = part.size
			mesh.material = ground.get_active_material(0)
			piece.mesh = mesh
			piece.cast_shadow = ground.cast_shadow
			ground.add_child(piece)
			var middle := part.get_center()
			piece.position = Vector3(middle.x, 0, middle.y)
			pieces.append(piece)
		ground.mesh = null
	return pieces


## How many lamps reach a part of a ground, which is given in the ground's space.
func _count_lights(ground: Node3D, part: Rect2) -> int:
	var count := 0
	for light in _lights:
		var at := ground.to_local(light.global_position)
		var flat := Vector2(at.x, at.z)
		if flat.distance_to(flat.clamp(part.position, part.end)) < reach:
			count += 1
	return count
