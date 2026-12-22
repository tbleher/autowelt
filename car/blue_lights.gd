class_name BlueLights
extends Node3D
## Flashing blue lights for models that have blue lamps on the roof. The lamps
## are found by their colour field in the model's palette texture.

const LAMP_COLORS: Array[Vector2i] = [Vector2i(7, 3), Vector2i(5, 3)] # blue, red
const BLUE_LAMP := Vector2i(7, 3)
const PALETTE_FIELDS := Vector2(16, 4)

@export var color := Color(0.15, 0.4, 1.0)
## Length of one left-right cycle.
@export_range(0.2, 2, 0.05, "suffix:s") var cycle_time := 0.7
@export_range(0, 10, 0.1) var light_energy := 3.0
@export var flare_texture: Texture2D

## Whether the lights are switched on. Only matters if the model has any.
var active := true

var _time := 0.0
# One entry per side: {material, flares, light}
var _sides: Array[Dictionary] = []


## Whether the model has blue lamps at all.
func has_lamps() -> bool:
	return not _sides.is_empty()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("blue_lights"):
		active = not active


func _process(delta: float) -> void:
	_time = fmod(_time + delta, cycle_time)
	for i in _sides.size():
		# Each side flashes twice in its half of the cycle.
		var phase := fmod(_time / cycle_time + i * 0.5, 1.0)
		var lit := active and (phase < 0.14 or (phase > 0.22 and phase < 0.36))
		_sides[i].material.albedo_color = color.lerp(Color.WHITE, 0.45) if lit else color.darkened(0.55)
		_sides[i].flares.visible = lit
		_sides[i].light.visible = lit


## Builds the flashing lamps for a new model and removes the old ones.
func attach(body: Node3D) -> void:
	_sides.clear()
	for child in get_children():
		child.queue_free()
	var mesh := body.find_child("body", true, false) as MeshInstance3D
	if mesh == null:
		return
	var place := body.transform * mesh.transform
	for side: float in [1.0, -1.0]:
		var triangles := _find_lamps(mesh.mesh, side)
		if triangles.is_empty():
			return
		_add_side(triangles, place)


func _add_side(triangles: PackedVector3Array, place: Transform3D) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Slightly larger than the lamp below, to cover it.
	material.grow = true
	material.grow_amount = 0.012
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var groups: Array[AABB] = []
	for i in range(0, triangles.size(), 3):
		var box := AABB(place * triangles[i], Vector3.ZERO)
		for j in 3:
			var point := place * triangles[i + j]
			box = box.expand(point)
			tool.add_vertex(point)
		_add_to_group(groups, box)
	tool.generate_normals()
	var lamp := MeshInstance3D.new()
	lamp.mesh = tool.commit()
	lamp.material_override = material
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lamp)

	var flares := Node3D.new()
	add_child(flares)
	var center := Vector3.ZERO
	for box in groups:
		flares.add_child(_make_flare(box.get_center()))
		center += box.get_center() / groups.size()
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = light_energy
	light.omni_range = 9.0
	light.position = center + Vector3.UP * 0.3
	add_child(light)
	_sides.append({material = material, flares = flares, light = light})


func _make_flare(at: Vector3) -> Sprite3D:
	var flare := Sprite3D.new()
	flare.texture = flare_texture
	flare.pixel_size = 1.3 / flare_texture.get_width()
	flare.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	flare.modulate = Color(color.lerp(Color.WHITE, 0.3), 0.8)
	flare.position = at
	return flare


## Triangles that belong together, such as front and rear lamps, share a flare.
func _add_to_group(groups: Array[AABB], box: AABB) -> void:
	for i in groups.size():
		if groups[i].grow(0.15).intersects(box):
			groups[i] = groups[i].merge(box)
			return
	groups.append(box)


## Returns the triangles of the roof lamps on one side of the car.
func _find_lamps(mesh: Mesh, side: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	var has_blue := false
	var roof := mesh.get_aabb().end.y * 0.6
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			var middle := (points[indices[i]] + points[indices[i + 1]] + points[indices[i + 2]]) / 3.0
			var field := Vector2i((uvs[indices[i]] * PALETTE_FIELDS).floor())
			if middle.y < roof or field not in LAMP_COLORS:
				continue
			has_blue = has_blue or field == BLUE_LAMP
			if middle.x * side > 0.0:
				for j in 3:
					result.append(points[indices[i + j]])
	# The police car has one blue and one red lamp; both become blue. Models
	# without any blue lamp, such as the hatchback, get no flashing lights.
	return result if has_blue else PackedVector3Array()
