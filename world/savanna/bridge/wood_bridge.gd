@tool
class_name WoodBridge
extends Node3D
## A wooden bridge along Z, slightly arched, on pillars. Built in code from its settings,
## like the ferry. The node stands in the middle, at the height of the bridge's ends.

const PART := 2.0

@export_range(10, 200, 1, "suffix:m") var length := 68.0:
	set(value):
		length = value
		_rebuild()
@export_range(3, 20, 0.1, "suffix:m") var width := 6.0:
	set(value):
		width = value
		_rebuild()
## How much higher the middle is than the ends.
@export_range(0, 10, 0.1, "suffix:m") var arch := 1.6:
	set(value):
		arch = value
		_rebuild()
## How far the end at +Z is above the one at -Z.
@export_range(-10, 10, 0.05, "suffix:m") var rise := 0.0:
	set(value):
		rise = value
		_rebuild()
@export_range(0, 30, 0.5, "suffix:m") var pillar_depth := 9.0:
	set(value):
		pillar_depth = value
		_rebuild()
@export var wood_color := Color(0.45, 0.32, 0.2)


func _ready() -> void:
	_rebuild()


## Height of the road above the node.
func get_height(z: float) -> float:
	var t := z / length
	return arch * (1.0 - 4.0 * t * t) + rise * t


func _rebuild() -> void:
	if not is_node_ready():
		return
	for child in get_children(true):
		if child.has_meta(&"built"):
			child.free()
	var body := GroundBody.new()
	body.ground = WheelGround.Ground.COBBLESTONE
	body.set_meta(&"built", true)
	add_child(body, false, INTERNAL_MODE_BACK)
	var boxes := Boxes.new()
	var road := PackedVector3Array()
	var count := roundi(length / PART)
	for i in count:
		var from := Vector3(0, 0, length * (float(i) / count - 0.5))
		var to := Vector3(0, 0, length * (float(i + 1) / count - 0.5))
		from.y = get_height(from.z)
		to.y = get_height(to.z)
		var along := to - from
		var turned := Basis(Vector3.RIGHT, -atan2(along.y, along.z))
		var middle := (from + to) / 2.0
		for k in 4:
			boxes.add(Vector3(width, 0.14, PART / 4.0 - 0.03), middle + along * ((k + 0.5) / 4.0 - 0.5) + turned.y * -0.07,
					0.82 + 0.06 * ((i * 4 + k) * 7 % 5), turned)
		for x: float in [-1, 1]:
			var side := Vector3(x * (width / 2.0 - 0.1), 0, 0)
			boxes.add(Vector3(0.3, 0.4, along.length()), middle + side * 0.8 + turned.y * -0.34, 0.6, turned)
			boxes.add(Vector3(0.14, 0.16, along.length()), middle + side + turned.y * 1.0, 0.95, turned)
			boxes.add(Vector3(0.1, 0.12, along.length()), middle + side + turned.y * 0.55, 0.85, turned)
			boxes.add(Vector3(0.2, 1.15, 0.2), from + side + Vector3.UP * 0.5, 0.7)
			if i % 5 == 2:
				boxes.add(Vector3(0.45, pillar_depth, 0.45), middle + side * 0.85 + Vector3.DOWN * (pillar_depth / 2.0 + 0.3), 0.55)
			# Rails that cars cannot climb.
			var rail := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.2, 1.6, along.length() + 0.05)
			rail.shape = box
			rail.transform = Transform3D(turned, middle + side + turned.y * 0.7)
			body.add_child(rail)
		if i % 5 == 2:
			boxes.add(Vector3(width, 0.35, 0.35), middle + Vector3.DOWN * 0.7, 0.6)
		var half := Vector3(width / 2.0, 0, 0)
		road.append_array([from - half, from + half, to + half, from - half, to + half, to - half])
	# One smooth surface, or wheels would feel every edge.
	var surface := ConcavePolygonShape3D.new()
	surface.backface_collision = true
	surface.set_faces(road)
	var shape := CollisionShape3D.new()
	shape.shape = surface
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = boxes.commit(wood_color)
	body.add_child(mesh)
