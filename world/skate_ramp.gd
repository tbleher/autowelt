@tool
class_name SkateRamp
extends GroundBody
## A skate park element built from its settings, also in the editor. Each shape
## is a profile (a cut through it); straight elements stretch it along X, round
## ones turn it around their middle. Cars drive onto it along +Z.

enum Shape {
	## Curve up to vertical, with a platform on top.
	QUARTER_PIPE,
	## Two quarter pipes facing each other.
	HALF_PIPE,
	## Ramp for jumping: rounded at the bottom, straight at the lip, so that the
	## car leaves it without turning over.
	KICKER,
	## Up, flat across the top, down.
	FUNBOX,
	## A quarter pipe all the way round, with a gap to drive in.
	BOWL,
	## Inclined curve, half a circle.
	BANKED_TURN,
	## Steep front, flat top and a slope down: lands a jump over a gap.
	LANDING,
}

@export var shape := Shape.QUARTER_PIPE:
	set(value):
		shape = value
		_rebuild()
## Width across the driving direction (straight elements).
@export_range(2, 60, 0.5, "suffix:m") var width := 14.0:
	set(value):
		width = value
		_rebuild()
## Radius of the curves. Larger is gentler: the load at the bottom is
## speed² / radius.
@export_range(1, 30, 0.5, "suffix:m") var radius := 7.0:
	set(value):
		radius = value
		_rebuild()
## Height of a kicker, funbox, landing or banked turn. Pipes and bowls are as high as
## their radius plus `vertical`.
@export_range(0.5, 20, 0.1, "suffix:m") var height := 2.5:
	set(value):
		height = value
		_rebuild()
## Straight vertical part above the curve of pipes and bowls.
@export_range(0, 10, 0.1, "suffix:m") var vertical := 1.0:
	set(value):
		vertical = value
		_rebuild()
## Flat part: between the walls of a half pipe, on top of a funbox or landing, the floor
## radius of a bowl and the inner radius of a banked turn.
@export_range(0, 80, 0.5, "suffix:m") var flat := 10.0:
	set(value):
		flat = value
		_rebuild()
## Platform behind the top of pipes, bowls and banked turns.
@export_range(0, 10, 0.5, "suffix:m") var deck := 3.0:
	set(value):
		deck = value
		_rebuild()
## Steepness of the slopes of a kicker, funbox and landing.
@export_range(5, 45, 1, "suffix:°") var slope := 20.0:
	set(value):
		slope = value
		_rebuild()
## Part of the circle left open in a bowl, to drive in.
@export_range(0, 180, 5, "suffix:°") var gap := 50.0:
	set(value):
		gap = value
		_rebuild()
## After taking off from a vertical wall, the car stops turning and comes back
## down onto the wall, as a skater would; otherwise it lands on its roof.
@export var catch_vert_air := true
@export var material: Material:
	set(value):
		material = value
		_rebuild()

const ARC_STEP := 0.5  # m between points of a curve
const ROUND_STEPS := 96  # steps of a full circle


func _ready() -> void:
	_rebuild()


