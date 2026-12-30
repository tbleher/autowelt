extends SceneTree
## Tests playing together: starts a second game as the guest and connects both through a link as bad
## as a poor Wi-Fi (together_test_link.gd). In real time, about 60 s.
##   $G --headless --path . -s tools/together_test.gd
## `-- ball` tests the shared ball instead (40 s); both can run at once.
## `-- ball same`: both players are in the same level from the start.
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
var _with_ball := "ball" in OS.get_cmdline_user_args()


func _initialize() -> void:
	_run()


func _run() -> void:
	var guest := "guest" in OS.get_cmdline_user_args()
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	_game = current_scene as Game
	await _enter("hills_world" if guest != _with_ball or _with_ball and "same" in OS.get_cmdline_user_args() else "test_world")
	_car = get_first_node_in_group(&"player")
	_together = _game.together
	_together.make_link = func() -> PeerLink:
		var link := Link.new()
		if _with_ball:
			link.port_shift = 20 if "same" in OS.get_cmdline_user_args() else 10
		if _link:  # the host waits for a third player, who never comes
			return link
		_link = link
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
	if not _with_ball:
		_car.start_again_at(Transform3D(Basis.IDENTITY, FREE))
	_together.host()
	_check("a code is shown", _together.phase == Together.Phase.WAITING and _together.code == "0420")
	var second := OS.create_process(OS.get_executable_path(),
			["--headless", "--path", ProjectSettings.globalize_path("res://"), "-s", "tools/together_test.gd", "--", "guest"] + Array(OS.get_cmdline_user_args()))
	if _with_ball:
		await _test_ball()
	else:
		await _test()
	await create_timer(0.5).timeout
	if OS.is_process_running(second):
		OS.kill(second)
	print("PASS together" if _good else "FAIL together")
	quit(0 if _good else 1)


func _test() -> void:
	await _until(func() -> bool: return is_instance_valid(_other_car()), 25.0)
	if not is_instance_valid(_other_car()):
		_check("connected", false)
		return
	await _wait(1.5)
	var other := _other_car()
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
		_link._fast.append(data)
	for text: String in ["", "{", "[]", "{\"level\": 5, \"visit\": \"x\"}", "{\"hour\": \"nan\", \"ping\": []}", "{\"hello\": %d}" % Together.PROTOCOL]:
		_together._listen(_together.partners[0], text)
	await _wait(0.5)
	_check("nonsense does no harm", _together.is_connected_to_other() and other.global_position.is_finite() and is_instance_valid(_other_car()))

	# A tablet that shows something else for a while.
	_link.silent = true
	await _wait(3.6)
	_check("without news the other car vanishes", _other_car() == null and _together.is_connected_to_other())
	_link.silent = false
	await _wait(1.0)
	_check("and comes back", is_instance_valid(_other_car()) and not _ghost())

	_link.tell({"level": "town"})
	await _until(func() -> bool: return _together.partners[0].level.contains("town"), 8.0)
	_check("in another level it is not here", _other_car() == null and _together.get_level_name(_together.partners[0]) == "Kleinstadt")
	await _wait(1.0)
	await _together.go_to(_together.partners[0])
	await _wait(2.5)
	_check("going there: %s, %.1f m apart" % [_game.get_level_path().get_file(), _gap()], _game.get_level_path().contains("town")
			and _gap() > 2.5 and _gap() < 20.0 and not _ghost())
	print("  " + _together.describe())
	_link.tell({"leave": true})
	await _wait(1.0)
	_check("the guest leaves, the code still counts", _together.phase == Together.Phase.WAITING and _together.code == "0420" and _other_car() == null and _together.problem != "")


