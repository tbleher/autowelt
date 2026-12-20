@tool
class_name SlalomGate
extends LapGate
## A gate of a timed downhill: two poles with flags, standing on the ground.
## The car must pass between them; `half_width` is the distance of each pole from
## the marker. The poles are not solid. Move or turn the marker in the editor.

const POLE_HEIGHT := 2.6
const POLE_RADIUS := 0.07
const PASSED := Color(0.25, 0.85, 0.3)
const MISSED := Color(0.25, 0.25, 0.28)
const BANNER_HEIGHT := 5.5

## How far to each side of the marker a car counts as having missed the gate.
@export_range(2, 60, 0.5, "suffix:m") var reach := 13.0
@export var color := Color(0.9, 0.1, 0.1):
	set(value):
		color = value
		_rebuild()
## Text on a banner between the poles, such as START. Empty: an ordinary gate.
@export var banner := "":
	set(value):
		banner = value
		_rebuild()

var _parts: Array[Node3D] = []
var _material: StandardMaterial3D
var _queued := false


func _ready() -> void:
	set_notify_transform(Engine.is_editor_hint())
	_rebuild()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_rebuild()


func get_reach() -> float:
	return maxf(reach, half_width)


func show_state(state: State) -> void:
	if _material:
		_material.albedo_color = [color, PASSED, MISSED][state]


func _rebuild() -> void:
	if not _queued and is_inside_tree():
		_queued = true
		_build.call_deferred()


func _build() -> void:
	_queued = false
	for part in _parts:
		part.queue_free()
	_parts.clear()
	if not is_inside_tree():
		return
	_material = StandardMaterial3D.new()
	_material.albedo_color = color
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var height := BANNER_HEIGHT if banner else POLE_HEIGHT
	var tops: Array[Vector3] = []
	var tool := SurfaceTool.new()
	for side: float in [-1.0, 1.0]:
		var foot := Vector3(side * half_width, 0, 0)
		foot.y = _ground_below(foot)
		tops.append(foot + Vector3.UP * height)
		var pole := CylinderMesh.new()
		pole.top_radius = POLE_RADIUS
		pole.bottom_radius = POLE_RADIUS
		pole.height = height + 1.0  # the rest is in the ground
		pole.radial_segments = 6
		pole.rings = 0
		tool.append_from(pole, 0, Transform3D(Basis(), foot + Vector3.UP * (height - 1.0) / 2.0))
		if not banner:
			# The flags point away from the way through.
			var flag := QuadMesh.new()
			flag.size = Vector2(0.9, 0.7)
			tool.append_from(flag, 0, Transform3D(Basis(), foot + Vector3(side * 0.45, height - 0.4, 0)))
	if banner:
		# Level, at the height of the higher pole.
		var middle := (tops[0] + tops[1]) / 2.0
		middle.y = maxf(tops[0].y, tops[1].y) - 0.5
		var cloth := QuadMesh.new()
		cloth.size = Vector2(half_width * 2.0, 1.2)
		tool.append_from(cloth, 0, Transform3D(Basis(), middle))
		var text := Label3D.new()
		text.text = banner
		text.font_size = 128
		text.outline_size = 0
		text.pixel_size = 0.008
		text.double_sided = false
		# Readable for a car that drives towards it, along +Z.
		text.transform = Transform3D(Basis(Vector3.UP, PI), middle + Vector3(0, 0, -0.04))
		_add(text)
	var mesh := MeshInstance3D.new()
	mesh.mesh = tool.commit()
	mesh.material_override = _material
	mesh.visibility_range_end = 400.0
	_add(mesh)


func _add(part: Node3D) -> void:
	add_child(part, false, INTERNAL_MODE_BACK)
	_parts.append(part)


## Height of the terrain at a place, both in the marker's space. Levels without
## Terrain3D: the height of the marker.
func _ground_below(place: Vector3) -> float:
	var level := owner if owner else get_parent()
	for terrain in level.find_children("*", "Terrain3D", true, false) if level else []:
		var height: float = terrain.data.get_height(global_transform * place) if terrain.data else NAN
		if not is_nan(height):
			return height - global_position.y
	return 0.0