## The cut through the element: points from the front edge on the ground over
## the top and back down. X is along the driving direction, Y is up.
func get_profile() -> PackedVector2Array:
	var points := PackedVector2Array()
	match shape:
		Shape.QUARTER_PIPE, Shape.BOWL:
			_add_quarter(points, 0.0)
			_add_top(points)
		Shape.HALF_PIPE:
			# Starts on the deck behind the first wall.
			var back := radius + deck
			points.append(Vector2(0.0, 0.0))
			points.append(Vector2(0.0, radius + vertical))
			points.append(Vector2(deck, radius + vertical))
			_add_quarter_down(points, deck)
			_add_quarter(points, back + flat)
			_add_top(points)
		Shape.KICKER:
			var run := height / tan(deg_to_rad(slope))
			points = _round_corners(PackedVector2Array([Vector2(-radius, 0.0), Vector2(0.0, 0.0), Vector2(run, height)]), radius)
			points.append(Vector2(run, 0.0))
		Shape.FUNBOX:
			var run := height / tan(deg_to_rad(slope))
			var rounding := minf(radius, run)
			# Starts and ends a little before the slopes, to round those corners too.
			points.append(Vector2(-rounding, 0.0))
			points.append(Vector2(0.0, 0.0))
			points.append(Vector2(run, height))
			points.append(Vector2(run + flat, height))
			points.append(Vector2(2.0 * run + flat, 0.0))
			points.append(Vector2(2.0 * run + flat + rounding, 0.0))
			points = _round_corners(points, rounding)
		Shape.LANDING:
			var run := height / tan(deg_to_rad(slope))
			points.append(Vector2(0.0, 0.0))
			points.append(Vector2(0.0, height))
			points.append(Vector2(flat, height))
			points.append(Vector2(flat + run, 0.0))
			points.append(Vector2(flat + run + radius, 0.0))
			# The front stays a sharp edge; only the slope is rounded.
			var rounded := _round_corners(points.slice(1), radius)
			points = PackedVector2Array([points[0]])
			points.append_array(rounded)
		Shape.BANKED_TURN:
			var angle := acos(1.0 - minf(height / radius, 0.95))
			_add_arc(points, Vector2(0.0, radius), radius, -PI / 2.0, -PI / 2.0 + angle)
			points.append(Vector2(points[-1].x + deck, points[-1].y))
			points.append(Vector2(points[-1].x, 0.0))
	return points


## A curve from the ground up to vertical, then straight up and onto the deck.
func _add_quarter(points: PackedVector2Array, start: float) -> void:
	_add_arc(points, Vector2(start, radius), radius, -PI / 2.0, 0.0)
	points.append(Vector2(start + radius, radius + vertical))


## The mirror image: from the deck down to the ground.
func _add_quarter_down(points: PackedVector2Array, start: float) -> void:
	_add_arc(points, Vector2(start + radius, radius), radius, PI, PI * 1.5)


func _add_top(points: PackedVector2Array) -> void:
	var edge := points[-1]
	points.append(Vector2(edge.x + deck, edge.y))
	points.append(Vector2(edge.x + deck, 0.0))


func _add_arc(points: PackedVector2Array, centre: Vector2, r: float, from: float, to: float) -> void:
	var steps := maxi(ceili(absf(to - from) * r / ARC_STEP), 2)
	for i in steps + 1:
		var angle := lerpf(from, to, float(i) / steps)
		var point := centre + Vector2(cos(angle), sin(angle)) * r
		if points.is_empty() or not points[-1].is_equal_approx(point):
			points.append(point)


## Replaces the inner corners of a polyline by curves, so that wheels roll over.
func _round_corners(corners: PackedVector2Array, r: float) -> PackedVector2Array:
	var points := PackedVector2Array([corners[0]])
	for i in range(1, corners.size() - 1):
		var a := corners[i - 1].direction_to(corners[i])
		var b := corners[i].direction_to(corners[i + 1])
		var cut := minf(r * 0.5, minf(corners[i].distance_to(corners[i - 1]), corners[i].distance_to(corners[i + 1])) * 0.45)
		var start := corners[i] - a * cut
		var end := corners[i] + b * cut
		for k in 9:
			var t := k / 8.0
			points.append(start.lerp(corners[i], t).lerp(corners[i].lerp(end, t), t))
	points.append(corners[-1])
	return points


## For a point in the air above a vertical wall: the horizontal direction away
## from the nearest wall (global) and the distance to it. Zero for shapes
## without vertical walls.
func wall_at(point: Vector3) -> Array:
	var local := to_local(point)
	var away := Vector3.ZERO
	var distance := 0.0
	match shape:
		Shape.QUARTER_PIPE:
			away = Vector3.FORWARD
			distance = radius - local.z
		Shape.HALF_PIPE:
			var far_wall := 2.0 * radius + deck + flat
			if local.z < (deck + far_wall) / 2.0:
				away = Vector3.BACK
				distance = local.z - deck
			else:
				away = Vector3.FORWARD
				distance = far_wall - local.z
		Shape.BOWL:
			var flat_point := Vector3(local.x, 0.0, local.z)
			away = -flat_point.normalized()
			distance = flat + radius - flat_point.length()
		_:
			return [Vector3.ZERO, 0.0]
	return [global_basis * away, distance]


