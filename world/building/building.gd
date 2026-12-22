class_name Building
extends Node3D
## Holds what the player has built in this level (a Bauwerk), loads and saves it, keeps
## the steps for undo and knows where objects may stand. Put one into each level where
## building is allowed; the build mode in the HUD finds it through its group.
##
## Saved as user://bauten/<level>/<id>.json, with current.txt naming the Bauwerk in the
## world. There is only one per level so far, but the files are ready for several.

## Something was built, changed or removed.
signal changed

const GROUP := &"building"
const FORMAT_VERSION := 1
const FIRST_ID := "1"
const FIRST_NAME := "Mein Bauwerk"
const UNDO_STEPS := 20
## A movable object this deep under water for this long goes back to where it was built.
const DEEP_WATER := 1.0
const SUNK_TIME := 3.0
## Seconds between checks for objects that have come to rest, been lost or sunk.
const CHECK_INTERVAL := 0.5
## Distance kept from the courses of lap timers, the tunnel and its entrances.
const COURSE_MARGIN := 3.0
## Objects this close count as touching, not as reaching into each other.
const GAP := 0.04
const TUNNEL_MARGIN := 6.0

## Room for so many objects, wherever they stand.
@export_range(1, 500, 1) var max_objects := 60
## Objects that fall below this height go back to where they were built.
@export var fall_height := -30.0
## Where Bauwerke are kept; tests use another folder.
@export var storage := "user://bauten"

var bauwerk_id := FIRST_ID
var bauwerk_name := FIRST_NAME

var _undo: Array[Array] = []
var _check_time := 0.0
## Whether movable objects were moving at the last check, so they are saved once at rest.
var _moving := false
var _sunk_since := {}
var _level: Level


func _ready() -> void:
	add_to_group(GROUP)
	# Its checks also run while building, where physics may run in the paused game.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_level = get_parent() as Level
	load_bauwerk()


## The folder of this level's Bauwerke.
func get_folder() -> String:
	var level := owner if owner else get_parent()
	return storage.path_join(level.scene_file_path.get_file().get_basename())


func get_objects() -> Array[BuiltObject]:
	var objects: Array[BuiltObject] = []
	for child in get_children():
		# The preview of an object being placed is not part of it yet.
		if child is BuiltObject and not child.is_queued_for_deletion() and not child.has_meta(&"preview"):
			objects.append(child)
	return objects


func is_full() -> bool:
	return get_objects().size() >= max_objects


## Call before each change, so that it can be undone.
func remember() -> void:
	_undo.append(_to_list())
	if _undo.size() > UNDO_STEPS:
		_undo.pop_front()


## Takes back the last remember(), for a change that came to nothing.
func forget_last() -> void:
	_undo.pop_back()


func can_undo() -> bool:
	return not _undo.is_empty()


func undo() -> void:
	if _undo.is_empty():
		return
	_apply_list(_undo.pop_back())
	save()


func add_object(object: BuiltObject) -> void:
	add_child(object)
	changed.emit()


func remove_object(object: BuiltObject) -> void:
	remove_child(object)
	object.queue_free()
	wake_all()
	changed.emit()


## Puts every object that was pushed around back where it was built.
func reset_all() -> void:
	for object in get_objects():
		object.go_home()
	wake_all()
	changed.emit()


func clear_all() -> void:
	for object in get_objects():
		remove_object(object)


## Why the object may not stand at this place, in German, or "" if it may.
func check_place(object: BuiltObject, place: Transform3D, new_object := false) -> String:
	if new_object and is_full():
		return "Kein Platz mehr: höchstens %d Teile" % max_objects
	var at := place.origin
	if _level and _level.map_area.has_area() and not _level.map_area.has_point(Vector2(at.x, at.z)):
		return "Außerhalb der Karte"
	var reach := object.size.length() / 2.0
	for timer in _find(LapTimer):
		if _near_course(timer, at, reach):
			return "Nicht auf der Rennstrecke" if not timer.one_way else "Nicht auf der Abfahrt"
	for tunnel in _find(Tunnel):
		var local: Vector3 = tunnel.global_transform.affine_inverse() * at
		if absf(local.x) < tunnel.width / 2.0 + TUNNEL_MARGIN + reach \
				and absf(local.z) < tunnel.length / 2.0 + TUNNEL_MARGIN + reach \
				and local.y < tunnel.height + reach + 2.0:
			return "Nicht im Tunnel"
	if not object.fixed and _water_depth(at - Vector3.UP * object.get_half_height(place.basis)) > 0.0:
		return "Ins Wasser nur feste Teile"
	return _check_overlap(object, place)


