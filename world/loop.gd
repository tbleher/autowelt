@tool
class_name Loop
extends GroundBody
## A looping built from its settings, also in the editor. The car enters along +Z
## and leaves to the side (+X), so that it does not meet its own entry. The curve
## tightens towards the top like real loops, which spreads the load at the bottom.

## Radius at the top. Entering needs about sqrt(5 · 9.8 · radius) m/s, more with
## the losses.
@export_range(3, 30, 0.5, "suffix:m") var top_radius := 12.0:
	set(value):
		top_radius = value
		_rebuild()
@export_range(3, 20, 0.5, "suffix:m") var width := 7.0:
	set(value):
		width = value
		_rebuild()
## How far the exit lies to the side of the entry. Too little, and the way down
## crosses the way up: about twice the width plus 2 m.
@export_range(0, 30, 0.5, "suffix:m") var side_shift := 16.0:
	set(value):
		side_shift = value
		_rebuild()
## Length of the flat ramps before and after the loop.
@export_range(0, 50, 1, "suffix:m") var run_length := 12.0:
	set(value):
		run_length = value
		_rebuild()
@export var material: Material:
	set(value):
		material = value
		_rebuild()

## How much stronger the springs of a car on the loop are. The load at the bottom
## is several times the weight; normal springs would bottom out and the body
## would hit the road. Only used while a wheel touches the loop.
@export_range(1, 10, 0.5) var suspension_boost := 3.0

const STEPS := 160
const THICKNESS := 0.4
const LIFT := 0.04
## Height of the rails that keep the car on the road.
const RAIL := 0.7


func _ready() -> void:
	# At the bottom the load is several times the weight and the springs bottom
	# out. Without friction the body slides instead of braking hard. The tyres do
	# not use it; they work by ray.
	if physics_material_override == null:
		physics_material_override = PhysicsMaterial.new()
		physics_material_override.friction = 0.0
	_rebuild()


## Lengthways direction of the entry and exit: slightly to the side, along the
## helix, so that a car driving straight ahead follows the road through the loop.
func get_direction() -> Vector3:
	return Vector3(side_shift / _loop_length(), 0.0, 1.0).normalized()


func _loop_length() -> float:
	return 4.0 * PI * top_radius


## Points along the middle of the road and the direction to the inside of the loop.
## The loop is drawn in the YZ plane and moved along X in step with the distance
## driven: a helix around a cylinder, on which straight lines stay straight.
func _centre_line() -> Array:
	var length := _loop_length()
	var drift := side_shift / length
	var points := []
	var profile := Vector2.ZERO  # x: forward (z), y: up
	var angle := 0.0
	var step := length / STEPS
	var run_steps := ceili(run_length / step)
	for i in range(-run_steps, STEPS + run_steps + 1):
		var s := i * step
		if i <= 0 or i >= STEPS:
			var flat := profile + Vector2(s - clampf(s, 0.0, length), 0.0) if i >= STEPS else Vector2(s, 0.0)
			points.append([Vector3(drift * s, 0.0, flat.x), Vector3.UP])
			continue
		var up := Vector2(-sin(angle), cos(angle))
		points.append([Vector3(drift * s, profile.y, profile.x), Vector3(0.0, up.y, up.x)])
		# Curvature 2 sin² adds up to one full turn and is largest at the top.
		var curvature := 4.0 * PI / length * pow(sin(PI * (s + step / 2.0) / length), 2.0)
		var middle := angle + curvature * step / 2.0
		angle += curvature * step
		profile += Vector2(cos(middle), sin(middle)) * step
	return points


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child in get_children():
		if child.has_meta("generated"):
			remove_child(child)
			child.queue_free()
	var line := _centre_line()
	var road := SurfaceTool.new()
	road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var rows := []
	for i in line.size():
		var point: Vector3 = line[i][0]
		var up: Vector3 = line[i][1]
		var ahead: Vector3 = (line[mini(i + 1, line.size() - 1)][0] - line[maxi(i - 1, 0)][0]).normalized()
		# Across the road is always along X, the axis of the helix.
		var side := Vector3.RIGHT * width / 2.0
		# A little above the ground, which would hide it; the ends meet the ground.
		var lift := 0.0 if i == 0 or i == line.size() - 1 else LIFT
		point += up * lift
		rows.append([point - side, point + side, point - side - up * THICKNESS, point + side - up * THICKNESS, point - side + up * RAIL, point + side + up * RAIL])
	for i in rows.size() - 1:
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		# Road (inside), underside, both edges and the rails.
		for quad: Array in [[a[0], b[0], a[1], b[1]], [a[3], b[3], a[2], b[2]], [a[2], b[2], a[4], b[4]], [a[5], b[5], a[3], b[3]]]:
			for corner: int in [0, 1, 2, 2, 1, 3]:
				road.set_uv(Vector2(corner % 2, i))
				road.add_vertex(quad[corner])
		# Only the road is solid, and only from the inside of the loop: a corner of
		# the car that dips into it is pushed out instead of catching on an edge.
		for corner: int in [0, 2, 1, 1, 2, 3]:
			faces.append([a[0], b[0], a[1], b[1]][corner])
		# The rails, solid from the road side.
		for corner: int in [0, 1, 2, 2, 1, 3]:
			faces.append([a[0], b[0], a[4], b[4]][corner])
		for corner: int in [0, 2, 1, 1, 2, 3]:
			faces.append([a[1], b[1], a[5], b[5]][corner])
	road.generate_normals()
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = road.commit()
	mesh_instance.material_override = material
	mesh_instance.set_meta("generated", true)
	add_child(mesh_instance)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.set_meta("generated", true)
	add_child(collision)
