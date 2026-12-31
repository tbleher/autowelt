extends SceneTree
## Tests building together with three games: starts two more, connected by links as bad as a poor Wi-Fi
## (together_test_link.gd). In real time, about 60 s.
##   $G --headless --path . -s tools/together_build_test.gd
##   ... -- walls        tests movable parts instead: cars through walls of foam, one at a time and both at once
##   ... -- parts        the other movable parts: the menu, a seesaw, edits, joining later
##   ... -- ball         the game's own ball against a movable part, in the hills
## The guests do what the host's test tells them, and report what stands in their worlds.

const Link := preload("res://tools/together_test_link.gd")
## A flat place in the hills beside the start.
const SPOT := Vector3(30, 0, 40)

var _good := true
var _game: Game
var _car: Car
var _together: Together
var _links: Array[Link] = []
var _reports: Array[Dictionary] = [{}, {}, {}]
## Where the movable parts stand in the test area.
const AREA := Vector3(100, 0, 0)
var _mode := ""
var _past: Array[Array] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	for mode: String in ["walls", "parts", "ball"]:
		if mode in arguments:
			_mode = mode
	var guest := int(arguments[0]) if arguments and arguments[0].is_valid_int() else 0
	Building.tools_folder = "_together_%s_%d" % [_mode, guest]
	_clear_storage()
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	_game = current_scene as Game
	await _enter("test_world" if _mode in ["walls", "parts"] else "hills_world")
	_car = get_first_node_in_group(&"player")
	_together = _game.together
	Link.next_code = 420 + guest * 10
	_together.make_link = func() -> PeerLink:
		var link := Link.new()
		link.port_shift = {"": 200, "walls": 300, "parts": 400, "ball": 500}[_mode]
		if guest == 0:
			link.told = _note.bind(_links.size())
		elif _links.is_empty():
			link.told = _obey
		else:
			link.told = func(_message: Dictionary) -> void: pass
		_links.append(link)
		return link
	# Everybody has something of their own.
	_place(_building(), BuiltObject.Shape.BOX, Vector3(-20 - guest, 1, 0))
	_building().save()
	if guest:
		physics_frame.connect(_report)
		_together.join("%04d" % int(arguments[1]))
		await _wait(15.0)
		while is_instance_valid(_links[0]) and Time.get_ticks_msec() - _links[0].heard < 8000:
			await _wait(1.0)
		_clear_storage()
		quit()
		return
	var games: Array[int] = []
	if _mode:
		await _test_movable(games)
	else:
		await _test(games)
	for game in games:
		if OS.is_process_running(game):
			OS.kill(game)
	_clear_storage()
	for i: int in [1, 2]:
		Building.tools_folder = "_together_%s_%d" % [_mode, i]
		_clear_storage()
	print("PASS together build" if _good else "FAIL together build")
	quit(0 if _good else 1)


