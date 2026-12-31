class_name BuildShare
extends RefCounted
## The players' common Bauwerk while they play together. Every device keeps all parts of all levels,
## each with the time of its last change. Each new, changed or removed part is told to all others by
## itself, so several can build at once; if two change the same part, the later change counts
## everywhere, whatever the order of arrival. Who joins gets everything from everybody.
## Where movable parts are pushed to is the business of PartsShare; here it is only kept where they rest.
## Used by Together; Building puts the parts into the world.

## More parts per level than may be built, as two players may each add the last one.
const MAX_PARTS := 100
## Changes kept in all, with those of removed parts.
const MAX_RECORDS := 3000
const MAX_CLOCK := 1 << 50

## Names the parts made here. Not the player number: that may be given to another one later.
static var author := make_session()

var active := false
## The same on all devices: which common Bauwerk this is.
var session := ""

var _game: Game
## Tells all others.
var _say: Callable
## Level -> part -> {"at": clock, "by": author of the change, "data": see BuiltObject.to_shared_data, {} if removed},
## and for a movable part that has been pushed "claim" (see PartsShare) and "pose", 7 numbers.
var _records: Dictionary[String, Dictionary] = {}
## Counts all changes, also those of others: a later change always has a higher number.
var _clock := 0
var _building: Building
var _parts: PartsShare


## `say` tells all others for certain; `send` bytes that may get lost to those in this level.
func _init(game: Game, car: Car, say: Callable, send: Callable) -> void:
	_game = game
	_say = say
	_parts = PartsShare.new(car)
	_parts.send = send
	_parts.rested = _on_rested


## Eight random digits.
static func make_session() -> String:
	# randi() gives the same on every device so early after the start.
	var random := RandomNumberGenerator.new()
	random.randomize()
	return "%08x" % random.randi()


static func is_session(value: Variant) -> bool:
	return value is String and value.length() == 8 and value.is_valid_hex_number()


## The own Bauwerke make room for the common one.
func start(new_session: String) -> void:
	if active:
		return
	active = true
	session = new_session
	enter()


## The player has come into a level.
func enter() -> void:
	leave_level()
	if not active:
		return
	_building = _game.get_tree().get_first_node_in_group(Building.GROUP) as Building
	if _building == null or not _game.get_level().is_ancestor_of(_building):
		_building = null
		return
	_building.begin_shared(session)
	var parts: Dictionary = _records.get(_game.get_level_path(), {})
	for id: String in parts:
		if parts[id].data:
			_put_part(id, parts[id])
	_building.is_others = _parts.is_others
	_building.parts_edited.connect(_on_parts_edited)
	_building.put_home.connect(_parts.take_charge)


func leave_level() -> void:
	if is_instance_valid(_building):
		_building.save()
		_parts.leave()
		_building.parts_edited.disconnect(_on_parts_edited)
		_building.put_home.disconnect(_parts.take_charge)
		_building.is_others = Callable()
	_building = null


## Everybody gets their own Bauwerk back; the common one goes into the list.
func finish() -> void:
	active = false
	var building := _building
	leave_level()
	if is_instance_valid(building):
		building.end_shared()
	_records.clear()


## Whether the player is building right now, while the others go on driving.
func is_building() -> bool:
	return is_instance_valid(_building) and _building.editing


func tell_all_to(partner: Partner) -> void:
	for level in _records:
		for id: String in _records[level]:
			partner.say(_make_message(level, id))
			if _records[level][id].has("pose"):
				partner.say(_make_rest_message(level, id))


## Once per physics step. `drivers`: the other cars in this level, by player number.
func update(number: int, visit: int, has_ball: bool, drivers: Dictionary[int, RemoteDriver], delta: float) -> void:
	_parts.number = number
	if not is_instance_valid(_building) or _building.get_tree().paused and not _building.editing:
		return
	_parts.visit = visit
	_parts.has_ball = has_ball
	_parts.is_building = _building.editing
	_parts.update(drivers, delta)


## Where parts are that another player pushes in this level.
func take(state: PartsState, from: int) -> void:
	if is_instance_valid(_building):
		_parts.take(state, from)


