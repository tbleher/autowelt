class_name TireSound
extends Node3D
## Tyre noise: rolling on dirt or grass, plus loose ground when sliding.

## Painted terrain texture that counts as grass (see world/terrain_assets.tres).
const GRASS_TEXTURE := 1
## Unpainted terrain is grass, except where it is steep enough to show rock.
const ROCK_NORMAL_Y := 0.75

@export_range(-40, 6, 0.5, "suffix:dB") var rolling_volume_db := -7.0
@export_range(-40, 6, 0.5, "suffix:dB") var skid_volume_db := -3.0
## Speed at which the rolling noise reaches full volume.
@export_range(20, 200, 5, "suffix:km/h") var full_volume_speed_kmh := 90.0
## Sideways speed of the rear wheels where skidding starts and is loudest.
@export_range(0, 5, 0.1, "suffix:m/s") var skid_start := 0.7
@export_range(0.5, 10, 0.1, "suffix:m/s") var skid_full := 3.0

var grass := 0.0
var skid := 0.0

var _contact := 0.0
var _terrain: Terrain3D
var _wheels: Array[VehicleWheel3D] = []

@onready var _car: Car = get_parent()
@onready var _dirt_player: AudioStreamPlayer3D = $Dirt
@onready var _grass_player: AudioStreamPlayer3D = $Grass
@onready var _skid_player: AudioStreamPlayer3D = $Skid


func _ready() -> void:
	for child in _car.get_children():
		if child is VehicleWheel3D:
			_wheels.append(child)
	# Wait until the whole scene is ready, in case the world comes after the car.
	_find_terrain.call_deferred()


func _physics_process(delta: float) -> void:
	var touching := 0
	var on_grass := 0
	var slide := 0.0
	for wheel in _wheels:
		if not wheel.is_in_contact():
			continue
		touching += 1
		if _is_grass(wheel.get_contact_point()):
			on_grass += 1
		slide = maxf(slide, _get_slide(wheel))

	var blend := 1.0 - exp(-12.0 * delta)
	_contact = lerpf(_contact, float(touching) / _wheels.size(), blend)
	skid = lerpf(skid, slide, blend)
	if touching > 0:
		grass = lerpf(grass, float(on_grass) / touching, blend)

	var speed := _car.linear_velocity.length() * 3.6
	var pace := clampf(speed / full_volume_speed_kmh, 0.0, 1.0)
	var rolling := db_to_linear(rolling_volume_db) * pow(pace, 0.8) * _contact
	_dirt_player.volume_linear = rolling * sqrt(1.0 - grass)
	_grass_player.volume_linear = rolling * sqrt(grass) * 0.8
	_skid_player.volume_linear = db_to_linear(skid_volume_db) * skid

	_dirt_player.pitch_scale = lerpf(0.65, 1.25, pace)
	_grass_player.pitch_scale = lerpf(0.7, 1.2, pace)
	# Sliding on grass sounds duller than on dirt.
	_skid_player.pitch_scale = lerpf(0.8, 1.1, pace) * lerpf(1.0, 0.75, grass)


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
