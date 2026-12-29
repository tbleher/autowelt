class_name Minimap
extends Control
## A round map around the car, with a north marker and icons for places worth
## finding. The picture belongs to the level (`Level.map_picture`, drawn by
## tools/make_minimap.gd); a level without one has no map. Everything else is read
## from the running level, so it stays right when things move.

## Turns the map so that the car always drives up. Off: north is always up.
@export var turn_with_car := true
## What the map shows around the car, standing and at `full_speed`.
@export_range(30, 500, 5, "suffix:m") var reach := 90.0
@export_range(30, 500, 5, "suffix:m") var reach_at_speed := 160.0
@export_range(20, 300, 5, "suffix:km/h") var full_speed := 110.0
## How quickly the map follows turns and changes of speed (higher is quicker).
@export_range(0.5, 20, 0.5, "suffix:1/s") var turn_rate := 7.0
@export_range(0.1, 5, 0.1, "suffix:1/s") var zoom_rate := 0.8
@export_range(0.2, 1, 0.05) var opacity := 0.9

@export_group("Icons")
@export_range(4, 20, 0.5, "suffix:px") var icon_size := 9.0
## Icons of places outside the map sit on its ring, half outside, this much smaller.
@export_range(0.3, 1, 0.05) var edge_scale := 0.8
## Radius of the dots for the other cars on the road.
@export_range(1, 8, 0.5, "suffix:px") var traffic_size := 3.5

enum Icon { BALL, TUNNEL, FLAG, LOOP, WATERFALL, CAR_WASH }

const RING_WIDTH := 3.0
const CIRCLE_STEPS := 64
const NORTH_RADIUS := 10.0
const DARK := Color(0.08, 0.1, 0.12)
const CAR_COLOR := Color(1.0, 0.85, 0.15)
const GHOST_COLOR := Color(0.35, 0.65, 1.0)
const TRAFFIC_COLOR := Color(1.0, 1.0, 1.0)
## The same as TrafficCar.GROUP, but without needing the traffic, so that a build may leave it out.
const TRAFFIC_GROUP := &"traffic_cars"
## Set (as metadata) on the car of another player, whose bigger dot stays on the ring when it is outside.
const FRIEND := &"friend"
const WATER := Color(0.2, 0.5, 0.85)
const NORTH_COLOR := Color(0.85, 0.15, 0.12)
## A car pointing up or down this steeply, or upside down in the loop, has no
## useful direction: the map keeps the last one.
const MIN_UPRIGHT := 0.3
## Seconds between looks whether built objects move; their dark edge in metres.
const BUILT_REFRESH := 0.25
const BUILT_EDGE := 1.5

var _car: Car
var _picture: Texture2D
var _area := Rect2()
## The places on the map and their icons. Icons, arrows and the ring are drawn only
## once and then moved, because drawing their smooth edges takes the most time.
var _places: Dictionary[Node3D, Node2D] = {}
var _car_arrow: Node2D
## Holds a dot for each car on the road, below everything else.
var _traffic: Node2D
var _ghost_arrow: Node2D
var _north: Node2D
var _ghosts: Array[GhostCar] = []
var _building: Building
## Built objects as triangles in metres, and which belong to each object.
var _built_points := PackedVector2Array()
var _built_colors := PackedColorArray()
var _built_centers := PackedVector2Array()
var _built_indices: Array[PackedInt32Array] = []
var _built_dirty := true
var _built_age := 0.0
## Compass direction of the car and of the top of the map, clockwise from north.
var _car_heading := 0.0
var _heading := 0.0
var _reach := 90.0
## A circle with radius 1, and the triangles that fill it.
var _circle := PackedVector2Array()
var _triangles := PackedInt32Array()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for i in CIRCLE_STEPS:
		_circle.append(Vector2.from_angle(TAU * i / CIRCLE_STEPS))
		if i >= 2:
			_triangles.append_array([0, i - 1, i])
	_traffic = Node2D.new()
	add_child(_traffic)
	_add_part(_draw_ring).position = size / 2.0
	_ghost_arrow = _add_part(_draw_arrow.bind(GHOST_COLOR))
	_ghost_arrow.scale = Vector2.ONE * 0.85
	_car_arrow = _add_part(_draw_arrow.bind(CAR_COLOR))
	_car_arrow.position = size / 2.0
	_north = _add_part(_draw_north)
	hide()


## A part that calls `draw_part` with itself when it is drawn.
func _add_part(draw_part: Callable) -> Node2D:
	var part := Node2D.new()
	part.draw.connect(func() -> void: draw_part.call(part))
	add_child(part)
	return part


