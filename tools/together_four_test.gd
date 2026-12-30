extends SceneTree
## Tests playing together with four: starts three more games, each connected to every other one through
## links as bad as a poor Wi-Fi (together_test_link.gd). In real time, about 60 s.
##   $G --headless --path . -s tools/together_four_test.gd
## The guests do what the host's test tells them, and report what they see.

const Link := preload("res://tools/together_test_link.gd")
const FREE := Vector3(0, 0, 25)

var _good := true
var _game: Game
var _car: Car
var _together: Together
## The host's connections to the guests, in their order.
var _links: Array[Link] = []
## Each guest's last report.
var _reports: Array[Dictionary] = [{}, {}, {}, {}]


func _initialize() -> void:
	_run()


func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	var guest := int(arguments[0]) if arguments else 0
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	_game = current_scene as Game
	await _enter("hills_world")
	_car = get_first_node_in_group(&"player")
	_together = _game.together
	Link.next_code = 420 + guest * 10
	_together.make_link = func() -> PeerLink:
		var link := Link.new()
		link.port_shift = 100
		if guest == 0:
			link.told = _note.bind(_links.size())
		elif _links.is_empty():
			link.told = _obey
		else:
			link.told = func(_message: Dictionary) -> void: pass
		_links.append(link)
		return link
	if guest:
		physics_frame.connect(_report)
		_together.join("%04d" % int(arguments[1]))
		await _wait(20.0)
		# Until the test has ended, however that happened.
		while is_instance_valid(_links[0]) and Time.get_ticks_msec() - _links[0].heard < 8000:
			await _wait(1.0)
		quit()
		return
	var games: Array[int] = []
	await _test(games)
	for game in games:
		if OS.is_process_running(game):
			OS.kill(game)
	print("PASS together four" if _good else "FAIL together four")
	quit(0 if _good else 1)


