class_name CarDirt
extends Node
## Vehicles get dirty on soft ground and in muddy water, and clean again in water, under a
## Waterfall, beside an erupting Geyser or in a CarWash. The dirt is drawn over the model (dirt.gdshader) and takes on the colour of the ground driven through.
## Each vehicle keeps its own dirt while another one is driven.

## Group of everything that washes cars standing in it. Its nodes have a `wash_rate` (dirt per
## second) and `shower(place)`, how much of a car with its middle there is washed, 0 to 1.
const WASHERS := &"car_washers"

## Dirt per second at 30 km/h with all wheels on that ground; 1 is as dirty as it
## gets. Ground that is not listed adds none.
@export var rates: Dictionary[WheelGround.Ground, float] = {
	WheelGround.Ground.MUD: 0.06,
	WheelGround.Ground.DIRT: 0.012,
	WheelGround.Ground.SAND: 0.01,
	WheelGround.Ground.FOREST: 0.01,
	WheelGround.Ground.SNOW: 0.012,
	WheelGround.Ground.GRAVEL: 0.006,
	WheelGround.Ground.GRASS: 0.004,
	WheelGround.Ground.ROCK: 0.002,
}
## Colour of the dirt each ground leaves, darker than its dust: it is wet.
@export var colors: Dictionary[WheelGround.Ground, Color] = {
	WheelGround.Ground.MUD: Color(0.3, 0.22, 0.14),
	WheelGround.Ground.DIRT: Color(0.42, 0.31, 0.2),
	WheelGround.Ground.SAND: Color(0.72, 0.62, 0.45),
	WheelGround.Ground.FOREST: Color(0.34, 0.27, 0.17),
	WheelGround.Ground.SNOW: Color(0.86, 0.89, 0.93),
	WheelGround.Ground.GRAVEL: Color(0.5, 0.48, 0.44),
	WheelGround.Ground.GRASS: Color(0.36, 0.34, 0.19),
	WheelGround.Ground.ROCK: Color(0.5, 0.48, 0.45),
}
## Sliding throws up this many times as much.
@export_range(1, 5, 0.5) var slide_factor := 2.5
## Dirt washed off per second in water up to the doors, driving at 10 km/h or more.
@export_range(0, 2, 0.05, "suffix:1/s") var wash_rate := 0.3

## 0 clean, 1 as dirty as it gets.
var amount := 0.0:
	set(value):
		amount = clampf(value, 0.0, 1.0)
var color := Color(0.42, 0.31, 0.2)

var _material := ShaderMaterial.new()
var _meshes: Array[MeshInstance3D] = []
var _shown := false
## Dirt and colour of the vehicles not being driven, by CarSpec.
var _kept: Dictionary[CarSpec, Array] = {}
var _spec: CarSpec

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"
@onready var _model: Node3D = $"../Model"


func _ready() -> void:
	_material.shader = preload("res://car/dirt.gdshader")
	_car.vehicle_changed.connect(_on_vehicle_changed)
	if _car.spec:
		_on_vehicle_changed(_car.spec)


func _physics_process(delta: float) -> void:
	var speed := _car.linear_velocity.length()
	var shower := 0.0
	for washer in get_tree().get_nodes_in_group(WASHERS):
		shower = maxf(shower, washer.wash_rate * washer.shower(_car.global_position))
	if shower > 0.0:
		amount -= shower * delta
		return
	var added := 0.0
	var added_color := Color(0, 0, 0, 0)
	if _car.water_depth > 0.0 and _car.water_muddy:
		# Splashing through brown water: like mud, even when standing.
		added = rates.get(WheelGround.Ground.MUD, 0.0) * (0.3 + clampf(speed / 8.3, 0.0, 2.0)) * delta
		added_color = colors.get(WheelGround.Ground.MUD, color) * added
	for wheel in _ground.wheels:
		if not wheel.touching or wheel.water_depth > 0.0:
			continue
		var rate: float = rates.get(wheel.ground, 0.0)
		if rate <= 0.0:
			continue
		var dirt := rate * clampf(speed / 8.3, 0.0, 2.0) * (1.0 + (slide_factor - 1.0) * wheel.slide)
		dirt *= delta / _ground.wheels.size()
		added += dirt
		added_color += colors.get(wheel.ground, color) * dirt
	if added > 0.0:
		# Fresh dirt counts more for the colour than its share, so the colour changes visibly.
		color = color.lerp(added_color / added, clampf(added / maxf(amount, 0.05) * 2.0, 0.0, 1.0))
		amount += added * (1.0 - amount * 0.5)
	if _car.water_depth > 0.0 and not _car.water_muddy:
		var depth := clampf(_car.water_depth / 0.8, 0.2, 1.0)
		amount -= wash_rate * depth * (0.3 + 0.7 * clampf(speed / 2.8, 0.0, 1.0)) * delta


func _process(_delta: float) -> void:
	var show := amount > 0.005
	if show != _shown:
		_shown = show
		for mesh in _meshes:
			if is_instance_valid(mesh):
				mesh.material_overlay = _material if show else null
	if show:
		_material.set_shader_parameter("to_car", Projection(_car.get_global_transform_interpolated().affine_inverse()))
		_material.set_shader_parameter("amount", amount)
		_material.set_shader_parameter("dirt_color", color)


func _on_vehicle_changed(spec: CarSpec) -> void:
	if _spec:
		_kept[_spec] = [amount, color]
	_spec = spec
	var state: Array = _kept.get(spec, [0.0, Color(0.42, 0.31, 0.2)])
	amount = state[0]
	color = state[1]
	# The model was just replaced: the old meshes are being freed.
	_meshes.clear()
	var bounds := AABB()
	for mesh: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mesh.is_queued_for_deletion() or _is_light(mesh):
			continue
		_meshes.append(mesh)
		var box := _car.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	_material.set_shader_parameter("height_range", Vector2(bounds.position.y, bounds.end.y))
	_material.set_shader_parameter("length_range", Vector2(bounds.position.z, bounds.end.z))
	var front := (_car.get_node("WheelFrontLeft") as Node3D).position.z
	var back := (_car.get_node("WheelRearLeft") as Node3D).position.z
	_material.set_shader_parameter("axles", Vector2(front, back))
	_shown = false
	for mesh in _meshes:
		mesh.material_overlay = null


func _is_light(mesh: Node) -> bool:
	var node := mesh
	while node and node != _model:
		if node is BlueLights or node is CarLights:
			return true
		node = node.get_parent()
	return false