func _add_place(place: Node3D, icon: Icon, color := DARK) -> void:
	_places[place] = _add_part(_draw_icon.bind(icon, color))
	# Above the traffic and the ring, below the arrows and the north marker.
	move_child(_places[place], 2)


func _get_radius() -> float:
	return minf(size.x, size.y) / 2.0 - RING_WIDTH


## Called by the HUD whenever a level starts.
func show_level(level: Level, car: Car) -> void:
	_car = car
	for icon: Node2D in _places.values():
		icon.queue_free()
	_places.clear()
	_ghosts.clear()
	_building = null
	_picture = level.map_picture if level else null
	visible = _picture != null and _car != null
	if not visible:
		return
	_area = level.map_area
	for node: Node3D in level.find_children("*", "Node3D", true, false):
		if node is KickBall:
			_add_place(node, Icon.BALL)
		elif node is Tunnel:
			_add_place(node, Icon.TUNNEL)
		elif node is Loop:
			_add_place(node, Icon.LOOP)
		elif node is Waterfall:
			_add_place(node, Icon.WATERFALL)
		elif node is CarWash:
			_add_place(node, Icon.CAR_WASH)
		elif node is GhostCar:
			_ghosts.append(node)
		elif node is Building:
			_building = node
			_building.changed.connect(func() -> void: _built_dirty = true)
			_built_dirty = true
		elif node is LapGate and node.get_parent() is LapTimer \
				and node.get_parent().one_way and node.get_index() == 0:
			_add_place(node, Icon.FLAG, node.get_parent().flag_color)
	_update_heading()
	_heading = _car_heading
	_reach = reach


func _process(delta: float) -> void:
	if not visible or not is_instance_valid(_car):
		return
	_update_heading()
	_heading = lerp_angle(_heading, _car_heading, 1.0 - exp(-turn_rate * delta)) if turn_with_car else 0.0
	var wanted := lerpf(reach, reach_at_speed, clampf(absf(_car.get_speed_kmh()) / full_speed, 0.0, 1.0))
	_reach = lerpf(_reach, wanted, 1.0 - exp(-zoom_rate * delta))
	_move_parts()
	queue_redraw()


func _update_heading() -> void:
	var basis := _car.get_global_transform_interpolated().basis
	if basis.y.y > MIN_UPRIGHT:
		_car_heading = _heading_of(basis.z)


## Clockwise from north (-Z); the front of a car is +Z.
static func _heading_of(forward: Vector3) -> float:
	return atan2(forward.x, -forward.z)


func _move_parts() -> void:
	var radius := _get_radius()
	for place in _places:
		var icon := _places[place]
		icon.visible = is_instance_valid(place)
		if icon.visible:
			var at := _to_map(place)
			var outside := at.length() > radius
			icon.position = size / 2.0 + (_to_ring(at, radius) if outside else at)
			icon.scale = Vector2.ONE * (edge_scale if outside else 1.0)
	_move_traffic(radius)
	_ghost_arrow.visible = false
	for ghost in _ghosts:  # a level can have several timers, but only one runs
		if not is_instance_valid(ghost) or not ghost.is_visible_in_tree():
			continue
		var at := _to_map(ghost)
		_ghost_arrow.visible = at.length() < radius - icon_size
		_ghost_arrow.position = size / 2.0 + at
		_ghost_arrow.rotation = _heading_of(ghost.get_global_transform_interpolated().basis.z) - _heading
	_car_arrow.rotation = _car_heading - _heading
	_north.position = size / 2.0 + Vector2.UP.rotated(-_heading) * (radius - 2.0)


## The other cars on the road, only while they are inside the map.
func _move_traffic(radius: float) -> void:
	var cars := get_tree().get_nodes_in_group(TRAFFIC_GROUP)
	while _traffic.get_child_count() < cars.size():
		var dot := Node2D.new()
		dot.draw.connect(_draw_dot.bind(dot))
		_traffic.add_child(dot)
	for i in _traffic.get_child_count():
		var dot := _traffic.get_child(i) as Node2D
		dot.visible = false
		if i < cars.size():
			var at := _to_map(cars[i])
			var friend: bool = cars[i].has_meta(FRIEND)
			dot.visible = friend or at.length() < radius - traffic_size
			dot.position = size / 2.0 + (at.limit_length(radius) if friend else at)
			dot.scale = Vector2.ONE * (1.7 if friend else 1.0)
			# Opponents in a race have the colour of their paint.
			dot.modulate = cars[i].get_meta(&"dot_color", Color.WHITE)


