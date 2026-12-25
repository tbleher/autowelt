@tool
class_name Ferry
extends Node3D
## A cable ferry: a raft that carries cars over a river. Drive on and stop, and it crosses;
## it comes over by itself when the player waits at the other landing.
## The node stands on the water, halfway between the landings; the raft moves along its Z.
## Built in code from its settings, like the tunnel.
##
## Godot's wheels do not hold on moving ground. So the raft moves everything on it along with
## itself in each physics step, and for the wheels its deck stands still: one can even drive
## around on it during the crossing.

enum Phase { WAITING, CLOSING, CROSSING, OPENING }

const DECK_THICKNESS := 0.35
const RAIL_HEIGHT := 0.9
## The flaps bridge the gap between the raft and a landing and are barriers when up.
const FLAP_LENGTH := 2.0
const GAP := 1.2
const LANDING_FLAT := 4.0
## Half the length of the longest vehicle, which must not be hit by a closing flap.
const CAR_HALF_LENGTH := 3.3
## Slower than this a car on the raft counts as standing, in m/s.
const STANDING := 0.7
## What rides along: cars and built objects, traffic, balls.
const PASSENGER_LAYERS := 1 | 4 | 8

## Distance between the ends of the two landings.
@export_range(20, 200, 1, "suffix:m") var width := 40.0:
	set(value):
		width = value
		_rebuild()
@export var deck_size := Vector2(5.5, 13.0):
	set(value):
		deck_size = value
		_rebuild()
## Height of the deck and the landings above the water.
@export_range(0.2, 3, 0.05, "suffix:m") var deck_height := 0.6:
	set(value):
		deck_height = value
		_rebuild()
## Height of the ground above the water where the landings end.
@export_range(-1, 5, 0.05, "suffix:m") var shore_height := 0.0:
	set(value):
		shore_height = value
		_rebuild()
## Length of the slope between a landing and the ground.
@export_range(2, 30, 0.5, "suffix:m") var slope_length := 6.0:
	set(value):
		slope_length = value
		_rebuild()
@export_range(0.5, 15, 0.5, "suffix:m/s") var speed := 5.0
@export_range(0.2, 5, 0.1, "suffix:m/s²") var acceleration := 1.2
## How long a car must stand on the raft before it leaves.
@export_range(0, 5, 0.1, "suffix:s") var patience := 1.0
@export_range(0.2, 5, 0.1, "suffix:s") var flap_time := 1.2
@export var wood_color := Color(0.42, 0.29, 0.18)
@export var rail_color := Color(0.75, 0.2, 0.13)

var phase := Phase.WAITING
## The landing where it is or was last: -1 or 1, along Z.
var side := -1.0

var _raft: GroundBody
## Flap, its collision shape and how far it is open (0 up, 1 down), for Z -1 and 1.
var _flaps: Dictionary[float, Node3D] = {}
var _flap_shapes: Dictionary[float, CollisionShape3D] = {}
## The bars that keep waiting cars from rolling into the river while the raft is away.
var _bars: Dictionary[float, Node3D] = {}
var _bar_shapes: Dictionary[float, CollisionShape3D] = {}
var _open: Dictionary[float, float] = {-1.0: 1.0, 1.0: 0.0}
var _stood := 0.0
## The car that was just carried over must first leave the raft.
var _delivered := false


func _ready() -> void:
	_rebuild()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var car := get_tree().get_first_node_in_group(&"player") as Car
	match phase:
		Phase.WAITING:
			_wait_for(car, delta)
		Phase.CLOSING:
			_move_flap(side, -delta)
			if _open[side] <= 0.0:
				phase = Phase.CROSSING
		Phase.CROSSING:
			_cross(delta)
		Phase.OPENING:
			_move_flap(side, delta)
			if _open[side] >= 1.0:
				phase = Phase.WAITING


## Middle of the raft along Z when it is at a landing.
func get_berth(at_side: float) -> float:
	return at_side * (width / 2.0 - GAP - deck_size.y / 2.0)


func get_raft() -> GroundBody:
	return _raft


func is_aboard(body: Node3D) -> bool:
	var place := _raft.to_local(body.global_position)
	return absf(place.x) < deck_size.x / 2.0 and absf(place.z) < deck_size.y / 2.0 + FLAP_LENGTH \
			and place.y > deck_height - 0.5 and place.y < deck_height + 4.0


func _wait_for(car: Car, delta: float) -> void:
	if car == null:
		return
	if is_aboard(car):
		var place := _raft.to_local(car.global_position)
		# Only the flap behind the car closes; it may stand right at the other one, which is up.
		var ready_to_go := place.z * side < deck_size.y / 2.0 - CAR_HALF_LENGTH \
				and car.linear_velocity.length() < STANDING and not _delivered
		_stood = _stood + delta if ready_to_go else 0.0
		if _stood >= patience:
			_leave()
		return
	_stood = 0.0
	_delivered = false
	# Called by waiting at the other side.
	var at := to_local(car.global_position)
	var from_end := at.z * -side - width / 2.0
	if from_end > -1.0 and from_end < LANDING_FLAT + slope_length + 10.0 and absf(at.x) < 8.0 and absf(at.y) < 8.0:
		_leave()


