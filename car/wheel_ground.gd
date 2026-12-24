class_name WheelGround
extends Node
## Works out what each wheel is doing: touching, on what ground, sliding.
## The tyre noise and the dust both read this.

class WheelInfo:
	var node: VehicleWheel3D
	var touching := false
	var ground: int = Ground.DIRT
	## The GroundBody below, or null (terrain, other bodies, in the air).
	var body: GroundBody
	## Standing on a built object that can move: marks would stay behind in the air.
	var on_movable := false
	var soft := false
	var dusty := true
	## Depth of the wheel's lowest point in water, and the height of the surface.
	var water_depth := 0.0
	var water_height := 0.0
	## How much the wheel slides, from 0 to 1.
	var slide := 0.0
	var contact_point := Vector3.ZERO

## Terrain textures by number, as listed in world/terrain_assets.tres.
enum Ground { ROCK, GRASS, DIRT, SAND, GRAVEL, MUD, FOREST, SNOW, COBBLESTONE, ASPHALT, ICE }

## Ground that rustles softly instead of crunching.
const SOFT: Array[int] = [Ground.GRASS, Ground.FOREST, Ground.SNOW]
## Ground that throws up dust.
const DUSTY: Array[int] = [Ground.DIRT, Ground.SAND, Ground.GRAVEL]
## Unpainted terrain is grass, except where it is steep enough to show rock.
const ROCK_NORMAL_Y := 0.75
## Seconds until a slide counts fully.
const SLIDE_TIME := 0.15

## Sideways speed of the rear wheels where skidding starts and is loudest.
@export_range(0, 5, 0.1, "suffix:m/s") var skid_start := 0.7
@export_range(0.5, 10, 0.1, "suffix:m/s") var skid_full := 3.0

## Ground to assume in a world without Terrain3D, such as the test world.
@export var ground_without_terrain := Ground.DIRT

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
	find_terrain.call_deferred(get_tree().root)


func _physics_process(delta: float) -> void:
	var water_height := _car.global_position.y + _car.water_depth
	for wheel in wheels:
		wheel.water_height = water_height
		wheel.water_depth = 0.0
		if _car.water_depth > 0.0:
			var bottom := wheel.node.global_position.y - wheel.node.wheel_radius
			wheel.water_depth = maxf(water_height - bottom, 0.0)
		wheel.touching = wheel.node.is_in_contact()
		var slide_limit := wheel.slide + delta / SLIDE_TIME
		wheel.slide = 0.0
		wheel.body = null
		wheel.on_movable = false
		if wheel.touching:
			wheel.contact_point = wheel.node.get_contact_point()
			# The body may just have been freed, with a level or a test strip.
			var contact := wheel.node.get_contact_body()
			wheel.body = contact as GroundBody if is_instance_valid(contact) else null
			var object := contact as BuiltObject if is_instance_valid(contact) else null
			if object:
				wheel.ground = object.get_ground()
				wheel.on_movable = not object.freeze
			else:
				wheel.on_movable = wheel.body != null and wheel.body.moving
				wheel.ground = wheel.body.ground if wheel.body else _get_ground(wheel.contact_point)
			wheel.soft = wheel.ground in SOFT
			wheel.dusty = wheel.ground in DUSTY and wheel.water_depth <= 0.0
			# Build up over a moment: wheels that hop over a bump report a full
			# slide for a single step.
			wheel.slide = minf(_get_slide(wheel.node), slide_limit)


## How much a wheel slides, from 0 to 1.
func _get_slide(wheel: VehicleWheel3D) -> float:
	var speed := _car.linear_velocity.length()
	var slide := (1.0 - wheel.get_skidinfo()) * clampf(speed / 8.0, 0.0, 1.0)
	# Steered wheels always point a little sideways, so only check the rear ones.
	if not wheel.use_as_steering:
		var offset := wheel.global_position - _car.to_global(_car.center_of_mass)
		var velocity := _car.linear_velocity + _car.angular_velocity.cross(offset)
		var sideways := absf(velocity.dot(_car.global_basis.x))
		slide = maxf(slide, smoothstep(skid_start, skid_full, sideways))
		# The handbrake locks the rear wheels.
		if _car.handbrake_on:
			slide = maxf(slide, clampf(speed / 12.0, 0.0, 0.9))
	return clampf(slide, 0.0, 1.0)


func _get_ground(point: Vector3) -> int:
	if not is_instance_valid(_terrain):
		return ground_without_terrain
	var data := _terrain.data
	if data.get_control_auto(point):
		return Ground.GRASS if data.get_normal(point).y > ROCK_NORMAL_Y else Ground.ROCK
	var base := data.get_control_base_id(point)
	var overlay := data.get_control_overlay_id(point)
	return overlay if data.get_control_blend(point) > 0.5 else base


## Looks for a Terrain3D in the given world. Without one, the ground comes from
## GroundBody nodes.
func find_terrain(world: Node) -> void:
	_terrain = null
	var found := world.find_children("*", "Terrain3D", true, false)
	if found:
		_terrain = found[0]