## Another player says where a part has come to rest. Anything may be in the message.
func hear_rest(message: Dictionary, from: int) -> void:
	if not active or not message.get("rest") is String or not message.get("where") is String \
			or not message.get("at") is float or not message.get("claim") is float or not (message.claim >= 0.0 and message.claim < 1e6) \
			or not BuiltObject._are_numbers(message.get("pose"), 7):
		return
	var level: String = message.where
	var id: String = message.rest
	var record: Dictionary = _records.get(level, {}).get(id, {})
	if record.is_empty() or record.at != message.at or record.data.is_empty() or record.data.fixed:
		return
	var turn := Quaternion(message.pose[3], message.pose[4], message.pose[5], message.pose[6])
	if absf(turn.length() - 1.0) > 0.05:
		return
	var claim := int(message.claim)
	if level == _game.get_level_path() and is_instance_valid(_building):
		if not _parts.take_rest(id, claim, _get_place(message.pose), from):
			return
	elif claim < record.get("claim", 0):
		return
	record.claim = claim
	record.pose = message.pose


## A change made by another player. Anything may be in the message.
func hear(message: Dictionary) -> void:
	if not active or not message.get("part") is String or not message.get("by") is String \
			or not message.get("at") is float or not message.get("where") is String or not message.get("data") is Dictionary:
		return
	var id: String = message.part
	var by: String = message.by
	var level: String = message.where
	if not _is_part(id) or by.length() > 10 or not (message.at >= 0.0 and message.at < MAX_CLOCK) \
			or not _game.level_names.has(level):
		return
	var data := {}
	if message.data:
		data = BuiltObject.check_data(message.data)
		if data.is_empty():
			return
	var at := int(message.at)
	_clock = maxi(_clock, at)
	var parts: Dictionary = _records.get_or_add(level, {})
	var old: Dictionary = parts.get(id, {})
	if old and (at < old.at or at == old.at and by <= old.by):
		return
	if old.is_empty() and (_count_all() >= MAX_RECORDS or data and _count_standing(parts) >= MAX_PARTS):
		return
	parts[id] = {"at": at, "by": by, "data": data}
	if is_instance_valid(_building) and level == _game.get_level_path():
		_put_part(id, parts[id])


## Names of parts are an author and a number.
static func _is_part(id: String) -> bool:
	var halves := id.split("-")
	return halves.size() == 2 and is_session(halves[0]) and halves[0] == halves[0].to_lower() \
			and halves[1].length() < 10 and halves[1].is_valid_int() and halves[1] == str(int(halves[1])) and int(halves[1]) >= 0


func _put_part(id: String, record: Dictionary, mine := false) -> void:
	if not mine:
		_building.put_part(id, record.data)
	var object := _building._find_part(id)
	_parts.remove(id)
	if object and not object.fixed:
		if record.has("pose"):
			object.global_transform = _get_place(record.pose)
			object.reset_physics_interpolation()
			_building._let_wait(object)
		_parts.add(object, record.at, record.get("claim", 0), object.get_home() if not record.has("pose") else object.global_transform, mine)


static func _get_place(pose: Array) -> Transform3D:
	return Transform3D(Basis(Quaternion(pose[3], pose[4], pose[5], pose[6]).normalized()), Vector3(pose[0], pose[1], pose[2]))


func _on_rested(id: String, claim: int, place: Transform3D) -> void:
	var level := _game.get_level_path() if _building.is_inside_tree() else ""
	var record: Dictionary = _records.get(level, {}).get(id, {})
	if record.is_empty():
		return
	var turn := place.basis.get_rotation_quaternion()
	record.claim = claim
	record.pose = [place.origin.x, place.origin.y, place.origin.z, turn.x, turn.y, turn.z, turn.w]
	_say.call(_make_rest_message(level, id))


func _on_parts_edited(changes: Dictionary) -> void:
	var level := _game.get_level_path()
	var parts: Dictionary = _records.get_or_add(level, {})
	_clock += 1
	_parts.note_edit()
	for id: String in changes:
		parts[id] = {"at": _clock, "by": author, "data": changes[id]}
		_put_part(id, parts[id], true)
		_say.call(_make_message(level, id))


func _make_message(level: String, id: String) -> Dictionary:
	var record: Dictionary = _records[level][id]
	return {"part": id, "where": level, "at": record.at, "by": record.by, "data": record.data}


func _make_rest_message(level: String, id: String) -> Dictionary:
	var record: Dictionary = _records[level][id]
	return {"rest": id, "where": level, "at": record.at, "claim": record.claim, "pose": record.pose}


func _count_all() -> int:
	var count := 0
	for parts: Dictionary in _records.values():
		count += parts.size()
	return count


func _count_standing(parts: Dictionary) -> int:
	return parts.values().reduce(func(count: int, record: Dictionary) -> int: return count + (1 if record.data else 0), 0)