func _test(games: Array[int]) -> void:
	var ball := _ball()
	ball.put_at(ball.global_position + Vector3(6, 0.5, 0), Vector3.ZERO, Vector3.ZERO)
	_together.host()
	for guest in [1, 2, 3]:
		_check("the code is still the same", _together.code == "0420")
		games.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
				"-s", "tools/together_four_test.gd", "--", str(guest), _together._link.real_code]))
		await _until(func() -> bool: return _all_met(guest), 25.0)
		_check("guest %d is connected to all" % guest, _all_met(guest))
	if not _good:
		for i in [1, 2, 3]:
			print("  ", i, " ", _reports[i])
		return
	await _wait(1.5)
	_check("numbers %s" % str(_guests("number")), _guests("number") == [1, 2, 3])
	_check("no fifth player", _together.code == "" and not _together.is_inviting() and not _together.can_invite() and not _reports[1].can_invite)
	_check("three colours: %s" % str(_guests("colours")), _together.partners.map(func(p: Partner) -> int: return p.slot) == [0, 1, 2]
			and _guests("colours").all(func(slots: Array) -> bool: return slots.size() == 3 and slots.all(func(s: int) -> bool: return slots.count(s) == 1)))
	_check("the ball is where the host has it: %.2f m" % _ball_error(), _ball_error() < 0.3
			and ball.global_position.distance_to(ball._home.origin) > 3.0 and _count_in_charge() == 1)
	_check("all agree where the cars are: %.2f m" % _disagreement(), _disagreement() < 0.4)
	_check("the cars stand apart: %.1f m" % _least_gap(), _least_gap() > 2.5)

	# Everybody drives at once.
	for guest in 4:
		_place(guest, _spot(guest * 7.0 - 10.0, 0.0), 0.0)
	await _wait(1.0)
	for guest in 4:
		_throttle(guest, 1.0)
	var errors: Array[float] = []
	var begin := Time.get_ticks_msec()
	while Time.get_ticks_msec() - begin < 3000:
		await physics_frame
		errors.append(_disagreement())
	for guest in 4:
		_throttle(guest, 0.0)
	errors.sort()
	# The reports are a few ms old, so this is rather too much.
	_check("all drive at once: the worst car usually %.2f m off, at most %.2f m" % [errors[errors.size() / 2], errors[-1]],
			errors[errors.size() / 2] < 1.2 and errors[-1] < 3.0)

	# Two guests crash; the host and the third only watch.
	_place(0, _spot(-20.0, 0.0), 0.0)
	_place(3, _spot(20.0, 0.0), 0.0)
	_place(1, _spot(0.0, -16.0), 0.0)
	_place(2, _spot(0.0, 10.0), PI)
	await _wait(1.0)
	_throttle(1, 1.0)
	var stood: Vector3 = _reports[2].place
	await _until(func() -> bool: return _reports[1].place.distance_to(_reports[2].place) < 5.5, 6.0)
	_throttle(1, 0.0)
	var least := INF
	begin = Time.get_ticks_msec()
	while Time.get_ticks_msec() - begin < 3500:
		await physics_frame
		least = minf(least, _reports[1].place.distance_to(_reports[2].place))
	await _until(func() -> bool: return _reports[1].speed + _reports[2].speed < 0.3, 4.0)
	await _wait(0.5)
	_check("two guests crash: closest %.1f m, the hit one moved %.1f m, all four agree to %.2f m" % [least, stood.distance_to(_reports[2].place), _disagreement()],
			least > 2.8 and least < 5.5 and stood.distance_to(_reports[2].place) > 1.0 and _disagreement() < 0.5)

	# The ball, kicked by each in turn, then by all at once.
	for guest in [3, 1, 0, 2]:
		_reset_ball()
		await _wait(0.4)
		_kick(guest, Vector3(0, 0, -8))
		await _wait(0.4)
		var chief := _get_chief()
		await _wait(1.0)
		_check("ball kicked by %d: %d in charge, moved %.0f m, %.2f m off" % [guest, chief, ball.global_position.distance_to(ball._home.origin), _ball_error()],
				chief == guest and _ball_error() < 1.0 and ball.global_position.distance_to(ball._home.origin) > 3.0)
	_reset_ball()
	await _wait(0.4)
	for guest in 4:
		_kick(guest, Vector3(guest * 3.0 - 4.5, 0, -5))
	await _wait(1.5)
	_check("all kick at once: %d in charge, %.2f m off" % [_get_chief(), _ball_error()], _count_in_charge() == 1 and _ball_error() < 1.0)
	_kick(2, Vector3(0, 0, 4))
	await _wait(0.4)
	_links[1].tell({"pause": true})
	await _wait(1.2)
	_check("the one in charge pauses: now %d" % _get_chief(), _get_chief() in [0, 1, 3] and _count_in_charge() == 1)
	_links[1].tell({"pause": false})
	await _wait(0.8)
	_check("and follows afterwards: %.2f m" % _ball_error(), _ball_error() < 0.7 and _count_in_charge() == 1)

	# Going to a certain player in another level.
	_links[2].tell({"level": "town"})
	await _until(func() -> bool: return _together.partners[2].level.contains("town"), 8.0)
	_check("one in another level: here %d cars" % _count_cars(), _count_cars() == 2)
	await _wait(1.0)
	_links[2].tell({"go_to": 2})
	await _until(func() -> bool: return _count_cars() == 3 and _reports[3].cars.size() == 3, 8.0)
	await _wait(1.0)
	_check("it comes back to a guest: %.1f m beside" % _reports[3].place.distance_to(_reports[2].place),
			_count_cars() == 3 and _reports[3].place.distance_to(_reports[2].place) < 14.0)
	print("  " + _together.describe())

	# One leaves, another takes the free place; its first connection to guest 1 fails.
	_links[1].tell({"leave": true})
	await _until(func() -> bool: return _together.partners.size() == 2 and _reports[1].partners == 2 and _reports[3].partners == 2, 5.0)
	_check("one leaves, three go on: %d %d %d" % [_together.partners.size(), _reports[1].partners, _reports[3].partners],
			_together.partners.size() == 2 and _reports[1].partners == 2 and _reports[3].partners == 2 and _together.can_invite())
	_check("the others keep their numbers: %s" % str(_together.partners.map(func(p: Partner) -> int: return p.number)),
			_together.partners.map(func(p: Partner) -> int: return p.number) == [1, 3])
	_links[0].tell({"fail_next": true})
	await _wait(0.2)
	_reports[2] = {}
	_together.host()
	var late := _links.size() - 1
	_links[late].told = _note.bind(1)
	games.append(OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"-s", "tools/together_four_test.gd", "--", "4", _together.code]))
	await _until(func() -> bool: return _together.partners.size() == 3 and _reports[2].get("partners") == 3, 25.0)
	_check("a new one takes the place, at the second try: %s, %d partners" % [str(_reports[2].get("number")), _reports[2].get("partners", 0)],
			_reports[2].get("number") == 4 and _reports[2].get("partners") == 3
			and _together.partners.map(func(p: Partner) -> int: return p.slot) == [0, 2, 1])
	await _wait(1.0)
	_check("and all are seen: %.2f m" % _disagreement(), _count_cars() == 3 and _disagreement() < 0.5)

	# The host leaves: the others go on, and the next one can invite. The test's messages still pass.
	_together.leave()
	_reports[1] = {}
	await _until(func() -> bool: return _reports[1].get("partners") == 2 and _reports[2].partners == 2 and _reports[3].partners == 2, 5.0)
	_check("the host leaves, the others go on: %s" % str(_guests("partners")), _guests("partners") == [2, 2, 2])
	await _wait(0.2)
	_check("the next one can invite: %s" % str(_guests("can_invite")), _guests("can_invite") == [true, false, false])
	_check("alone again", _together.phase == Together.Phase.OFF and _count_cars() == 0 and not ball.follows)


