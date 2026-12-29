@tool
class_name KickBall
extends RigidBody3D
## A big, light ball that vehicles can kick around. It bounces off the ground,
## trees and animals, floats on water and comes back to its place (where it stands
## in the level) when it is lost. Put it one radius above the ground.
## Runs in the editor too, so that a new size is visible immediately.
## It has a physics layer of its own, so that neither wheels nor camera take it
## for ground, and only the ball touches the crowns of trees.

signal bounced

const GROUP := &"ball"
## The car of a second player (Together), who may be using the ball too.
const OTHER_PLAYER := &"other_player"
const GRAVITY := 9.8

## Use this instead of scaling the node. The mass stays the same; a bigger ball
## flies less far, because it is hit lower.
@export_range(0.4, 4, 0.05, "suffix:m") var radius := 1.0:
	set(value):
		radius = maxf(value, 0.1)
		if is_node_ready():
			_update_size()

@export_group("Kick")
## Extra speed upwards when a vehicle hits it, as a share of the vehicle's speed.
@export_range(0, 1, 0.01) var lift := 0.2
@export_range(5, 60, 1, "suffix:m/s") var top_speed := 36.0

@export_group("Animals")
## Share of its speed that the ball keeps when it bounces off an animal.
@export_range(0, 1, 0.05) var animal_bounce := 0.6
## An animal hit faster than this tumbles.
@export_range(1, 20, 0.5, "suffix:m/s") var tumble_speed := 4.0

@export_group("Water")
## Pushes the floating ball away from the middle of the water, to the shore.
@export_range(0, 3, 0.1, "suffix:m/s²") var drift := 0.6
@export_range(0, 5, 0.1) var water_drag := 0.9

@export_group("Return")
## A ball that lies still this long, with the car further away than
## return_distance, goes back to its place.
@export_range(5, 300, 5, "suffix:s") var return_time := 40.0
@export_range(20, 500, 5, "suffix:m") var return_distance := 90.0
@export var fall_height := -30.0

@export_group("Sound")
## Change of speed in one moment from which a bounce can be heard.
@export_range(0.5, 10, 0.1, "suffix:m/s") var quietest_bounce := 1.2

## Another player's device decides where the ball is (BallShare): it does not go home by itself,
## and the animals of this device do not turn it away.
var follows := false

var _home := Transform3D()
var _lost_time := 0.0
var _last_velocity := Vector3.ZERO
var _steps := 0

@onready var _sound: AudioStreamPlayer3D = $Bounce


func _ready() -> void:
	# Every ball needs its own copies, or resizing one would resize them all.
	$Shape.shape = $Shape.shape.duplicate()
	$Mesh.mesh = $Mesh.mesh.duplicate()
	_update_size()
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	add_to_group(GROUP)
	_home = global_transform
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	_steps += 1
	var change := (linear_velocity - _last_velocity).length()
	if change > quietest_bounce:
		_play_bounce(change)
		bounced.emit()
	_float()
	# Animals can also walk into a resting ball, but that is no hurry.
	if linear_velocity.length() > 0.5 or _steps % 6 == 0:
		_touch_animals()
	linear_velocity = linear_velocity.limit_length(top_speed)
	_last_velocity = linear_velocity
	if not follows:
		_return_if_lost(delta)


func _update_size() -> void:
	($Shape.shape as SphereShape3D).radius = radius
	var mesh := $Mesh.mesh as SphereMesh
	mesh.radius = radius
	mesh.height = radius * 2.0


## Puts the ball back to its place.
func return_home() -> void:
	_lost_time = 0.0
	global_basis = _home.basis
	put_at(_home.origin, Vector3.ZERO, Vector3.ZERO)


func put_at(place: Vector3, velocity: Vector3, spin: Vector3) -> void:
	global_position = place
	linear_velocity = velocity
	angular_velocity = spin
	_last_velocity = velocity
	reset_physics_interpolation()


## Changes its speed without this sounding like a bounce.
func push(change: Vector3) -> void:
	linear_velocity += change
	_last_velocity += change


func _on_body_entered(body: Node) -> void:
	if body is Car:
		# The physics engine pushes it; this only makes it fly in an arc.
		var towards: Vector3 = (global_position - body.global_position).normalized()
		var speed := maxf((body as Car).linear_velocity.dot(towards), 0.0)
		apply_central_impulse(Vector3.UP * speed * lift * mass)


func _float() -> void:
	for water: Water in get_tree().get_nodes_in_group(Water.GROUP):
		var local := water.to_local(global_position)
		if absf(local.x) > water.size.x / 2.0 or absf(local.z) > water.size.y / 2.0:
			continue
		var immersed := clampf((radius - local.y) / (2.0 * radius), 0.0, 1.0)
		if immersed <= 0.0:
			continue
		# A third of the ball lies below the surface when it floats.
		var force := Vector3.UP * GRAVITY * 3.0 * immersed - linear_velocity * water_drag * minf(immersed * 3.0, 1.5)
		# Waves die down quickly, or it would bob for a long time.
		force.y -= linear_velocity.y * 3.0 * minf(immersed * 3.0, 1.5)
		var outwards := Vector3(local.x, 0.0, local.z)
		force += water.global_basis * outwards.normalized() * drift
		apply_central_force(force * mass)


func _touch_animals() -> void:
	var reach := radius + 5.0
	for animal: Animal in get_tree().get_nodes_in_group(Animal.GROUP):
		if animal.state == Animal.State.THROWN or animal.global_position.distance_squared_to(global_position) > reach * reach:
			continue
		var touched := animal.get_closest_point(global_position)
		var away := global_position - touched
		if away.length() > radius:
			continue
		# Right inside the animal there is no direction, so take the one from its feet.
		away = (away if away.length() > 0.01 else global_position - animal.global_position).normalized()
		var closing := (animal.get_velocity() - linear_velocity).dot(away)
		if closing < 0.0:
			continue
		var before := linear_velocity
		if not follows:
			apply_central_impulse(away * maxf(closing * (1.0 + animal_bounce), 1.0) * mass)
		if closing > tumble_speed:
			animal.knock_over(before, self)


func _return_if_lost(delta: float) -> void:
	if global_position.y < fall_height:
		return_home()
		return
	var away := true
	for car: Node3D in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(OTHER_PLAYER):
		away = away and car.global_position.distance_to(global_position) > return_distance
	if linear_velocity.length() < 0.5 and away and global_position.distance_to(_home.origin) > 15.0:
		_lost_time += delta
		if _lost_time > return_time:
			return_home()
	else:
		_lost_time = 0.0


func _play_bounce(strength: float) -> void:
	var loudness := clampf(strength / 15.0, 0.05, 1.0)
	_sound.volume_db = linear_to_db(loudness)
	# Small balls sound higher.
	_sound.pitch_scale = lerpf(0.9, 1.1, randf()) / sqrt(radius)
	_sound.play()
