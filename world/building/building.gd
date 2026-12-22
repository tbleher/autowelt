class_name Building
extends Node3D
## Holds what the player has built in this level (a Bauwerk), loads and saves it, keeps
## the steps for undo and knows where objects may stand. Put one into each level where
## building is allowed; the build mode in the HUD finds it through its group.
##
## Saved as user://bauten/<level>/<id>.json, with current.txt naming the Bauwerk in the
## world. A level may have several; one at a time is in the world.

## Something was built, changed, removed or saved.
signal changed

const GROUP := &"building"
const FORMAT_VERSION := 1
const FIRST_ID := "1"
const FIRST_NAME := "Mein Bauwerk"
const EXAMPLE_NAME := "Beispiel"
## Example Bauwerke, one per level that has one, made by tools/make_example_bauwerk.gd.
const EXAMPLES := "res://world/building/examples/"
const UNDO_STEPS := 20
## Bauwerke per level.
const MAX_BAUWERKE := 20
const MAX_NAME_LENGTH := 30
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
	# Tests and tools (a script running the game) never touch the player's Bauwerke.
	if get_tree().get_script() != null:
		storage += "_tools"
	load_bauwerk()


## The folder of this level's Bauwerke.
func get_folder() -> String:
	var level := owner if owner else get_parent()
	return storage.path_join(level.scene_file_path.get_file().get_basename())


func get_objects() -> Array[BuiltObject]:
	var objects: Array[BuiltObject] = []
	for child in get_children():
		if child is BuiltObject and not child.is_queued_for_deletion():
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
	var hits: Array[Dictionary] = []
	for piece in shrunk_shapes(object):
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = piece.shape
		query.transform = place * piece.transform
		query.collision_mask = BuiltObject.MASK
		query.exclude = [object.get_rid()]
		hits.append_array(get_world_3d().direct_space_state.intersect_shape(query, 16))
	for hit in hits:
		var other: Object = hit.get("collider")
		# The car is frozen while building, but it is still in the way.
		if other is Car:
			return "Stößt an das Auto"
		if other is RigidBody3D and not (other as RigidBody3D).freeze:
			return "Stößt an etwas"
		if not object.fixed:
			return "Steckt im Boden" if not other is BuiltObject else "Stößt an etwas"
	return ""


## Raises a place until the object stands on top of every object it would reach into.
## The ground is not looked at: the place's height above it comes from the caller.
func stack_on_objects(object: BuiltObject, place: Transform3D) -> Transform3D:
	var space := get_world_3d().direct_space_state
	var queries: Array[PhysicsShapeQueryParameters3D] = []
	var offsets: Array[Transform3D] = []
	for piece in shrunk_shapes(object):
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = piece.shape
		query.collision_mask = BuiltObject.OBJECT_LAYER
		query.exclude = [object.get_rid()]
		queries.append(query)
		offsets.append(piece.transform)
	for i in 8:
		var hits: Array[Dictionary] = []
		for k in queries.size():
			queries[k].transform = place * offsets[k]
			queries[k].motion = Vector3.ZERO
			hits.append_array(space.intersect_shape(queries[k], 16))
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
		var safe := 1.0
		for k in queries.size():
			queries[k].transform = above * offsets[k]
			queries[k].motion = Vector3.DOWN * drop
			safe = minf(safe, space.cast_motion(queries[k])[0])
		place = above
		# The shrunk shape stops a gap higher than the object's real bottom.
		place.origin.y += GAP - drop * safe
	return place


## Lets movable objects move again after something changed below or beside them.
func wake_all() -> void:
	for object in get_objects():
		if not object.freeze:
			object.sleeping = false


## Its collision shapes, each a little smaller (by GAP on every side), so that touching is not
## overlapping: dictionaries with `shape` and its `transform` in the object.
func shrunk_shapes(object: BuiltObject) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for piece in object.get_collisions():
		list.append({"shape": _shrunk(piece.shape), "transform": piece.transform})
	return list


