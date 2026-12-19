class_name TireMarks
extends Node
## Draws strips on the ground behind the wheels: everywhere on soft ground such as
## snow, elsewhere only when sliding or braking hard. The strips belong to the
## level, so they vanish with it. The terrain itself is never changed.

## The wheels of one piece of track share a mesh. When it is full the next one
## is started; the oldest piece is removed.
const POINTS_PER_PIECE := 200
const FADE_TIME := 3.0
## A jump larger than this is a reset, not driving.
const MAX_GAP := 3.0
const MIN_STRENGTH := 0.04
const CONTACT_LENGTH := 0.4

## Visibility of the track of a rolling wheel. Ground that is not listed shows none.
@export var rolling: Dictionary[WheelGround.Ground, float] = {
	WheelGround.Ground.SNOW: 0.75,
	WheelGround.Ground.MUD: 0.6,
	WheelGround.Ground.SAND: 0.5,
	WheelGround.Ground.DIRT: 0.22,
}
## Visibility of the marks of a wheel that slides fully. Not listed means none.
@export var sliding: Dictionary[WheelGround.Ground, float] = {
	WheelGround.Ground.GRASS: 0.85,
	WheelGround.Ground.DIRT: 0.7,
	WheelGround.Ground.SAND: 0.8,
	WheelGround.Ground.GRAVEL: 0.5,
	WheelGround.Ground.MUD: 0.85,
	WheelGround.Ground.FOREST: 0.75,
	WheelGround.Ground.SNOW: 1.0,
	WheelGround.Ground.COBBLESTONE: 0.5,
	WheelGround.Ground.ASPHALT: 0.65,
	WheelGround.Ground.ICE: 0.35,
}
@export var colors: Dictionary[WheelGround.Ground, Color] = {
	WheelGround.Ground.GRASS: Color(0.19, 0.13, 0.07),
	WheelGround.Ground.DIRT: Color(0.23, 0.12, 0.06),
	WheelGround.Ground.SAND: Color(0.5, 0.4, 0.26),
	WheelGround.Ground.GRAVEL: Color(0.2, 0.18, 0.16),
	WheelGround.Ground.MUD: Color(0.12, 0.08, 0.05),
	WheelGround.Ground.FOREST: Color(0.14, 0.09, 0.05),
	WheelGround.Ground.SNOW: Color(0.42, 0.51, 0.66),
	WheelGround.Ground.COBBLESTONE: Color(0.05, 0.05, 0.05),
	WheelGround.Ground.ASPHALT: Color(0.03, 0.03, 0.03),
	WheelGround.Ground.ICE: Color(0.9, 0.95, 1.0),
}
@export_range(0.05, 1, 0.01, "suffix:m") var tire_width := 0.3
## Length of all marks together, for each wheel. The oldest ones disappear.
@export_range(0, 5000, 100, "suffix:m") var max_length := 1500.0
## Distance between two points of a strip.
@export_range(0.1, 2, 0.05, "suffix:m") var spacing := 0.4
## Marks are invisible from further away, where the terrain is less detailed.
@export_range(20, 300, 5, "suffix:m") var view_distance := 110.0
@export var material: ShaderMaterial

class Strip:
	var drawing := false
	var last := Vector3.ZERO
	var last_strength := 0.0
	## Length so far; keeps the tread pattern running on.
	var length := 0.0
	## Index of the last pair of points in the current piece, or -1.
	var pair := -1
	var left := Vector3.ZERO
	var right := Vector3.ZERO
	var normal := Vector3.UP
	var color := Color()
	var tread := 0.0

var _holder: Node3D
var _pieces: Array[MeshInstance3D] = []
var _strips: Array[Strip] = []
var _changed := false

var _points := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _uvs := PackedVector2Array()
var _treads := PackedVector2Array()
var _triangles := PackedInt32Array()

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"


## Starts with clean ground in a new level.
func enter_world(world: Node3D) -> void:
	_holder = Node3D.new()
	_holder.name = "TireMarks"
	_holder.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_holder.top_level = true
	world.add_child(_holder)
	_pieces.clear()
	_strips.clear()
	for wheel in _ground.wheels:
		_strips.append(Strip.new())
	_start_piece()


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_holder):
		return
	for i in _strips.size():
		_update_strip(_strips[i], _ground.wheels[i])
	if _changed:
		_changed = false
		_update_mesh()