func _is_round() -> bool:
	return shape == Shape.BOWL or shape == Shape.BANKED_TURN


## The places along the element where the profile is set up: where its front
## edge is, which way the profile points and how high it is (0 to 1).
func _stations() -> Array:
	var stations := []
	if not _is_round():
		stations.append([Vector3(-width / 2.0, 0.0, 0.0), Vector3.BACK, 1.0])
		stations.append([Vector3(width / 2.0, 0.0, 0.0), Vector3.BACK, 1.0])
		return stations
	var turn := TAU - deg_to_rad(gap) if shape == Shape.BOWL else PI
	var start := deg_to_rad(gap) / 2.0 if shape == Shape.BOWL else -PI / 2.0
	var steps := ceili(ROUND_STEPS * turn / TAU)
	# The banked turn rises from the ground on straight pieces before and after.
	var run := 2.5 * radius if shape == Shape.BANKED_TURN else 0.0
	var run_steps := ceili(run / 2.0)
	for i in run_steps:
		var t := float(i) / run_steps
		stations.append([Vector3(-flat, 0.0, run * (1.0 - t)), Vector3.LEFT, smoothstep(0.0, 1.0, t)])
	for i in steps + 1:
		# The bowl opens towards -Z, the banked turn starts and ends there.
		var angle := start + turn * i / steps
		var outward := Vector3(sin(angle), 0.0, -cos(angle))
		stations.append([outward * flat, outward, 1.0])
	for i in range(1, run_steps + 1):
		var t := float(i) / run_steps
		stations.append([Vector3(flat, 0.0, run * t), Vector3.RIGHT, smoothstep(0.0, 1.0, 1.0 - t)])
	return stations


func _place(point: Vector2, station: Array) -> Vector3:
	return station[0] + station[1] * point.x + Vector3.UP * point.y * station[2]


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for child in get_children():
		if child.has_meta("generated"):
			remove_child(child)
			child.queue_free()
	var profile := get_profile()
	var stations := _stations()
	var n := stations.size() - 1
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	# The surface along the profile, without the vertical back wall to the ground.
	for i in n:
		for k in profile.size() - 1:
			var quad: Array[Vector3] = [_place(profile[k], stations[i]), _place(profile[k], stations[i + 1]), _place(profile[k + 1], stations[i]), _place(profile[k + 1], stations[i + 1])]
			for corner: int in [0, 2, 1, 1, 2, 3]:
				surface.set_uv(Vector2(i, k))
				surface.add_vertex(quad[corner])
				faces.append(quad[corner])
	surface.index()
	surface.generate_normals()
	var mesh := surface.commit()
	# Flat ends, where the element is open.
	if not (shape == Shape.BOWL and gap <= 0.0):
		var ends := SurfaceTool.new()
		ends.begin(Mesh.PRIMITIVE_TRIANGLES)
		var triangles := Geometry2D.triangulate_polygon(profile)
		for i: int in [0, n]:
			# Ends that come down to the ground need no wall.
			if stations[i][2] < 0.01:
				continue
			for t in range(0, triangles.size(), 3):
				var order := [0, 1, 2] if i == 0 else [0, 2, 1]
				for o in order:
					var point := _place(profile[triangles[t + o]], stations[i])
					ends.add_vertex(point)
					faces.append(point)
		ends.generate_normals()
		ends.commit(mesh)
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.material_override = material
	view.set_meta("generated", true)
	add_child(view)
	var shape_3d := ConcavePolygonShape3D.new()
	shape_3d.backface_collision = true
	shape_3d.set_faces(faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape_3d
	collision.set_meta("generated", true)
	add_child(collision)