func _test(games: Array[int]) -> void:
	_check("alone, the own Bauwerk is there", _building().get_objects().size() == 1 and not _building().shared)
	_together.host()
	_start_guest(games, 1)
	await _until(func() -> bool: return _reports[1].get("shared", false) and _building().shared, 25.0)
	_check("each has a name of its own", _reports[1].author != BuildShare.author)
	_check("together: a common, empty Bauwerk", _building().shared and _parts().is_empty() and _reports[1].get("parts") == {})
	if not _good:
		return

	# With the build mode, while the guest drives on.
	var mode: BuildMode = _game.get_node("HUD")._build
	_car.start_again_at(_ground(SPOT))
	await _wait(1.0)
	mode.enter()
	_check("no gravity button, but physics for the others' cars", not mode._gravity_button.visible)
	mode._choose_shape(BuiltObject.Shape.RAMP)
	await _agree(1, "a ramp from the build mode is there too", 1)
	mode._next_turbo()
	mode._set_color(5)
	await _agree(1, "with turbo and colour", 1)
	mode._deselect()
	mode._choose_shape(BuiltObject.Shape.SPHERE)
	_check("a ball can move", not mode._selected.fixed)
	mode._toggle_fixed()
	_check("and can be made fixed", mode._selected.fixed)
	mode._deselect()
	_links[0].tell({"drive": 1.0})
	var other: Car = _together.partners[0].car
	var from := other.global_position
	await _wait(2.0)
	_links[0].tell({"drive": 0.0})
	_check("the builder sees the other car drive: %.1f m" % other.global_position.distance_to(from), other.global_position.distance_to(from) > 4.0)
	_check("where it is: %.2f m" % other.global_position.distance_to(_reports[1].place), other.global_position.distance_to(_reports[1].place) < 1.5)

	# The guest changes and removes parts, while one is selected here.
	var ramp: String = _parts().keys()[0]
	var ball: String = _parts().keys()[1]
	mode._select(_building()._find_part(ramp))
	_links[0].tell({"move": [ramp, 0.5]})
	await _wait(0.4)
	await _agree(1, "the guest raises the ramp", 2)
	_check("which is still selected here", mode._selected and mode._selected.part == ramp and mode._state == BuildMode.State.SELECTED)
	_links[0].tell({"remove": ramp})
	await _agree(1, "the guest removes it", 1)
	await process_frame
	_check("nothing is selected any more", mode._selected == null and mode._state == BuildMode.State.IDLE)

	# Undo takes back only what was done here.
	_links[0].tell({"add": SPOT + Vector3(0, 1, 12)})
	await _agree(1, "the guest builds something", 2)
	mode._undo()
	mode._undo()
	await _agree(1, "undo here: only the ball goes", 1)
	_check("the guest's part stays", not _parts().has(ball))
	mode._undo()
	mode._undo()
	mode._undo()
	await _agree(1, "more undo does not bring back what the guest removed", 1)
	_links[0].tell({"undo": true})
	await _agree(1, "the guest undoes, too", 0)
	mode.leave()

	# Both change the same part at once.
	var box := _place(_building(), BuiltObject.Shape.BOX, SPOT + Vector3(0, 1, 12))
	_building().save()
	await _agree(1, "a box", 1)
	for i in 5:
		_links[0].tell({"move": [box.part, 0.25 * (i + 1)]})
		box.home_position.x += 0.25
		box.go_home()
		_building().save()
		await _wait(0.02 * i)
	await _agree(1, "both change it at once: the same everywhere", 1)

	# On a car that stands.
	_links[0].tell({"place": SPOT + Vector3(-8, 0, 0)})
	await _wait(1.5)
	_place(_building(), BuiltObject.Shape.BOX, _reports[1].place)
	_building().save()
	await _agree(1, "a box on the other car", 2)
	await _wait(0.3)
	print("  its car is %.2f m from there, %.1f m/s" % [_reports[1].place.distance_to(_building().get_objects()[-1].global_position), _reports[1].speed])
	_check("is not solid there: %s" % _reports[1].waiting, _reports[1].waiting == 1)
	_links[0].tell({"place": SPOT + Vector3(-15, 0, 0)})
	await _wait(1.0)
	_check("until the car has gone", _reports[1].waiting == 0)

	# Nonsense.
	var clock := _together._build._clock
	var good := {"shape": "box", "material": "wood", "color": 1.0, "size": [1.0, 1.0, 1.0], "home": [0.0, 1.0, 0.0, 0.0, 0.0], "fixed": true}
	for bad: Variant in [null, 3.0, [], {"shape": "box"}, good.merged({"shape": 7.0}, true), good.merged({"color": []}, true),
			good.merged({"size": [1.0, "a", 1.0]}, true), good.merged({"home": [0.0, 1e30, 0.0, 0.0, 0.0]}, true), good.merged({"turbo": {}}, true)]:
		_together._build.hear({"part": "00000001-1", "by": "y", "at": clock + 5.0, "where": _game.get_level_path(), "data": bad})
	for bad: Dictionary in [{"at": -1.0}, {"at": "1"}, {"at": INF}, {"at": NAN}, {"where": "res://nowhere.tscn"}, {"where": 1.0}, {"part": 1.0}, {"part": "x"}, {"part": "00000001-1-1"}, {"by": null}]:
		_together._build.hear({"part": "00000001-1", "by": "y", "at": clock + 5.0, "where": _game.get_level_path(), "data": good}.merged(bad, true))
	await _agree(1, "nonsense does no harm", 2)

	# The own one as a copy; one more player; another level.
	var own := _building().list_own()
	_check("the own Bauwerk is in the list", own.size() == 1 and own[0].count == 1)
	_check("a copy of it is added, once", _building().add_own(own[0].id) == "" and _building().add_own(own[0].id) != "")
	_check("and of the example", _building().add_own("") == "")
	var count := _parts().size()
	await _agree(1, "all of it arrives", count)
	_start_guest(games, 2)
	await _until(func() -> bool: return _reports[2].get("parts", {}).size() == count, 25.0)
	await _agree(2, "a later player gets everything", count)
	_links[1].tell({"add": SPOT + Vector3(6, 1, 12)})
	await _agree(1, "what the third builds comes to the second", count + 1)
	await _agree(2, "and here", count + 1)
	await _enter("town")
	_links[1].tell({"add": SPOT + Vector3(9, 1, 12)})
	await _wait(0.5)
	await _enter("hills_world")
	await _agree(2, "built while the host was elsewhere", count + 2)
	_building().clear_all()
	_building().save()
	_check("the own parts are removed: %d left" % _parts().size(), _parts().size() == 2)
	await _agree(1, "for all", 2)

	# The end.
	_together.leave()
	await _wait(0.5)
	_check("the own Bauwerk is back", not _building().shared and _building().get_objects().size() == 1 and _building().bauwerk_name == Building.FIRST_NAME)
	var list := _building().list_bauwerke()
	_check("the common one is in the list: %s" % str(list), list.size() == 2 and list[1].count == 2 and list[1].name.begins_with("Gemeinsam "))
	_building().switch_to(list[1].id)
	_check("and can be opened", _building().get_objects().size() == 2)
	await _wait(0.5)
	_check("the others go on with it", _reports[1].parts.size() == 2 and _reports[1].shared and _reports[2].shared)


