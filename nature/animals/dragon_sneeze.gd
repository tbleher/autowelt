class_name DragonSneeze
extends Node3D
## The little dragon's cold: now and then it breathes in twice and sneezes a puff of fire. Only for show.
## Also the glow of the gem on its chest while it is dark. Put into `AnimalSpec.extra`.
## CPUParticles3D, because GPU particles are missing in Firefox on some phones.

## Time between two sneezes while the car is near, at least and at most.
@export var pause := Vector2(5, 11)
## It only sneezes with the car this close, so that somebody sees it.
@export_range(5, 100, 1, "suffix:m") var audience := 40.0
## Where the fire comes out, from the head's bone, in metres of the unscaled model.
@export var mouth := Vector3(0, 0.0, 0.2)
@export_range(0, 5, 0.1) var glow := 0.9
@export_range(0, 10, 0.1) var flash := 5.0

const LENGTH := 1.7
## When the fire comes; the sound fits to it (tools/make_sneeze_sound.py).
const FIRE_AT := 1.0

## How far head and jaw turn at which time, in degrees; positive = nose down, jaw open.
static var _nod := _make_curve([[0.0, 0], [0.24, -14], [0.38, -8], [0.84, -34], [0.9, -34], [1.0, 14], [1.2, 14], [LENGTH, 0]])
static var _jaw := _make_curve([[0.0, 0], [0.24, 10], [0.38, 3], [0.84, 16], [0.9, 16], [1.0, 34], [1.25, 26], [LENGTH, 0]])

var _time := -1.0
var _next := 3.0

@onready var _fire: CPUParticles3D = $Fire
@onready var _light: OmniLight3D = $Light
@onready var _sound: AudioStreamPlayer3D = $Sound
@onready var _animal: Animal = get_parent()
var _head: Head


func _ready() -> void:
	_head = Head.new()
	_head.mouth = mouth
	_head.active = false
	(_animal.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D).add_child(_head)


func _process(delta: float) -> void:
	var shine := glow if TimeOfDay.brightness < Animal.DARK else 0.0
	if _time < 0.0:
		_next -= delta
		if _next <= 0.0:
			_next = randf_range(pause.x, pause.y)
			if _has_audience():
				sneeze()
	elif not _animal.is_awake_and_calm() and _animal.state != Animal.State.CHASE:
		# Thrown over or running away.
		_stop()
	else:
		var before := _time
		_time += delta
		_head.nod = deg_to_rad(_nod.sample(_time))
		_head.jaw = deg_to_rad(_jaw.sample(_time))
		_fire.global_transform = _head.get_mouth()
		if before < FIRE_AT and _time >= FIRE_AT:
			_fire.restart()
		if _time >= FIRE_AT:
			shine += flash * maxf(1.0 - (_time - FIRE_AT) / 0.45, 0.0)
		if _time >= LENGTH:
			_stop()
	_light.light_energy = shine
	_light.visible = shine > 0.0


func sneeze() -> void:
	_time = 0.0
	_head.active = true
	_sound.play()


func is_sneezing() -> bool:
	return _time >= 0.0


func _stop() -> void:
	_time = -1.0
	_head.active = false
	_sound.stop()


func _has_audience() -> bool:
	var car := get_tree().get_first_node_in_group(&"player") as Car
	return car and car.global_position.distance_to(global_position) < audience \
			and (_animal.is_awake_and_calm() or _animal.state == Animal.State.CHASE)


static func _make_curve(points: Array) -> Curve:
	var curve := Curve.new()
	curve.min_value = -90.0
	curve.max_value = 90.0
	curve.max_domain = LENGTH
	for point: Array in points:
		curve.add_point(Vector2(point[0], point[1]))
	return curve


## Turns the head on top of whatever animation plays.
class Head extends SkeletonModifier3D:
	var nod := 0.0
	var jaw := 0.0
	var mouth := Vector3.ZERO
	var _mouth_pose := Transform3D.IDENTITY

	func _process_modification_with_delta(_delta: float) -> void:
		var skeleton := get_skeleton()
		for turn: Array in [["Neck", nod * 0.45], ["Head", nod * 0.55], ["Jaw", jaw]]:
			var bone := skeleton.find_bone(turn[0])
			skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone) * Quaternion(Vector3.RIGHT, turn[1]))
		_mouth_pose = skeleton.get_bone_global_pose(skeleton.find_bone("Head")) * Transform3D(Basis.IDENTITY, mouth)

	## Where the fire begins; its Z points out of the mouth.
	func get_mouth() -> Transform3D:
		var place := get_skeleton().global_transform * _mouth_pose
		return Transform3D(place.basis.orthonormalized(), place.origin)