## Whether the host and so many guests all have each other's cars.
func _all_met(guests: int) -> bool:
	for i in range(1, guests + 1):
		if _reports[i].get("cars", {}).size() != guests:
			return false
	return _count_cars() == guests


func _guests(what: String) -> Array:
	return [_reports[1].get(what), _reports[2].get(what), _reports[3].get(what)]


func _count_cars() -> int:
	return _get_cars().size()


## Places of the other cars on this device, by player number.
func _get_cars() -> Dictionary:
	var cars := {}
	for partner in _together.partners:
		if is_instance_valid(partner.car):
			cars[partner.number] = partner.car.global_position
	return cars


## The largest difference between where a car is and where another device sees it.
func _disagreement() -> float:
	var most := 0.0
	var real := [_car.global_position, _reports[1].place, _reports[2].place, _reports[3].place]
	for i in 4:
		var seen: Dictionary = _reports[i].cars if i else _get_cars()
		for number: int in seen:
			most = maxf(most, (seen[number] as Vector3).distance_to(real[2 if number == 4 else number]))
	return most


func _least_gap() -> float:
	var places := [_car.global_position, _reports[1].place, _reports[2].place, _reports[3].place]
	var least := INF
	for i in 4:
		for j in i:
			least = minf(least, (places[i] as Vector3).distance_to(places[j]))
	return least


func _ball() -> KickBall:
	return get_first_node_in_group(KickBall.GROUP)


func _ball_error() -> float:
	var most := 0.0
	for i in [1, 2, 3]:
		most = maxf(most, _ball().global_position.distance_to(_reports[i].ball))
	return most


func _get_chief() -> int:
	return 0 if _together._ball.in_charge else _guests("in_charge").find(true) + 1


func _count_in_charge() -> int:
	return int(_together._ball.in_charge) + _guests("in_charge").count(true)


func _reset_ball() -> void:
	_together._ball._on_touched(_car)
	_ball().return_home()


func _kick(guest: int, speed: Vector3) -> void:
	if guest:
		_links[guest - 1].tell({"kick": speed})
	else:
		_obey({"kick": speed})


## Flat ground beside the ball's valley.
func _spot(x: float, z: float) -> Vector3:
	var at := _ball()._home.origin + FREE + Vector3(x, 20, z)
	var hit := _car.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * 60.0, 1))
	return (hit.position if hit else at) + Vector3.UP * 0.4


func _place(guest: int, at: Vector3, turn: float) -> void:
	if guest:
		_links[guest - 1].tell({"place": [at, turn]})
	else:
		_obey({"place": [at, turn]})


func _throttle(guest: int, value: float) -> void:
	if guest:
		_links[guest - 1].tell({"throttle": value})
	else:
		_obey({"throttle": value})


func _obey(order: Dictionary) -> void:
	if order.has("place"):
		_car.start_again_at(Transform3D(Basis(Vector3.UP, order.place[1]), order.place[0]))
	if order.has("throttle"):
		Input.action_press("accelerate", order.throttle)
		if order.throttle == 0.0:
			Input.action_release("accelerate")
	if order.has("kick"):
		# As if its car had touched the ball.
		_together._ball._on_touched(_car)
		_ball().push(order.kick)
	if order.has("pause"):
		paused = order.pause
	if order.has("level"):
		_enter(order.level)
	if order.has("go_to"):
		_together.go_to(_together.get_partner(order.go_to))
	if order.has("fail_next"):
		_together.make_link = _make_failing_once(_together.make_link)
	if order.has("leave"):
		_together.leave()
		await _wait(1.5)
		quit()


## The next connection ends before it is open.
func _make_failing_once(make: Callable) -> Callable:
	return func() -> PeerLink:
		var link: Link = make.call()
		link.code_ready.connect(func(_code: String) -> void:
			link.set_process(false)
			link.closed.emit("test"), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		_together.make_link = make
		return link


func _enter(level: String) -> void:
	await _game.change_level(_game.levels.find_custom(func(path: String) -> bool: return _game._to_path(path).contains(level)))


func _report() -> void:
	if _links.is_empty() or not is_instance_valid(_links[0]) or not is_instance_valid(_car) or not _links[0]._connected:
		return
	_links[0].tell({"number": _together.number, "place": _car.global_position, "speed": _car.linear_velocity.length(), "cars": _get_cars(),
			"partners": _together.partners.size(), "colours": _together.partners.map(func(p: Partner) -> int: return p.slot),
			"can_invite": _together.can_invite(), "ball": _ball().global_position if _ball() else Vector3.INF,
			"in_charge": _together._ball != null and _together._ball.in_charge})


func _note(report: Dictionary, index: int) -> void:
	_reports[index + 1] = report


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> void:
	var begin := Time.get_ticks_msec()
	while not done.call() and Time.get_ticks_msec() - begin < seconds * 1000.0:
		await process_frame


func _check(what: String, ok: bool) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	_good = _good and ok