## In the test area, which is flat.
func _test_movable(games: Array[int]) -> void:
	_together.host()
	_start_guest(games, 1)
	await _until(func() -> bool: return _reports[1].get("shared", false) and _building().shared, 25.0)
	await _wait(1.0)
	_place_car(_car, AREA + Vector3(-12, 0, 0))
	_links[0].tell({"place": AREA + Vector3(12, 0, -20)})
	if _mode == "walls":
		await _test_walls()
	elif _mode == "ball":
		await _test_ball()
	else:
		await _test_parts(games)


func _test_walls() -> void:
	var shape := BuiltObject.Shape
	var stuff := BuiltObject.Stuff
	# A wall of foam, three high.
	for y in 3:
		for x in 4:
			_place(_building(), shape.BOX, AREA + Vector3(12 + x * 1.02 - 1.5, 0.52 + y * 1.01, 0), false, Vector3.ONE, stuff.FOAM)
	_building().save()
	await _rest("a wall that settles")
	_links[0].tell({"speed": 14.0})
	var worst := await _watch(5.0)
	await _rest("the guest drives through it (%s)" % worst)
	_check("it has fallen here, too: %s" % str(_heights()), _heights().count(0.5) > 4)

	# Back, for all, and through it again from here.
	_building().reset_all()
	await _rest("put back")
	_check("the wall stands again", _poses().values().filter(func(p: Transform3D) -> bool: return p.origin.y > 2.0).size() == 4)
	_links[0].tell({"place": AREA + Vector3(-12, 0, 0)})
	_place_car(_car, AREA + Vector3(12, 0, -14))
	await _wait(0.5)
	_car.linear_velocity = _car.global_basis.z * 14.0
	worst = await _watch(5.0)
	await _rest("the host drives through it (%s)" % worst)
	_building().reset_all()
	await _rest("put back again")

	# Both into it at once, from both sides.
	_links[0].tell({"place": AREA + Vector3(11, 0, -14)})
	_place_car(_car, AREA + Vector3(13, 0, 14), PI)
	await _wait(1.0)
	_links[0].tell({"speed": 12.0})
	_car.linear_velocity = _car.global_basis.z * 12.0
	worst = await _watch(6.0)
	var begin := Time.get_ticks_usec()
	for i in 100:
		_together._build._parts.update({}, 0.0)
	print("  %.3f ms per physics step for %d parts" % [(Time.get_ticks_usec() - begin) / 1e5, _poses().size()])
	await _rest("both at once (%s)" % worst)