func _shrunk(shape: Shape3D) -> Shape3D:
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
	# Towards the middle of the box around it, by the gap along each axis, so that the bottom
	# rises by exactly the gap.
	var box := AABB(shape.points[0], Vector3.ZERO)
	for point: Vector3 in shape.points:
		box = box.expand(point)
	var middle := box.get_center()
	var scale := (Vector3.ONE - Vector3.ONE * gap / (box.size / 2.0).max(Vector3.ONE * 0.001)).max(Vector3.ONE * 0.1)
	for point: Vector3 in shape.points:
		points.append(middle + (point - middle) * scale)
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
	var file := FileAccess.open(folder.path_join(bauwerk_id + ".json"), FileAccess.WRITE)
	if file == null:
		push_warning("Cannot save the Bauwerk: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify(get_data(), "\t"))
	file.close()
	var current := FileAccess.open(folder.path_join("current.txt"), FileAccess.WRITE)
	if current:
		current.store_string(bauwerk_id)
	# Saved after every change in build mode, which moves objects without telling.
	changed.emit()


## The Bauwerk in the world, as it is saved.
func get_data() -> Dictionary:
	return {
		"version": FORMAT_VERSION,
		"name": bauwerk_name,
		"level": get_folder().get_file(),
		"objects": _to_list(),
	}


## Loads the Bauwerk that current.txt names.
func load_bauwerk() -> void:
	var current := FileAccess.get_file_as_string(get_folder().path_join("current.txt")).strip_edges()
	_load(current if _is_id(current) else FIRST_ID)


## This level's Bauwerke, sorted by id: id, name and number of objects of each.
## The one in the world is always there, even before it is first saved.
func list_bauwerke() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var folder := get_folder()
	# Nothing saved in this level yet; get_files_at would report an error.
	var files := DirAccess.get_files_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray()
	for file in files:
		var id := file.get_basename()
		if file.get_extension() != "json" or not _is_id(id) or id == bauwerk_id:
			continue
		var data := _read(folder.path_join(file))
		var objects: Variant = data.get("objects")
		list.append({"id": id, "name": str(data.get("name", FIRST_NAME)),
				"count": (objects as Array).size() if objects is Array else 0})
	list.append({"id": bauwerk_id, "name": bauwerk_name, "count": get_objects().size()})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.id) < int(b.id))
	return list


## Saves the Bauwerk in the world and puts another one there.
func switch_to(id: String) -> void:
	if id == bauwerk_id or not _is_id(id):
		return
	save()
	_load(id)
	save()


## A new, empty Bauwerk, or a copy of the one in the world, which then takes its place.
## Returns false when there are too many already.
func add_bauwerk(copy: bool) -> bool:
	var list := list_bauwerke()
	if list.size() >= MAX_BAUWERKE:
		return false
	save()
	var next := 1
	for entry in list:
		next = maxi(next, int(entry.id) + 1)
	bauwerk_id = str(next)
	if copy:
		bauwerk_name = (bauwerk_name + " (Kopie)").left(MAX_NAME_LENGTH)
	else:
		bauwerk_name = "Bauwerk %d" % next
		_apply_list([])
	_undo.clear()
	save()
	changed.emit()
	return true


## The level's example as a new Bauwerk in the world; false if there are too many already.
func add_example() -> bool:
	var objects: Variant = _read(get_example_path()).get("objects")
	if not objects is Array or list_bauwerke().size() >= MAX_BAUWERKE:
		return false
	add_bauwerk(false)
	bauwerk_name = EXAMPLE_NAME
	_apply_list(objects)
	save()
	return true


func has_example() -> bool:
	return FileAccess.file_exists(get_example_path())


func get_example_path() -> String:
	return EXAMPLES + get_folder().get_file() + ".json"


func rename(new_name: String) -> void:
	new_name = " ".join(new_name.split(" ", false)).strip_edges().left(MAX_NAME_LENGTH)
	if new_name.is_empty() or new_name == bauwerk_name:
		return
	bauwerk_name = new_name
	save()
	changed.emit()


## Deletes the Bauwerk in the world and puts the next one there; a new, empty one if
## it was the last.
func delete_current() -> void:
	var folder := get_folder()
	var list := list_bauwerke()
	var index := list.find_custom(func(entry: Dictionary) -> bool: return entry.id == bauwerk_id)
	DirAccess.remove_absolute(folder.path_join(bauwerk_id + ".json"))
	list.remove_at(index)
	if list.is_empty():
		_load(str(int(bauwerk_id) + 1))
		bauwerk_name = FIRST_NAME
	else:
		_load(list[mini(index, list.size() - 1)].id)
	save()


## The Bauwerk in the world of every level where it has objects, for an error report:
## the running level's as it is now, the others as saved.
static func collect_for_report(tree: SceneTree, folder := "user://bauten") -> Dictionary:
	var result := {}
	for level in DirAccess.get_directories_at(folder):
		var current := FileAccess.get_file_as_string(folder.path_join(level).path_join("current.txt")).strip_edges()
		if _is_id(current):
			result[level] = _read(folder.path_join(level).path_join(current + ".json"))
	for node in tree.get_nodes_in_group(GROUP):
		var building := node as Building
		result[building.get_folder().get_file()] = building.get_data()
	# Empty ones tell nothing.
	for level: String in result.keys():
		var objects: Variant = result[level].get("objects")
		if not objects is Array or (objects as Array).is_empty():
			result.erase(level)
	return result


func _load(id: String) -> void:
	bauwerk_id = id
	bauwerk_name = FIRST_NAME
	var path := get_folder().path_join(id + ".json")
	var objects: Array = []
	if FileAccess.file_exists(path):
		var data := _read(path)
		if data.is_empty():
			push_warning("Cannot read the Bauwerk " + path)
		bauwerk_name = str(data.get("name", FIRST_NAME))
		if int(data.get("version", 0)) > FORMAT_VERSION:
			push_warning("The Bauwerk was saved by a newer version of the game")
		objects = data.get("objects", []) if data.get("objects") is Array else []
	_apply_list(objects)
	_undo.clear()


static func _read(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


static func _is_id(text: String) -> bool:
	return text.is_valid_int() and int(text) > 0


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