## Whether a point of the object is under water, and how deep.
func _water_depth(point: Vector3) -> float:
	var deepest := 0.0
	for node in get_tree().get_nodes_in_group(Water.GROUP):
		var water := node as Water
		var local := water.to_local(point)
		if absf(local.x) < water.size.x / 2.0 and absf(local.z) < water.size.y / 2.0:
			deepest = maxf(deepest, -local.y)
	return deepest


## Movable objects must not reach into anything, or physics pushes them apart violently.
## Fixed ones may reach into the ground and into other fixed objects.
func _check_overlap(object: BuiltObject, place: Transform3D) -> String:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shrunk_shape(object)
	query.transform = place * object.get_collision().transform
	query.collision_mask = BuiltObject.MASK
	query.exclude = [object.get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 16):
		var other: Object = hit.get("collider")
		var movable := other is RigidBody3D and not (other as RigidBody3D).freeze
		if movable:
			return "Stößt an das Auto" if other is Car else "Stößt an etwas"
		if not object.fixed:
			return "Steckt im Boden" if not other is BuiltObject else "Stößt an etwas"
	return ""


## Raises a place until the object stands on top of every object it would reach into.
## The ground is not looked at: the place's height above it comes from the caller.
func stack_on_objects(object: BuiltObject, place: Transform3D) -> Transform3D:
	var space := get_world_3d().direct_space_state
	var offset := object.get_collision().transform
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shrunk_shape(object)
	query.collision_mask = BuiltObject.OBJECT_LAYER
	query.exclude = [object.get_rid()]
	for i in 8:
		query.transform = place * offset
		query.motion = Vector3.ZERO
		var hits := space.intersect_shape(query, 16)
		if hits.is_empty():
			break
		var top := -INF
		for hit in hits:
			top = maxf(top, (hit.get("collider") as BuiltObject).get_top())
		# From just above them, come down onto them. If something higher is in the way
		# there, such as a bridge, the next round goes on top of that too.
		var bottom := place.origin.y - object.get_half_height(place.basis)
		var above := place
		above.origin.y += top - bottom + GAP * 3.0
		var drop := above.origin.y - place.origin.y
		query.transform = above * offset
		query.motion = Vector3.DOWN * drop
		var safe := space.cast_motion(query)[0]
		place = above
		# The shrunk shape stops a gap higher than the object's real bottom.
		place.origin.y += GAP - drop * safe
	return place


## Lets movable objects move again after something changed below or beside them.
func wake_all() -> void:
	for object in get_objects():
		if not object.freeze:
			object.sleeping = false


## A little smaller (by GAP on every side), so that touching is not overlapping.
func shrunk_shape(object: BuiltObject) -> Shape3D:
	var shape: Shape3D = object.get_collision().shape
	var gap := GAP
	if shape is BoxShape3D:
		var box := BoxShape3D.new()
		box.size = (shape.size - Vector3.ONE * gap * 2.0).max(Vector3.ONE * 0.05)
		return box
	if shape is SphereShape3D:
		var sphere := SphereShape3D.new()
		sphere.radius = maxf(shape.radius - gap, 0.05)
		return sphere
	if shape is CylinderShape3D:
		var cylinder := CylinderShape3D.new()
		cylinder.radius = maxf(shape.radius - gap, 0.05)
		cylinder.height = maxf(shape.height - gap * 2.0, 0.05)
		return cylinder
	var convex := ConvexPolygonShape3D.new()
	var points := PackedVector3Array()
	# Towards the middle of the box, which lies inside every one of these shapes, by the gap
	# along each axis, so that the bottom rises by exactly the gap.
	var half := object.size / 2.0
	var scale := (Vector3.ONE - Vector3.ONE * gap / half).max(Vector3.ONE * 0.1)
	for point: Vector3 in shape.points:
		points.append(point * scale)
	convex.points = points
	return convex