func _test_parts(games: Array[int]) -> void:
	var shape := BuiltObject.Shape
	var stuff := BuiltObject.Stuff
	# The guest pushes, and opens the menu meanwhile.
	_place(_building(), shape.SPHERE, AREA + Vector3(30, 1.02, 0), false, Vector3.ONE * 2.0, stuff.RUBBER)
	_building().save()
	await _rest("a rubber ball")
	_links[0].tell({"place": AREA + Vector3(30, 0, -12)})
	await _wait(0.5)
	_links[0].tell({"speed": 12.0})
	await _wait(1.0)
	_links[0].tell({"pause": true})
	await _wait(3.0)
	_links[0].tell({"pause": false})
	await _wait(1.0)
	# It rolls on for half a minute.
	_check("the menu while it rolls: %.2f m off" % _get_difference(1), _get_difference(1) < 0.4 and _get_chiefs() == 1)

	# A seesaw.
	_building().clear_all()
	_place(_building(), shape.HILL, AREA + Vector3(0, 0.25, 40), true, Vector3(4, 0.5, 1))
	var plank := _place(_building(), shape.BOX, AREA + Vector3(0, 0.64, 39.97), false, Vector3(3, 0.25, 9))
	_building().save()
	await _rest("a seesaw settles")
	_place_car(_car, AREA + Vector3(-15, 0, 60))
	_links[0].tell({"place": AREA + Vector3(0, 0, 28)})
	await _wait(0.5)
	var before := plank.global_transform
	_links[0].tell({"speed": 6.0, "drive": 0.35})
	var worst := await _watch(4.0)
	_links[0].tell({"drive": 0.0})
	_links[0].tell({"place": AREA + Vector3(-15, 0, 20)})
	await _rest("the guest drives over it (%s)" % worst)
	_check("it has tipped: %.2f" % plank.global_basis.z.y, signf(plank.global_basis.z.y) != signf(before.basis.z.y))

	# Taking away what others stand on; an edit; somebody who comes later.
	_building().clear_all()
	var foot := _place(_building(), shape.BOX, AREA + Vector3(-30, 0.5, 0), true)
	_place(_building(), shape.BOX, AREA + Vector3(-30, 1.52, 0), false, Vector3.ONE)
	_building().save()
	await _rest("a box on a fixed one")
	_building().remove_object(foot)
	_building().save()
	await _wait(0.5)
	await _rest("falls when that is removed")
	_check("onto the ground: %.2f" % _poses().values()[0].origin.y, _poses().values()[0].origin.y < 0.6)
	_links[0].tell({"build": [shape.CYLINDER, AREA + Vector3(-34, 3, 0), Vector3.ONE]})
	await _wait(0.5)
	await _rest("the guest lets a cylinder fall")
	_check("two parts", _poses().size() == 2)
	_start_guest(games, 2)
	await _until(func() -> bool: return _reports[2].get("poses", {}).size() == 2, 25.0)
	await _rest("who comes later finds them there", 2)