func _leave() -> void:
	_stood = 0.0
	phase = Phase.CLOSING


func _cross(delta: float) -> void:
	var from := get_berth(side)
	var to := get_berth(-side)
	var gone := absf(_raft.position.z - from)
	var left := absf(to - _raft.position.z)
	var pace := minf(speed, sqrt(2.0 * acceleration * minf(gone, left)) + 0.15)
	var step := minf(pace * delta, left)
	var shift := global_basis.z.normalized() * signf(to - from) * step
	for body in _get_passengers():
		body.global_position += shift
	_raft.position.z += signf(to - from) * step
	if step >= left:
		_raft.position.z = to
		side = -side
		_delivered = true
		phase = Phase.OPENING


## Everything loose above the deck, also while it hops.
func _get_passengers() -> Array[RigidBody3D]:
	var box := BoxShape3D.new()
	box.size = Vector3(deck_size.x, 4.0, deck_size.y)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = _raft.global_transform.translated_local(Vector3.UP * (deck_height + 2.0))
	query.collision_mask = PASSENGER_LAYERS
	var bodies: Array[RigidBody3D] = []
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 64):
		var body := hit.collider as RigidBody3D
		if body and not body.freeze and body not in bodies:
			bodies.append(body)
	return bodies


func _move_flap(at_side: float, change: float) -> void:
	_open[at_side] = clampf(_open[at_side] + change / flap_time, 0.0, 1.0)
	_place_flap(at_side)


func _place_flap(at_side: float) -> void:
	# Down it lies on the landing, up it stands a little beyond upright.
	var angle := smoothstep(0.0, 1.0, _open[at_side]) * deg_to_rad(95.0) - deg_to_rad(95.0)
	var hinge := Transform3D(Basis(Vector3.RIGHT, angle * at_side), Vector3(0, deck_height, at_side * deck_size.y / 2.0))
	_flaps[at_side].transform = hinge
	_flap_shapes[at_side].transform = hinge.translated_local(Vector3(0, -0.04, at_side * FLAP_LENGTH / 2.0))
	if _bars.has(at_side):
		_bars[at_side].rotation.z = smoothstep(0.0, 1.0, _open[at_side]) * deg_to_rad(80.0)
		_bar_shapes[at_side].disabled = _open[at_side] > 0.5


## Bars across the ends of the landings, which open together with the flap.
func _build_bars(body: GroundBody) -> void:
	for at_side: float in [-1.0, 1.0]:
		var at := Vector3(-deck_size.x / 2.0 - 0.1, deck_height + 0.85, at_side * (width / 2.0 + 1.0))
		var posts := Boxes.new()
		posts.add(Vector3(0.28, 1.5, 0.28), at + Vector3(0, -0.45, 0), 0.8)
		posts.add(Vector3(0.28, 1.2, 0.28), at + Vector3(deck_size.x + 0.2, -0.6, 0), 0.8)
		_add_mesh(body, posts, rail_color)
		var bar := Boxes.new()
		var parts := 6
		for i in parts:
			bar.add(Vector3(deck_size.x / parts, 0.16, 0.12), Vector3(0.1 + deck_size.x * (i + 0.5) / parts, 0, 0), 1.0 if i % 2 else 3.4)
		_bars[at_side] = _add_mesh(body, bar, rail_color.lightened(0.1))
		_bars[at_side].position = at
		_bar_shapes[at_side] = _add_shape(body, Vector3(deck_size.x, 1.8, 0.25), Vector3(0, deck_height + 0.8, at.z))
		_place_flap(at_side)

func _rebuild() -> void:
	if not is_node_ready():
		return
	for child in get_children(true):
		if child.has_meta(&"built"):
			child.free()
	_build_raft()
	_build_landings()
	_build_ropes()


