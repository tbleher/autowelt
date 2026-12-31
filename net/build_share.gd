class_name BuildShare
extends RefCounted
## The players' common Bauwerk while they play together. Every device keeps all parts of all levels,
## each with the time of its last change. Each new, changed or removed part is told to all others by
## itself, so several can build at once; if two change the same part, the later change counts
## everywhere, whatever the order of arrival. Who joins gets everything from everybody.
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
## Level -> part -> {"at": clock, "by": author of the change, "data": see BuiltObject.to_data, {} if removed}.
var _records: Dictionary[String, Dictionary] = {}
## Counts all changes, also those of others: a later change always has a higher number.
var _clock := 0
var _building: Building


func _init(game: Game, say: Callable) -> void:
	_game = game
	_say = say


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
			_building.put_part(id, parts[id].data)
	_building.parts_edited.connect(_on_parts_edited)


func leave_level() -> void:
	if is_instance_valid(_building):
		_building.save()
		_building.parts_edited.disconnect(_on_parts_edited)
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


## A change made by another player. Anything may be in the message.
func hear(message: Dictionary) -> void:
	if not active or not message.get("part") is String or not message.get("by") is String \
			or not message.get("at") is float or not message.get("where") is String or not message.get("data") is Dictionary:
		return
	var id: String = message.part
	var by: String = message.by
	var level: String = message.where
	if id.length() > 30 or by.length() > 10 or not (message.at >= 0.0 and message.at < MAX_CLOCK) \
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
		_building.put_part(id, data)


func _on_parts_edited(changes: Dictionary) -> void:
	var level := _game.get_level_path()
	var parts: Dictionary = _records.get_or_add(level, {})
	_clock += 1
	for id: String in changes:
		parts[id] = {"at": _clock, "by": author, "data": changes[id]}
		_say.call(_make_message(level, id))


func _make_message(level: String, id: String) -> Dictionary:
	var record: Dictionary = _records[level][id]
	return {"part": id, "where": level, "at": record.at, "by": record.by, "data": record.data}


func _count_all() -> int:
	var count := 0
	for parts: Dictionary in _records.values():
		count += parts.size()
	return count


func _count_standing(parts: Dictionary) -> int:
	return parts.values().reduce(func(count: int, record: Dictionary) -> int: return count + (1 if record.data else 0), 0)