## The game's own ball against a light part, in the hills.
func _test_ball() -> void:
	var ball: KickBall = get_first_node_in_group(KickBall.GROUP)
	var from := ball.global_position
	_place(_building(), BuiltObject.Shape.BOX, _ground(from + Vector3(0, 0, 7)).origin + Vector3.UP * 0.2, false, Vector3.ONE, BuiltObject.Stuff.FOAM)
	_building().save()
	await _rest("a foam block")
	var before: Vector3 = _poses().values()[0].origin
	_together._ball._on_touched(_car)
	ball.put_at(from + Vector3.UP * 0.2, Vector3(0, 1, 14), Vector3.ZERO)
	var worst := await _watch(3.0)
	await _rest("hit by the ball (%s)" % worst)
	var way: float = before.distance_to(_poses().values()[0].origin)
	_check("it has moved: %.1f m" % way, way > 0.5)


## Waits until everything rests; then it must lie at the same places here and there.
func _rest(what: String, guest := 1) -> void:
	await _wait(0.6)
	await _until(func() -> bool: return _get_chiefs() == 0 and _reports[guest].get("chiefs", 1) == 0 \
			and _get_difference(guest) < 0.04, 12.0)
	_check("%s: %d parts, %.3f m off, %d and %d in motion" % [what, _poses().size(), _get_difference(guest), _get_chiefs(), _reports[guest].get("chiefs", -1)],
			_get_difference(guest) < 0.04 and _get_chiefs() == 0 and _reports[guest].chiefs == 0)
	if _get_chiefs() or _reports[guest].chiefs:
		print("  here  ", _describe_tracks(), "\n  there ", _reports[guest].tracks)


## How far the parts are apart in the two games while something happens.
func _watch(seconds: float) -> String:
	var differences: Array[float] = []
	var begin := Time.get_ticks_msec()
	while Time.get_ticks_msec() - begin < seconds * 1000.0:
		await physics_frame
		_past.append([Time.get_unix_time_from_system(), _poses()])
		if _past.size() > 60:
			_past.pop_front()
		# What stood here when the guest wrote its report.
		var then := _past[0]
		for entry in _past:
			if absf(entry[0] - _reports[1].time) < absf(then[0] - _reports[1].time):
				then = entry
		differences.append(_get_difference(1, then[1]))
	differences.sort()
	return "the worst part usually %.2f, 95 %% under %.2f, at most %.2f m off" % [differences[differences.size() / 2],
			differences[int(differences.size() * 0.95)], differences[-1]]


func _get_difference(guest: int, here := _poses()) -> float:
	var there: Dictionary = _reports[guest].get("poses", {})
	if there.size() != here.size():
		return INF
	var most := 0.0
	for id: String in here:
		if not there.has(id):
			return INF
		most = maxf(most, (here[id] as Transform3D).origin.distance_to(there[id].origin))
	return most


func _heights() -> Array:
	var heights := _poses().values().map(func(p: Transform3D) -> float: return snappedf(p.origin.y, 0.1))
	heights.sort()
	return heights


func _poses() -> Dictionary:
	var poses := {}
	for object in _building().get_objects():
		if not object.fixed:
			poses[object.part] = object.global_transform
	return poses


func _describe_tracks() -> Array:
	return _together._build._parts._tracks.values().map(func(track: PartsShare.Track) -> String:
		return "chief %d claim %d speed %.2f%s quiet %.1f still %.1f at %s" % [track.chief, track.claim, track.object.linear_velocity.length(),
				" asleep" if track.object.sleeping else "", track.quiet, track.still, track.object.global_position.snapped(Vector3.ONE * 0.01)])


## How many parts somebody is in charge of, as this game sees it.
func _get_chiefs() -> int:
	return _together._build._parts._tracks.values().filter(func(track: PartsShare.Track) -> bool: return track.chief != PartsShare.NOBODY).size()


func _place_car(car: Car, at: Vector3, turn := 0.0) -> void:
	car.start_again_at(Transform3D(Basis(Vector3.UP, turn), at + Vector3.UP * 0.4))


func _start_guest(games: Array[int], guest: int) -> void:
	games.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "tools/together_build_test.gd", "--", str(guest), _together._link.real_code] + ([_mode] if _mode else [])))