## The course of a lap timer: the line through its gates, as wide as they are.
func _near_course(timer: LapTimer, at: Vector3, reach: float) -> bool:
	var gates: Array[LapGate] = []
	for child in timer.get_children():
		if child is LapGate:
			gates.append(child)
	var count := gates.size() if timer.one_way else gates.size() + 1
	var flat := Vector2(at.x, at.z)
	for i in count - 1:
		var a := gates[i]
		var b := gates[(i + 1) % gates.size()]
		var pa := Vector2(a.global_position.x, a.global_position.z)
		var pb := Vector2(b.global_position.x, b.global_position.z)
		var closest := Geometry2D.get_closest_point_to_segment(flat, pa, pb)
		var width := maxf(a.half_width, b.half_width) + COURSE_MARGIN + reach
		if flat.distance_to(closest) < width and absf(at.y - lerpf(a.global_position.y,
				b.global_position.y, clampf(pa.distance_to(closest) / maxf(pa.distance_to(pb), 0.01), 0.0, 1.0))) < 15.0:
			return true
	return false


func _find(type: Script) -> Array:
	var root := owner if owner else get_parent()
	return root.find_children("*", "", true, false).filter(func(node: Node) -> bool:
		return is_instance_of(node, type))


func _physics_process(delta: float) -> void:
	_check_time += delta
	if _check_time < CHECK_INTERVAL:
		return
	var interval := _check_time
	_check_time = 0.0
	var moving := false
	for object in get_objects():
		if object.fixed:
			continue
		if not object.sleeping:
			moving = true
		if object.global_position.y < fall_height:
			object.go_home()
			continue
		if _water_depth(object.global_position) > DEEP_WATER:
			_sunk_since[object] = _sunk_since.get(object, 0.0) + interval
			if _sunk_since[object] > SUNK_TIME:
				_sunk_since.erase(object)
				object.go_home()
		else:
			_sunk_since.erase(object)
	# Saved once everything has come to rest, so that pushed objects stay where they are.
	if _moving and not moving:
		save()
	_moving = moving


func save() -> void:
	var folder := get_folder()
	DirAccess.make_dir_recursive_absolute(folder)
	var data := {
		"version": FORMAT_VERSION,
		"name": bauwerk_name,
		"level": folder.get_file(),
		"objects": _to_list(),
	}
	var file := FileAccess.open(folder.path_join(bauwerk_id + ".json"), FileAccess.WRITE)
	if file == null:
		push_warning("Cannot save the Bauwerk: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var current := FileAccess.open(folder.path_join("current.txt"), FileAccess.WRITE)
	if current:
		current.store_string(bauwerk_id)


func load_bauwerk() -> void:
	var folder := get_folder()
	bauwerk_id = FIRST_ID
	bauwerk_name = FIRST_NAME
	var current := FileAccess.get_file_as_string(folder.path_join("current.txt")).strip_edges()
	if current.is_valid_filename() and not current.is_empty():
		bauwerk_id = current
	var path := folder.path_join(bauwerk_id + ".json")
	var objects: Array = []
	if FileAccess.file_exists(path):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary:
			bauwerk_name = str(data.get("name", FIRST_NAME))
			if int(data.get("version", 0)) > FORMAT_VERSION:
				push_warning("The Bauwerk was saved by a newer version of the game")
			objects = data.get("objects", []) if data.get("objects") is Array else []
		else:
			push_warning("Cannot read the Bauwerk " + path)
	_apply_list(objects)
	_undo.clear()


func _to_list() -> Array:
	var list := []
	for object in get_objects():
		list.append(object.to_data())
	return list


func _apply_list(list: Array) -> void:
	for object in get_objects():
		remove_child(object)
		object.free()
	_sunk_since.clear()
	for data: Variant in list:
		if data is Dictionary:
			var object := BuiltObject.from_data(data)
			if object:
				add_child(object)
				object.reset_physics_interpolation()
	changed.emit()
