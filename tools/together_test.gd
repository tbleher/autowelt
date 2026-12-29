extends SceneTree
## Tests playing together: starts a second game as the guest and connects both through a link as bad
## as a poor Wi-Fi (together_test_link.gd). In real time, about 60 s.
##   $G --headless --path . -s tools/together_test.gd
## The guest does what the host's test tells it, and reports where the cars are on its side.

const Link := preload("res://tools/together_test_link.gd")
## Empty, flat ground in the test area.
const FREE := Vector3(200, 0.3, 80)

var _good := true
var _game: Game
var _car: Car
var _together: Together
var _link: Link
## The guest's reports: [time, own place, own velocity, place of the host's car there or INF].
var _reports: Array[Array] = []
## The same of this side.
var _own: Array[Array] = []
var _last_report := {}


func _initialize() -> void:
	_run()


func _run() -> void:
	var guest := "guest" in OS.get_cmdline_user_args()
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	_game = current_scene as Game
	await _enter("hills_world" if guest else "test_world")
	_car = get_first_node_in_group(&"player")
	_together = _game.together
	_together.make_link = func() -> PeerLink:
		_link = Link.new()
		_link.told = _obey if guest else _note_report
		return _link
	physics_frame.connect(_report.bind(guest))
	if guest:
		_together.join("0420")
		# Until the other game has ended, however that happened.
		await _wait(20.0)
		while is_instance_valid(_link) and Time.get_ticks_msec() - _link.heard < 10000:
			await _wait(1.0)
		quit()
		return
	_car.start_again_at(Transform3D(Basis.IDENTITY, FREE))
	_together.host()
	_check("a code is shown", _together.phase == Together.Phase.WAITING and _together.code == "0420")
	var second := OS.create_process(OS.get_executable_path(),
			["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "tools/together_test.gd", "--", "guest"])
	await _test()
	await create_timer(0.5).timeout
	if OS.is_process_running(second):
		OS.kill(second)
	print("PASS together" if _good else "FAIL together")
	quit(0 if _good else 1)


func _test() -> void:
	await _until(func() -> bool: return is_instance_valid(_together.other_car), 25.0)
	if not is_instance_valid(_together.other_car):
		_check("connected", false)
		return
	await _wait(1.5)
	var other := _together.other_car
	_check("the guest came to the host's level, beside the car: %.1f m" % _gap(), _gap() > 2.5 and _gap() < 14.0)
	_check("both cars are solid", not _ghost() and _last_report.solid)
	_check("the wheels stand on the ground", other.get_node("WheelGround").wheels.all(func(w: Variant) -> bool: return w.touching))
	_check("only one player here", get_nodes_in_group(&"player").size() == 1)

	# Driving about: is the car here where it is there?
	_link.tell({"place": [FREE + Vector3(20, 0, 0), 0.0]})
	await _wait(1.0)
	_reports.clear()
	_own.clear()
	_link.tell({"press": {"accelerate": 1.0}})
	await _wait(2.5)
	_link.tell({"press": {"accelerate": 1.0, "steer_left": 0.6}})
	await _wait(2.0)
	_link.tell({"press": {"brake_reverse": 1.0}})
	await _wait(1.0)
	_link.tell({"press": {}})
	await _wait(1.0)
	var errors := _compare()
	_check("it follows: usually %.2f m off, at most %.2f m, top speed %.0f km/h" % [errors[errors.size() / 2], errors[-1], _top_speed()],
			errors[errors.size() / 2] < 0.4 and errors[-1] < 1.5 and _top_speed() > 40.0)
	_check("it left tyre marks and stayed solid", other.get_node("TireMarks")._points.size() > 0 and not _ghost())

	await _crash("into a standing car", 32.0, false)
	await _crash("head-on", 60.0, true)

	# Pushing slowly, bumper to bumper.
	await _face(9.0)
	var before := _car.global_position
	_link.tell({"press": {"accelerate": 0.5}})
	await _wait(4.0)
	_link.tell({"press": {}})
	var pushed := _car.global_position.distance_to(before)
	await _wait(1.0)
	print("  after pushing: here %.2f m/s, there %.2f m/s" % [_car.linear_velocity.length(), _last_report.velocity.length()])
	await _wait(1.0)
	_check("a car can be pushed along: %.1f m" % pushed, pushed > 2.0 and _gap() > 3.0 and _gap() < 9.0)
	_check("both agree where they are: %.2f m" % _disagreement(), _disagreement() < 0.4)

	# The other player opens the menu while driving.
	_link.tell({"place": [FREE + Vector3(30, 0, 0), 0.0], "press": {"accelerate": 1.0}})
	await _wait(2.0)
	_link.tell({"pause": true})
	await _wait(0.6)
	var stopped := other.global_position
	_car.start_again_at(Transform3D(Basis.IDENTITY, stopped + Vector3(6, 0.3, 0)))
	_press({"accelerate": 1.0})
	await _wait(1.0)
	_press({})
	_check("with the menu open it stands still (%.2f m), and this game goes on (%.1f m/s)" % [other.global_position.distance_to(stopped),
			_car.linear_velocity.length()], other.global_position.distance_to(stopped) < 0.3
			and _car.linear_velocity.length() > 3.0 and not paused)
	_link.tell({"pause": false, "press": {}})
	await _wait(1.0)
	# The host's own menu.
	_game.find_children("*", "GameMenu", true, false)[0].open()
	_link.tell({"press": {"accelerate": 1.0}})
	await _wait(1.0)
	_check("the host's menu does not stop the guest", paused and _last_report.velocity.length() > 5.0)
	_game.find_children("*", "GameMenu", true, false)[0].close()
	_link.tell({"press": {}})
	await _wait(1.0)
	_check("and is caught up with afterwards: %.2f m" % _disagreement(), _disagreement() < 0.6)

	_link.tell({"vehicle": 6, "emergency": 2, "hour": 23.0})
	await _wait(0.6)
	_check("vehicle, siren and time of day", other.selected == _last_report.vehicle and other.selected == 6
			and other.get_emergency_state() == _last_report.emergency and _game.time_of_day.hour == 23.0)

	# Nonsense from the other device.
	for data: PackedByteArray in [PackedByteArray(), PackedByteArray([1, 2, 3]), _nonsense(NAN), _nonsense(INF), _nonsense(1e30)]:
		_together._link._fast.append(data)
	for text: String in ["", "{", "[]", "{\"level\": 5, \"visit\": \"x\"}", "{\"hour\": \"nan\", \"ping\": []}", "{\"hello\": 1}"]:
		_together._listen(text)
	await _wait(0.5)
	_check("nonsense does no harm", _together.is_connected_to_other() and other.global_position.is_finite() and is_instance_valid(_together.other_car))

	# A tablet that shows something else for a while.
	_link.silent = true
	await _wait(3.6)
	_check("without news the other car vanishes", _together.other_car == null and _together.is_connected_to_other())
	_link.silent = false
	await _wait(1.0)
	_check("and comes back", is_instance_valid(_together.other_car) and not _ghost())

	_link.tell({"level": "town"})
	await _until(func() -> bool: return _together._their_level.contains("town"), 8.0)
	_check("in another level it is not here", _together.other_car == null and _together.get_their_level_name() == "Kleinstadt")
	await _wait(1.0)
	await _together.go_to_other()
	await _wait(2.5)
	_check("going there: %s, %.1f m apart" % [_game.get_level_path().get_file(), _gap()], _game.get_level_path().contains("town")
			and _gap() > 2.5 and _gap() < 20.0 and not _ghost())
	print("  " + _together.describe())
	_link.tell({"leave": true})
	await _wait(1.0)
	_check("the guest leaves", _together.phase == Together.Phase.OFF and _together.other_car == null and _together.problem != "")


## The guest drives into the host's car, or both into each other, from this distance.
func _crash(what: String, distance: float, both: bool) -> void:
	await _face(distance)
	_link.tell({"press": {"accelerate": 1.0}})
	if both:
		_press({"accelerate": 1.0})
	await _until(func() -> bool: return _gap() < 9.0, 6.0)
	var before := _car.global_position
	var own_speed: float = _last_report.velocity.length()
	var least := INF
	var top := 0.0
	var highest := 0.0
	var begin := Time.get_ticks_msec()
	while Time.get_ticks_msec() - begin < 4000:
		await physics_frame
		least = minf(least, _gap())
		if _gap() < 5.0:
			_press({})
			_link.tell({"press": {}})
		top = maxf(top, maxf(_car.linear_velocity.length(), _last_report.velocity.length()))
		highest = maxf(highest, maxf(_car.global_position.y, _last_report.place.y))
	var moved := _car.global_position.distance_to(before)
	_check("%s at %.0f km/h: closest %.1f m, host's car moved %.1f m, fastest %.0f km/h, highest %.1f m, both agree to %.2f m" % [what, own_speed * 3.6,
			least, moved, top * 3.6, highest, _disagreement()], least > 2.8 and least < 5.5 and moved > 1.0
			and top < own_speed * 1.5 + 3.0 and highest < 2.0 and _disagreement() < 0.4)


## Host's and guest's car standing so far apart, facing each other.
func _face(distance: float) -> void:
	_press({})
	_car.start_again_at(Transform3D(Basis.IDENTITY, FREE))
	_link.tell({"press": {}, "place": [FREE + Vector3(0, 0, distance), PI]})
	await _wait(1.0)


func _press(actions: Dictionary) -> void:
	for action: String in ["accelerate", "brake_reverse", "steer_left", "steer_right"]:
		if actions.has(action):
			Input.action_press(action, actions[action])
		else:
			Input.action_release(action)


## The guest does what the host's test wants.
func _obey(order: Dictionary) -> void:
	if order.has("place"):
		_car.start_again_at(Transform3D(Basis(Vector3.UP, order.place[1]), order.place[0]))
	if order.has("press"):
		_press(order.press)
	if order.has("pause"):
		paused = order.pause
	if order.has("vehicle"):
		_car.select_vehicle(order.vehicle)
		_car.set_emergency_state(order.emergency)
		_game.time_of_day.hour = order.hour
	if order.has("level"):
		_enter(order.level)
	if order.has("leave"):
		_together.leave()
		await _wait(1.5)
		quit()


func _enter(level: String) -> void:
	await _game.change_level(_game.levels.find_custom(func(path: String) -> bool: return _game._to_path(path).contains(level)))


func _report(guest: bool) -> void:
	if not is_instance_valid(_link) or not is_instance_valid(_car):
		return
	var other := _together.other_car
	var seen := other.global_position if is_instance_valid(other) else Vector3.INF
	if guest:
		_link.tell({"time": Time.get_unix_time_from_system(), "place": _car.global_position, "velocity": _car.linear_velocity, "seen": seen,
				"solid": is_instance_valid(other) and not (other.driver as RemoteDriver).ghost,
				"vehicle": _car.selected, "emergency": _car.get_emergency_state()})
	else:
		_own.append([Time.get_unix_time_from_system(), seen])


func _note_report(report: Dictionary) -> void:
	_last_report = report
	_reports.append([report.time, report.place, report.velocity])


## How far the guest's car is here from where it was there at the same moment, sorted.
func _compare() -> Array[float]:
	var errors: Array[float] = []
	var at := 0
	for entry in _own:
		while at < _reports.size() - 1 and _reports[at + 1][0] < entry[0]:
			at += 1
		if at >= _reports.size() - 1 or _reports[at][0] > entry[0]:
			continue
		var weight := inverse_lerp(_reports[at][0], _reports[at + 1][0], entry[0])
		errors.append((_reports[at][1] as Vector3).lerp(_reports[at + 1][1], weight).distance_to(entry[1]))
	errors.sort()
	return errors


func _top_speed() -> float:
	var top := 0.0
	for report in _reports:
		top = maxf(top, report[2].length() * 3.6)
	return top


func _gap() -> float:
	return _car.global_position.distance_to(_together.other_car.global_position) if is_instance_valid(_together.other_car) else INF


func _ghost() -> bool:
	return (_together.other_car.driver as RemoteDriver).ghost


## Standing cars: how differently the two sides see them.
func _disagreement() -> float:
	return maxf(_together.other_car.global_position.distance_to(_last_report.place),
			_car.global_position.distance_to(_last_report.seen))


func _nonsense(value: float) -> PackedByteArray:
	var state := _together._get_state()
	state.visit = _together._their_visit
	state.step += 100000
	state.place.origin.x = value
	return state.to_bytes()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> void:
	var begin := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - begin < seconds * 1000.0:
		await process_frame


func _check(what: String, ok: bool) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_good = _good and ok