## The place on the ring in this direction, beside the north marker if that is there.
func _to_ring(at: Vector2, radius: float) -> Vector2:
	var north := Vector2.UP.angle() - _heading
	var away := angle_difference(north, at.angle())
	var room := (NORTH_RADIUS + icon_size * edge_scale + 1.0) / radius
	if absf(away) < room:
		away = room if away >= 0.0 else -room
	return Vector2.from_angle(north + away) * radius


## Where a node is on the map, in pixels from the middle.
func _to_map(node: Node3D) -> Vector2:
	var offset := node.get_global_transform_interpolated().origin - _car.get_global_transform_interpolated().origin
	return _flat(offset).rotated(-_heading) * _get_radius() / _reach


func _draw() -> void:
	if _picture == null or not is_instance_valid(_car):
		return
	var here := _flat(_car.get_global_transform_interpolated().origin)
	# As triangles, because Godot would cut a polygon into triangles anew each frame.
	var to_picture := Transform2D(_heading, Vector2.ONE * _reach, 0.0, here - _area.position)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _triangles,
			Transform2D(0.0, Vector2.ONE * _get_radius(), 0.0, size / 2.0) * _circle,
			PackedColorArray([Color(1, 1, 1, opacity)]),
			Transform2D().scaled(Vector2.ONE / _area.size) * to_picture * _circle,
			PackedInt32Array(), PackedFloat32Array(), _picture.get_rid())
	if is_instance_valid(_building):
		_draw_built(here)


## What the player has built, as its outline seen from above, with a dark edge. The
## shapes are worked out in metres only when objects change or move; each frame only
## picks those inside the map and draws them all at once with one transform.
func _draw_built(here: Vector2) -> void:
	_built_age += get_process_delta_time()
	if _built_dirty or (_built_age > BUILT_REFRESH and _is_any_moving()):
		_collect_built()
	var radius := _get_radius()
	var scale := radius / _reach
	var indices := PackedInt32Array()
	for i in _built_centers.size():
		if _built_centers[i].distance_to(here) * scale < radius - 3.0:
			indices.append_array(_built_indices[i])
	if indices.is_empty():
		return
	var to_map := Transform2D(-_heading, Vector2.ONE * scale, 0.0,
			size / 2.0 - here.rotated(-_heading) * scale)
	var item := get_canvas_item()
	RenderingServer.canvas_item_add_set_transform(item, to_map)
	RenderingServer.canvas_item_add_triangle_array(item, indices, _built_points, _built_colors)
	RenderingServer.canvas_item_add_set_transform(item, Transform2D())


func _is_any_moving() -> bool:
	_built_age = 0.0
	for object in _building.get_objects():
		if not object.freeze and not object.sleeping:
			return true
	return false


func _collect_built() -> void:
	_built_dirty = false
	_built_age = 0.0
	_built_points.clear()
	_built_colors.clear()
	_built_centers.clear()
	_built_indices.clear()
	for object in _building.get_objects():
		var middle := _flat(object.global_position)
		var corners: Array[Vector2] = []
		if object.shape == BuiltObject.Shape.SPHERE:
			var r := maxf(object.size.x / 2.0, 1.0)
			for i in 8:
				corners.append(Vector2.from_angle(TAU * i / 8.0) * r)
		else:
			var basis := object.global_basis
			var across := _flat(basis.x) * object.size.x / 2.0
			var along := _flat(basis.z) * object.size.z / 2.0
			corners = [across + along, across - along, -across - along, -across + along]
		var indices := PackedInt32Array()
		for layer in 2:
			# First a little bigger and dark, then the object's colour on top.
			var first := _built_points.size()
			for corner in corners:
				var edge := corner.normalized() * BUILT_EDGE if layer == 0 else Vector2.ZERO
				_built_points.append(middle + corner + edge)
				_built_colors.append(DARK if layer == 0 else BuiltObject.COLORS[object.color])
			for i in range(1, corners.size() - 1):
				indices.append_array([first, first + i, first + i + 1])
		_built_centers.append(middle)
		_built_indices.append(indices)


func _draw_ring(on: Node2D) -> void:
	on.draw_arc(Vector2.ZERO, _get_radius() + RING_WIDTH / 2.0, 0.0, TAU, CIRCLE_STEPS + 1,
			Color(DARK, 0.85), RING_WIDTH, true)


