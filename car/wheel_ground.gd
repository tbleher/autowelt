class_name WheelGround
extends Node
## Works out what each wheel is doing: touching the ground, on grass, sliding.
## The tyre noise and the dust both read this.

class WheelInfo:
	var node: VehicleWheel3D
	var touching := false
	var on_grass := false
	## How much the wheel slides, from 0 to 1.
	var slide := 0.0
	var contact_point := Vector3.ZERO

## Painted terrain texture that counts as grass (see world/terrain_assets.tres).
const GRASS_TEXTURE := 1
## Unpainted terrain is grass, except where it is steep enough to show rock.
const ROCK_NORMAL_Y := 0.75

## Sideways speed of the rear wheels where skidding starts and is loudest.
@export_range(0, 5, 0.1, "suffix:m/s") var skid_start := 0.7
@export_range(0.5, 10, 0.1, "suffix:m/s") var skid_full := 3.0

var wheels: Array[WheelInfo] = []

var _terrain: Terrain3D

@onready var _car: Car = get_parent()


func _ready() -> void:
	# Run before the nodes that read the results.
	process_physics_priority = -1
	for child in _car.get_children():
		if child is VehicleWheel3D:
			var info := WheelInfo.new()
			info.node = child
			wheels.append(info)
	# Wait until the whole scene is ready, in case the world comes after the car.
	_find_terrain.call_deferred()


func _physics_process(_delta: float) -> void:
	for wheel in wheels:
		wheel.touching = wheel.node.is_in_contact()
		wheel.slide = 0.0
		if wheel.touching:
			wheel.contact_point = wheel.node.get_contact_point()
			wheel.on_grass = _is_grass(wheel.contact_point)
			wheel.slide = _get_slide(wheel.node)


## How much a wheel slides, from 0 to 1.
func _get_slide(wheel: VehicleWheel3D) -> float:
	var speed := _car.linear_velocity.length()
	var slide := (1.0 - wheel.get_skidinfo()) * clampf(speed / 8.0, 0.0, 1.0)
	if wheel.use_as_traction:
		var offset := wheel.global_position - _car.to_global(_car.center_of_mass)
		var velocity := _car.linear_velocity + _car.angular_velocity.cross(offset)
		var sideways := absf(velocity.dot(_car.global_basis.x))
		slide = maxf(slide, smoothstep(skid_start, skid_full, sideways))
		# The handbrake locks the rear wheels.
		if wheel.brake >= _car.handbrake_strength:
			slide = maxf(slide, clampf(speed / 12.0, 0.0, 0.9))
	return clampf(slide, 0.0, 1.0)


func _is_grass(point: Vector3) -> bool:
	if not is_instance_valid(_terrain):
		return false
	var data := _terrain.data
	if data.get_control_auto(point):
		return data.get_normal(point).y > ROCK_NORMAL_Y
	var base := data.get_control_base_id(point)
	var overlay := data.get_control_overlay_id(point)
	return (overlay if data.get_control_blend(point) > 0.5 else base) == GRASS_TEXTURE


func _find_terrain() -> void:
	var found := get_tree().root.find_children("*", "Terrain3D", true, false)
	if found:
		_terrain = found[0]
