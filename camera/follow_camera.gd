class_name FollowCamera
extends Camera3D
## Follows the car from behind and stays in front of obstacles. The player can
## switch between several views; each vehicle sets its own height and distance.
## Runs in the physics step; physics interpolation smooths it between steps.

enum View { NORMAL, WIDE, BONNET }

const MAX_HEIGHT_LAG := 0.4

@export var target: Car
## The view at the start.
@export var view := View.NORMAL
## The wide view multiplies the height and distance of the vehicle by these.
@export_range(1, 4, 0.1) var wide_height := 1.8
@export_range(1, 4, 0.1) var wide_distance := 1.6
## How quickly the camera glides to the height and distance of a new view.
@export_range(0.5, 20, 0.1) var view_change_speed := 4.0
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
## How quickly the camera turns with the car on a loop, and back afterwards.
@export_range(0.5, 20, 0.1) var loop_turn_speed := 5.0
## A jump larger than this (such as a reset) moves the camera immediately.
@export var snap_distance := 15.0

var _yaw := 0.0
var _pitch := 0.0
var _focus := Vector3.ZERO
var _height := 0.0
var _distance := 0.0
## The camera's idea of up, rotated with the car on a loop. Everything else is
## worked out in this frame, as if the ground were level.
var _frame := Basis()


func _ready() -> void:
	# Run after the target has moved.
	process_physics_priority = 10
	if target:
		target.vehicle_changed.connect(_on_vehicle_changed)
		snap()


func _unhandled_input(event: InputEvent) -> void:
	if target and event.is_action_pressed("change_view"):
		set_view(wrapi(view + 1, 0, View.size()) as View)


func set_view(new_view: View) -> void:
	# Cut to and from the bonnet; gliding would pass through the car.
	var cut := new_view == View.BONNET or view == View.BONNET
	view = new_view
	if cut:
		snap()


func _on_vehicle_changed(_spec: CarSpec) -> void:
	if view == View.BONNET:
		snap()


func _physics_process(delta: float) -> void:
	if target == null:
		return
	_update_frame(delta)
	if _focus.distance_to(_target_focus()) > snap_distance:
		snap()
		return

	var blend := 1.0 - exp(-view_change_speed * delta)
	_height = lerpf(_height, _target_height(), blend)
	_distance = lerpf(_distance, _target_distance(), blend)
	# When the car points nearly straight up or down its heading means nothing.
	if absf((_frame.inverse() * target.global_basis.z).y) < 0.9:
		_yaw = lerp_angle(_yaw, _target_yaw(), 1.0 - exp(-turn_speed * delta))
		_pitch = lerpf(_pitch, _target_pitch(), 1.0 - exp(-slope_speed * delta))
	var goal := _frame.inverse() * _target_focus()
	var focus := _frame.inverse() * _focus
	var smooth_y := lerpf(focus.y, goal.y, 1.0 - exp(-height_speed * delta))
	# Limit the lag, or the focus ends up inside the hill on fast climbs.
	goal.y = clampf(smooth_y, goal.y - MAX_HEIGHT_LAG, goal.y + MAX_HEIGHT_LAG)
	_focus = _frame * goal
	_update_transform()


## Moves the camera to its place immediately.
func snap() -> void:
	if target and not target.on_loop:
		_frame = Basis()
	_yaw = _target_yaw()
	_pitch = _target_pitch()
	_focus = _target_focus()
	_height = _target_height()
	_distance = _target_distance()
	_update_transform()
	reset_physics_interpolation()


func _target_height() -> float:
	return target.spec.camera_height * (wide_height if view == View.WIDE else 1.0)


func _target_distance() -> float:
	return target.spec.camera_distance * (wide_distance if view == View.WIDE else 1.0)


## Turns up towards the car's up on a loop, and back to the sky afterwards. Always
## by the shortest way from the current up, so that the camera never flips.
func _update_frame(delta: float) -> void:
	var wanted := target.global_basis.y if target.on_loop else Vector3.UP
	var up := _frame.y.normalized()
	if up.is_equal_approx(wanted):
		if wanted == Vector3.UP:
			_frame = Basis()
		return
	var next := up.slerp(wanted, 1.0 - exp(-loop_turn_speed * delta)).normalized()
	_frame = (Basis(Quaternion(up, next)) * _frame).orthonormalized()
	if not target.on_loop and next.y > 0.9999:
		_frame = Basis()


func _target_yaw() -> float:
	var forward := _frame.inverse() * target.global_basis.z
	return atan2(forward.x, forward.z)


## Positive when the car points uphill.
func _target_pitch() -> float:
	return asin(clampf((_frame.inverse() * target.global_basis.z).y, -1.0, 1.0)) * slope_follow


func _target_focus() -> Vector3:
	return target.global_position + _frame.y * look_height


func _update_transform() -> void:
	if view == View.BONNET:
		# Cameras look along -Z, but the front of the car is +Z.
		var turned := Basis(Vector3.UP, PI)
		global_transform = target.global_transform * Transform3D(turned, target.spec.bonnet_camera)
		return
	var behind := Vector3(-sin(_yaw) * cos(_pitch), -sin(_pitch), -cos(_yaw) * cos(_pitch))
	var wanted := _focus + _frame * (behind * _distance + Vector3.UP * (_height - look_height))
	global_position = _avoid_obstacles(wanted)
	look_at(_focus, _frame.y)


func _avoid_obstacles(wanted: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(_focus, wanted, obstacle_mask)
	query.exclude = [target.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	# Movable built objects do not push the camera: they are small, get pushed around, and a
	# block lying on the car took the camera inside it. Looks through at most a few of them.
	for i in 4:
		var object := hit.get("collider") as BuiltObject
		if not object or object.fixed:
			break
		query.exclude += [object.get_rid()]
		hit = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return wanted
	# Keep a small gap so the near plane does not cut into the surface.
	var length := maxf(_focus.distance_to(hit.position) - 0.3, 0.5)
	return _focus + _focus.direction_to(wanted) * length