func _draw_arrow(on: Node2D, color: Color) -> void:
	var shape := PackedVector2Array([Vector2(0, -10), Vector2(7, 8), Vector2(0, 4), Vector2(-7, 8)])
	on.draw_colored_polygon(shape, color)
	shape.append(shape[0])
	on.draw_polyline(shape, DARK, 1.5, true)


func _draw_dot(on: Node2D) -> void:
	on.draw_circle(Vector2.ZERO, traffic_size + 1.0, DARK, true, -1.0, true)
	on.draw_circle(Vector2.ZERO, traffic_size, TRAFFIC_COLOR, true, -1.0, true)


func _draw_north(on: Node2D) -> void:
	on.draw_circle(Vector2.ZERO, NORTH_RADIUS, NORTH_COLOR, true, -1.0, true)
	on.draw_circle(Vector2.ZERO, NORTH_RADIUS, Color.WHITE, false, 1.5, true)
	var font := get_theme_default_font()
	var font_size := 14
	var text_size := font.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var base := (font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0
	on.draw_string(font, Vector2(-text_size.x / 2.0, base), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)


func _draw_icon(on: Node2D, icon: Icon, color: Color) -> void:
	var r := icon_size
	on.draw_circle(Vector2.ZERO, r, Color.WHITE, true, -1.0, true)
	match icon:
		Icon.BALL:
			var patch := PackedVector2Array()
			for i in 5:
				var direction := Vector2.UP.rotated(TAU * i / 5.0)
				patch.append(direction * r * 0.42)
				on.draw_line(direction * r * 0.42, direction * r, DARK, 1.2, true)
			on.draw_colored_polygon(patch, DARK)
		Icon.TUNNEL:
			# An arch with a road in it.
			var arch := PackedVector2Array([Vector2(0.6, 0.55) * r, Vector2(-0.6, 0.55) * r])
			for i in 9:
				arch.append(Vector2(0.0, -0.05) * r + Vector2.from_angle(PI + PI * i / 8.0) * r * 0.6)
			on.draw_colored_polygon(arch, DARK)
			on.draw_line(Vector2(0, 0.5) * r, Vector2(0, -0.2) * r, Color.WHITE, 1.2, true)
		Icon.LOOP:
			# The road comes in, goes round once and leaves.
			on.draw_arc(Vector2(0, -0.1) * r, r * 0.45, 0.0, TAU, 24, DARK, 1.8, true)
			on.draw_line(Vector2(-0.75, 0.4) * r, Vector2(0.75, 0.4) * r, DARK, 1.8, true)
		Icon.WATERFALL:
			# A ledge with water falling from it into a pool.
			on.draw_line(Vector2(-0.6, -0.45) * r, Vector2(0.6, -0.45) * r, DARK, 2.0, true)
			for x: float in [-0.3, 0.0, 0.3]:
				on.draw_line(Vector2(x, -0.4) * r, Vector2(x * 1.2, 0.35) * r, WATER, 1.5, true)
			on.draw_line(Vector2(-0.6, 0.5) * r, Vector2(0.6, 0.5) * r, WATER, 1.5, true)
		Icon.CAR_WASH:
			# A car from the side below three drops.
			on.draw_colored_polygon(PackedVector2Array([Vector2(-0.65, 0.45) * r, Vector2(-0.65, 0.12) * r,
					Vector2(-0.38, 0.1) * r, Vector2(-0.22, -0.18) * r, Vector2(0.25, -0.18) * r,
					Vector2(0.42, 0.1) * r, Vector2(0.65, 0.15) * r, Vector2(0.65, 0.45) * r]), DARK)
			for x: float in [-0.35, 0.35]:
				on.draw_circle(Vector2(x, 0.47) * r, r * 0.17, DARK, true, -1.0, true)
			for x: float in [-0.4, 0.0, 0.4]:
				on.draw_line(Vector2(x, -0.68) * r, Vector2(x, -0.36) * r, WATER, 1.6, true)
		Icon.FLAG:
			on.draw_line(Vector2(-0.35, 0.7) * r, Vector2(-0.35, -0.7) * r, DARK, 1.6, true)
			on.draw_colored_polygon(PackedVector2Array([Vector2(-0.3, -0.7) * r,
					Vector2(0.65, -0.3) * r, Vector2(-0.3, 0.1) * r]), color)
	on.draw_circle(Vector2.ZERO, r, DARK, false, 1.5, true)


static func _flat(place: Vector3) -> Vector2:
	return Vector2(place.x, place.z)
