class_name FollowCamera
extends Camera3D
## Follows the target from behind and stays in front of obstacles.
## Runs in the physics step; physics interpolation smooths it between steps.

const MAX_HEIGHT_LAG := 0.4

@export var target: Node3D
@export_range(2, 20, 0.1, "suffix:m") var distance := 6.5
@export_range(0.5, 10, 0.1, "suffix:m") var height := 2.4
## Height above the target's origin that the camera looks at.
@export_range(0, 5, 0.1, "suffix:m") var look_height := 1.2
## How quickly the camera swings behind the car. Higher is stiffer.
@export_range(0.5, 20, 0.1) var turn_speed := 4.0
## How quickly the camera follows changes in height.
@export_range(0.5, 20, 0.1) var height_speed := 8.0
## How much the camera tilts with the car on slopes. 0 stays level.
@export_range(0, 1, 0.05) var slope_follow := 0.8
## How quickly the camera adapts to a new slope.
@export_range(0.5, 20, 0.1) var slope_speed := 3.0
## Physics layers that block the camera. Trees are on layer 2 and are ignored,
## because thin trunks passing by would make the camera jump.
@export_flags_3d_physics var obstacle_mask := 1
## A jump larger than this (such as a reset) moves the camera immediately.
@export var snap_distance := 15.0

var _yaw := 0.0
var _pitch := 0.0
var _focus := Vector3.ZERO


func _ready() -> void:
	# Run after the target has moved.
	process_physics_priority = 10
	if target:
		_snap()


func _physics_process(delta: float) -> void:
	if target == null:
		return
	if _focus.distance_to(_target_focus()) > snap_distance:
		_snap()
		return

	# When the car points nearly straight up or down its heading means nothing.
	if absf(target.global_basis.z.y) < 0.9:
		_yaw = lerp_angle(_yaw, _target_yaw(), 1.0 - exp(-turn_speed * delta))
		_pitch = lerpf(_pitch, _target_pitch(), 1.0 - exp(-slope_speed * delta))
	var goal := _target_focus()
	var smooth_y := lerpf(_focus.y, goal.y, 1.0 - exp(-height_speed * delta))
	# Limit the lag, or the focus ends up inside the hill on fast climbs.
	goal.y = clampf(smooth_y, goal.y - MAX_HEIGHT_LAG, goal.y + MAX_HEIGHT_LAG)
	_focus = goal
	_update_transform()


func _snap() -> void:
	_yaw = _target_yaw()
	_pitch = _target_pitch()
	_focus = _target_focus()
	_update_transform()
	reset_physics_interpolation()


func _target_yaw() -> float:
	var forward := target.global_basis.z
	return atan2(forward.x, forward.z)


## Positive when the car points uphill.
func _target_pitch() -> float:
	return asin(clampf(target.global_basis.z.y, -1.0, 1.0)) * slope_follow


func _target_focus() -> Vector3:
	return target.global_position + Vector3.UP * look_height


func _update_transform() -> void:
	var behind := Vector3(-sin(_yaw) * cos(_pitch), -sin(_pitch), -cos(_yaw) * cos(_pitch))
	var wanted := _focus + behind * distance + Vector3.UP * (height - look_height)
	global_position = _avoid_obstacles(wanted)
	look_at(_focus)


func _avoid_obstacles(wanted: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(_focus, wanted, obstacle_mask)
	if target is CollisionObject3D:
		query.exclude = [target.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return wanted
	# Keep a small gap so the near plane does not cut into the surface.
	var length := maxf(_focus.distance_to(hit.position) - 0.3, 0.5)
	return _focus + _focus.direction_to(wanted) * length