func _build_raft() -> void:
	_raft = _add_body("Raft")
	_raft.moving = true
	_raft.position.z = get_berth(side)
	var wood := Boxes.new()
	var rails := Boxes.new()
	var half := deck_size / 2.0
	# Planks across, slightly different in height, on two floats.
	var count := roundi(deck_size.y / 0.5)
	var plank := deck_size.y / count
	for i in count:
		wood.add(Vector3(deck_size.x, 0.12, plank - 0.03),
				Vector3(0, deck_height - 0.06 - 0.01 * (i % 3), -half.y + plank * (i + 0.5)), 0.86 + 0.07 * (i * 7 % 5))
	for x: float in [-1, 1]:
		wood.add(Vector3(0.9, 0.7 + deck_height, deck_size.y - 0.4), Vector3(x * (half.x - 0.7), deck_height / 2.0 - 0.5, 0), 0.6)
		rails.add(Vector3(0.1, 0.12, deck_size.y), Vector3(x * (half.x - 0.08), deck_height + RAIL_HEIGHT, 0))
		rails.add(Vector3(0.07, 0.1, deck_size.y), Vector3(x * (half.x - 0.08), deck_height + RAIL_HEIGHT * 0.5, 0))
		for i in 5:
			rails.add(Vector3(0.14, RAIL_HEIGHT, 0.14), Vector3(x * (half.x - 0.08), deck_height + RAIL_HEIGHT / 2.0, (i - 2) * (deck_size.y - 0.2) / 4.0))
		_add_shape(_raft, Vector3(0.2, RAIL_HEIGHT + 0.6, deck_size.y), Vector3(x * (half.x - 0.05), deck_height + RAIL_HEIGHT / 2.0 + 0.3, 0))
	_add_mesh(_raft, wood, wood_color)
	_add_mesh(_raft, rails, rail_color)
	_add_shape(_raft, Vector3(deck_size.x, DECK_THICKNESS, deck_size.y), Vector3(0, deck_height - DECK_THICKNESS / 2.0, 0))
	for at_side: float in [-1.0, 1.0]:
		var flap := Boxes.new()
		for i in 4:
			flap.add(Vector3(deck_size.x - 0.5, 0.07, FLAP_LENGTH / 4.0 - 0.03), Vector3(0, -0.035, at_side * FLAP_LENGTH * (i + 0.5) / 4.0), 0.9 + 0.05 * (i % 3))
		_flaps[at_side] = _add_mesh(_raft, flap, wood_color)
		_flap_shapes[at_side] = _add_shape(_raft, Vector3(deck_size.x - 0.5, 0.08, FLAP_LENGTH), Vector3.ZERO)
		_place_flap(at_side)


func _build_landings() -> void:
	var body := _add_body("Landings")
	var wood := Boxes.new()
	var top := deck_height - 0.08
	var drop := shore_height - top
	for at_side: float in [-1.0, 1.0]:
		var end := at_side * width / 2.0
		var flat := Transform3D(Basis(), Vector3(0, top, end + at_side * LANDING_FLAT / 2.0))
		# From the flat part down or up to the ground, and a little into it.
		var slope := Transform3D(Basis(Vector3.RIGHT, -atan2(drop, slope_length) * at_side),
				Vector3(0, top + drop / 2.0, end + at_side * (LANDING_FLAT + slope_length / 2.0)))
		var length := Vector2(slope_length, drop).length() + 0.3
		for part: Array in [[flat, LANDING_FLAT], [slope, length]]:
			var at: Transform3D = part[0]
			var count := roundi(part[1] / 0.5)
			for i in count:
				var z: float = part[1] * ((i + 0.5) / count - 0.5)
				wood.add(Vector3(deck_size.x, 0.14, part[1] / count - 0.03), at * Vector3(0, -0.07, z), 0.8 + 0.06 * (i * 5 % 4), at.basis)
			_add_shape(body, Vector3(deck_size.x, 0.3, part[1]), Vector3.ZERO).transform = at.translated_local(Vector3.DOWN * 0.15)
		for x: float in [-1, 1]:
			for z: float in [0.3, LANDING_FLAT - 0.3]:
				wood.add(Vector3(0.35, 5.0, 0.35), Vector3(x * (deck_size.x / 2.0 + 0.1), top - 1.8, end + at_side * z), 0.6)
	_add_mesh(body, wood, wood_color)
	_build_bars(body)


## Two ropes from bank to bank, at the raft's sides, which pull it.
func _build_ropes() -> void:
	var ropes := Boxes.new()
	for x: float in [-1, 1]:
		var at := x * (deck_size.x / 2.0 + 0.1)
		ropes.add(Vector3(0.05, 0.05, width + 0.6), Vector3(at, deck_height + 0.45, 0))
	var mesh := _add_mesh(self, ropes, Color(0.55, 0.48, 0.36))
	mesh.set_meta(&"built", true)


func _add_body(title: String) -> GroundBody:
	var body := GroundBody.new()
	body.name = title
	body.ground = WheelGround.Ground.COBBLESTONE
	body.set_meta(&"built", true)
	add_child(body, false, INTERNAL_MODE_BACK)
	return body


func _add_shape(body: Node3D, size: Vector3, at: Vector3) -> CollisionShape3D:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	body.add_child(shape)
	return shape


func _add_mesh(parent: Node3D, boxes: Boxes, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = boxes.commit(color)
	parent.add_child(instance, false, INTERNAL_MODE_BACK)
	return instance