## Whether that guest has the same parts as this game, and so many.
func _agree(guest: int, what: String, count: int) -> void:
	await _until(func() -> bool: return _parts().size() == count and _reports[guest].get("parts") == _parts(), 4.0)
	var same: bool = _reports[guest].get("parts") == _parts()
	_check("%s: %d parts" % [what, _parts().size()], same and _parts().size() == count)
	if not same:
		var there: Dictionary = _reports[guest].get("parts", {})
		for part: String in _parts().merged(there):
			if _parts().get(part) != there.get(part):
				print("  ", part, " here ", _parts().get(part), " there ", there.get(part))


func _obey(order: Dictionary) -> void:
	var building := _building()
	if order.has("drive"):
		if order.drive:
			Input.action_press("accelerate", order.drive)
		else:
			Input.action_release("accelerate")
	if order.has("place"):
		_car.start_again_at(_ground(order.place))
	if order.has("add"):
		_place(building, BuiltObject.Shape.WEDGE, order.add)
		building.save()
	if order.has("move"):
		var object := building._find_part(order.move[0])
		object.home_position.y += order.move[1]
		object.go_home()
		building.save()
	if order.has("remove"):
		building.remove_object(building._find_part(order.remove))
		building.save()
	if order.has("speed"):
		_car.linear_velocity = _car.global_basis.z * order.speed
	if order.has("pause"):
		paused = order.pause
	if order.has("build"):
		_place(building, order.build[0], order.build[1], false, order.build[2])
		building.save()
	if order.has("undo"):
		building.undo()


func _report() -> void:
	if _links.is_empty() or not is_instance_valid(_links[0]) or not is_instance_valid(_car) or not _links[0]._connected or _building() == null:
		return
	if _mode:
		_links[0].tell({"shared": _building().shared, "time": Time.get_unix_time_from_system(),
				"tracks": _describe_tracks(), "place": _car.global_position, "poses": _poses(), "chiefs": _get_chiefs()})
		return
	_links[0].tell({"shared": _building().shared, "author": BuildShare.author, "parts": _parts(), "place": _car.global_position, "speed": _car.linear_velocity.length(),
			"waiting": _building().get_objects().filter(func(o: BuiltObject) -> bool: return o.waiting).size()})


func _note(report: Dictionary, index: int) -> void:
	if index < 2:
		_reports[index + 1] = report


## Every part with where it is and what it looks like, in short.
func _parts() -> Dictionary:
	var parts := {}
	for object in _building().get_objects():
		parts[object.part] = "%s %s %s %d %d" % [object.home_position.snapped(Vector3.ONE * 0.001), object.size, object.shape, object.color, object.turbo]
	return parts


func _place(building: Building, shape: BuiltObject.Shape, at: Vector3, fixed := true, size := Vector3(2, 1, 2),
		stuff := BuiltObject.Stuff.WOOD) -> BuiltObject:
	var object := BuiltObject.new()
	object.shape = shape
	object.fixed = fixed
	object.size = size
	object.stuff = stuff
	object.home_position = at
	object.rebuild()
	object.transform = object.get_home()
	building.add_object(object)
	return object


func _building() -> Building:
	return get_first_node_in_group(Building.GROUP) as Building


func _ground(at: Vector3) -> Transform3D:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 60.0, at + Vector3.DOWN * 60.0, 1)
	var hit := _car.get_world_3d().direct_space_state.intersect_ray(query)
	return Transform3D(Basis.IDENTITY, (hit.position if hit else at) + Vector3.UP * 0.5)


func _enter(level: String) -> void:
	await _game.change_level(_game.levels.find_custom(func(path: String) -> bool: return _game._to_path(path).contains(level)))


func _clear_storage() -> void:
	var folder := "user://bauten" + Building.tools_folder
	for level in DirAccess.get_directories_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray():
		for file in DirAccess.get_files_at(folder.path_join(level)):
			DirAccess.remove_absolute(folder.path_join(level).path_join(file))
		DirAccess.remove_absolute(folder.path_join(level))
	DirAccess.remove_absolute(folder)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> void:
	var begin := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - begin < seconds * 1000.0:
		await process_frame


func _check(what: String, ok: bool) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_good = _good and ok