func _test_ball() -> void:
	var ball := _ball()
	# Not where the guest's level has it, to see whose ball counts.
	ball.put_at(ball.global_position + Vector3(6, 0.5, 0), Vector3.ZERO, Vector3.ZERO)
	await _until(func() -> bool: return is_instance_valid(_other_car()), 25.0)
	if not is_instance_valid(_other_car()):
		_check("connected", false)
		return
	await _wait(2.0)
	var share := _together._ball
	_check("the guest finds the ball where the host has it: %.2f m" % _ball_error(), _ball_error() < 0.3
			and ball.global_position.distance_to(ball._home.origin) > 3.0 and share.in_charge and not _last_report.in_charge)

	# Kicked by the guest, then by the host.
	for by_guest: bool in [true, false, true]:
		_reset_ball()
		await _wait(1.0)
		_line_up(by_guest, 14.0, PI)
		_line_up(not by_guest, 25.0, 0.5 * PI)
		await _wait(1.0)
		var from := ball.global_position
		_ball_errors.clear()
		_throttle(by_guest, 1.0)
		await _until(func() -> bool: return ball.global_position.distance_to(from) > 2.0, 6.0)
		_throttle(by_guest, 0.0)
		var top := 0.0
		var begin := Time.get_ticks_msec()
		while Time.get_ticks_msec() - begin < 4000:
			await physics_frame
			top = maxf(top, ball.linear_velocity.length())
			_ball_errors.append(_ball_error())
		_ball_errors.sort()
		_check("kicked by the %s: %.0f m away, %.0f km/h, usually %.2f m off, 95 %% under %.2f m, at most %.2f m" % [
				"guest" if by_guest else "host", ball.global_position.distance_to(from), top * 3.6, _ball_errors[_ball_errors.size() / 2],
				_ball_errors[int(_ball_errors.size() * 0.95)], _ball_errors[-1]],
				top > 4.0 and _ball_errors[_ball_errors.size() / 2] < 0.7 and _ball_errors[-1] < 4.0)
		_check("the one who kicked is in charge", share.in_charge != by_guest and _last_report.in_charge == by_guest)

	# The ball between both cars.
	_reset_ball()
	await _wait(1.0)
	_line_up(true, 10.0, PI)
	_line_up(false, -10.0, 0.0)
	await _wait(1.0)
	_throttle(true, 0.6)
	_throttle(false, 0.6)
	var fastest := 0.0
	var begin := Time.get_ticks_msec()
	while Time.get_ticks_msec() - begin < 4000:
		await physics_frame
		fastest = maxf(fastest, ball.linear_velocity.length())
	_throttle(true, 0.0)
	_throttle(false, 0.0)
	await _until(func() -> bool: return ball.linear_velocity.length() < 0.3, 6.0)
	await _wait(0.5)
	_check("squeezed between both: fastest %.0f km/h, then %.2f m apart, one in charge" % [fastest * 3.6, _ball_error()],
			fastest < ball.top_speed and _ball_error() < 0.5 and share.in_charge != _last_report.in_charge)

	# The one in charge opens the menu: the ball goes on for the other.
	# The cars out of its way, as touching it changes who is in charge.
	_line_up(true, 30.0, PI)
	_line_up(false, -30.0, 0.0)
	await _wait(0.5)
	_reset_ball()
	await _wait(0.3)
	_link.tell({"kick": Vector3(0, 0, -6)})
	await _wait(0.5)
	_check("the guest took charge", not share.in_charge)
	_link.tell({"pause": true})
	await _wait(0.8)
	_check("the guest pauses, so the host takes charge", share.in_charge)
	ball.put_at(ball.global_position + Vector3(0, 1, 0), Vector3(0, 0, 8), Vector3.ZERO)
	await _wait(1.0)
	_link.tell({"pause": false})
	await _wait(1.0)
	_check("and afterwards the guest follows: %.2f m" % _ball_error(), _ball_error() < 0.7 and share.in_charge and not _last_report.in_charge)

	# Nonsense from the other device.
	for value: float in [NAN, INF, 1e30]:
		var state := BallState.new()
		state.visit = _together.partners[0].visit
		state.claim = share.claim + 5
		state.place.x = value
		_link._fast.append(state.to_bytes())
	await _wait(0.2)
	_check("nonsense does no harm", share.in_charge and ball.global_position.is_finite())

	_link.tell({"kick": Vector3(0, 0, -6)})
	await _wait(0.3)
	_link.tell({"leave": true})
	await _wait(1.0)
	_check("alone again, the ball is the host's own", _together.phase == Together.Phase.WAITING and not ball.follows)


var _ball_errors: Array[float] = []


func _ball() -> KickBall:
	return get_first_node_in_group(KickBall.GROUP)


## Between where the ball is here and there, without the time the report took, so rather too much.
func _ball_error() -> float:
	return _ball().global_position.distance_to(_last_report.ball)


## Puts a car so far from the ball, on its north-south line.
func _line_up(guest: bool, distance: float, turn: float) -> void:
	var at := _ball()._home.origin + Vector3(0, 3, distance)
	var query := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * 8.0, 1)
	var hit := _car.get_world_3d().direct_space_state.intersect_ray(query)
	at = (hit.position if hit else at) + Vector3.UP * 0.4
	if guest:
		_link.tell({"press": {}, "place": [at, turn]})
	else:
		_press({})
		_car.start_again_at(Transform3D(Basis(Vector3.UP, turn), at))


## Only the device in charge can put it back.
func _reset_ball() -> void:
	_together._ball._on_touched(_car)
	_ball().return_home()


func _throttle(guest: bool, value: float) -> void:
	var actions := {"accelerate": value} if value > 0.0 else {}
	if guest:
		_link.tell({"press": actions})
	else:
		_press(actions)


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
	if order.has("kick"):
		# As if its car had touched the ball.
		_together._ball._on_touched(_car)
		_ball().push(order.kick)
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
	var other := _other_car()
	var seen := other.global_position if is_instance_valid(other) else Vector3.INF
	if guest:
		_link.tell({"time": Time.get_unix_time_from_system(), "place": _car.global_position, "velocity": _car.linear_velocity, "seen": seen,
				"ball": _ball().global_position if _ball() else Vector3.INF, "in_charge": _together._ball != null and _together._ball.in_charge,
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
	return _car.global_position.distance_to(_other_car().global_position) if is_instance_valid(_other_car()) else INF


func _ghost() -> bool:
	return (_other_car().driver as RemoteDriver).ghost


## Standing cars: how differently the two sides see them.
func _disagreement() -> float:
	return maxf(_other_car().global_position.distance_to(_last_report.place),
			_car.global_position.distance_to(_last_report.seen))


func _nonsense(value: float) -> PackedByteArray:
	var state := _together._get_state()
	state.visit = _together.partners[0].visit
	state.step += 100000
	state.place.origin.x = value
	return state.to_bytes()


func _other_car() -> Car:
	return _together.partners[0].car if _together.partners else null


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> void:
	var begin := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - begin < seconds * 1000.0:
		await process_frame


func _check(what: String, ok: bool) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_good = _good and ok