func _update_strip(strip: Strip, wheel: WheelGround.WheelInfo) -> void:
	var strength := _get_strength(wheel)
	if strength < MIN_STRENGTH:
		# Let the strip run out instead of cutting it off.
		if strip.drawing and wheel.touching and strip.last_strength > MIN_STRENGTH:
			strength = 0.0
		else:
			strip.drawing = false
			return
	if not strip.drawing:
		strip.drawing = true
		strip.pair = -1
		strip.last = wheel.contact_point
		strip.last_strength = 0.0
		return
	var step := wheel.contact_point - strip.last
	var distance := step.length()
	if distance < spacing:
		return
	if distance > MAX_GAP:
		strip.drawing = false
		return

	var normal := wheel.node.get_contact_normal()
	var direction := step / distance
	var side := direction.cross(normal).normalized()
	# A wheel that slides sideways leaves a mark as wide as its contact patch.
	var sideways := absf(direction.dot(wheel.node.global_basis.x.normalized()))
	var half := lerpf(tire_width, CONTACT_LENGTH, minf(sideways, 1.0)) * 0.5 * side
	var color: Color = colors.get(wheel.ground, Color(0.1, 0.1, 0.1))
	color = color.srgb_to_linear()
	if _points.size() >= POINTS_PER_PIECE * 2:
		_update_mesh()
		_start_piece()
	if strip.pair < 0:
		if strip.last_strength <= 0.0:
			strip.left = strip.last - half
			strip.right = strip.last + half
			strip.normal = normal
			strip.color = Color(color, 0.0)
			strip.tread = 1.0 - wheel.slide
		_add_pair(strip)
	strip.left = wheel.contact_point - half
	strip.right = wheel.contact_point + half
	strip.normal = normal
	strip.color = Color(color, strength)
	strip.tread = 1.0 - wheel.slide
	strip.length += distance
	var before := strip.pair
	_add_pair(strip)
	for corner: int in [0, 1, 2, 2, 1, 3]:
		_triangles.append((before if corner < 2 else strip.pair) + corner % 2)
	strip.last = wheel.contact_point
	strip.last_strength = strength
	_changed = true
	if strength <= 0.0:
		strip.drawing = false


func _get_strength(wheel: WheelGround.WheelInfo) -> float:
	if not wheel.touching or wheel.water_depth > 0.0:
		return 0.0
	var speed := _car.linear_velocity.length()
	var slide := smoothstep(0.2, 0.8, wheel.slide)
	slide = maxf(slide, smoothstep(0.5, 1.0, _car.braking) * smoothstep(4.0, 10.0, speed) * 0.9)
	var strength := maxf(rolling.get(wheel.ground, 0.0), sliding.get(wheel.ground, 0.0) * slide)
	return clampf(strength, 0.0, 1.0)


func _add_pair(strip: Strip) -> void:
	strip.pair = _points.size()
	for side in 2:
		_points.append(strip.right if side else strip.left)
		_normals.append(strip.normal)
		_colors.append(strip.color)
		_uvs.append(Vector2(side, strip.length))
		_treads.append(Vector2(strip.tread, 0.0))


func _start_piece() -> void:
	_points.clear()
	_normals.clear()
	_colors.clear()
	_uvs.clear()
	_treads.clear()
	_triangles.clear()
	for strip in _strips:
		strip.pair = -1
	var piece := MeshInstance3D.new()
	piece.mesh = ArrayMesh.new()
	piece.material_override = material
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.visibility_range_end = view_distance + 30.0
	_holder.add_child(piece)
	_pieces.append(piece)
	var wheels := maxi(_strips.size(), 1)
	if (_pieces.size() - 1) * POINTS_PER_PIECE * spacing / wheels > max_length:
		var oldest: MeshInstance3D = _pieces.pop_front()
		var fade := oldest.create_tween()
		fade.tween_property(oldest, "transparency", 1.0, FADE_TIME)
		fade.tween_callback(oldest.queue_free)


func _update_mesh() -> void:
	if _triangles.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_TEX_UV2] = _treads
	arrays[Mesh.ARRAY_INDEX] = _triangles
	var mesh: ArrayMesh = _pieces.back().mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
