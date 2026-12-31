extends SceneTree
## Tests the winged horse on its meadow in the south-west of the Dino-Savanne: a car gets there from the track, it stays
## while a car comes slowly, gallops along with a fast one, takes off, circles above the car and lands again; it is
## gone at night. Run it like the drive test. "way", "slow", "along" or "flee" tests only that.
## With "pictures=<folder>" (needs a GPU, without --headless) it only saves what the horse looks like.

const WAY: Array[Vector2] = [Vector2(-275, 194), Vector2(-286, 225), Vector2(-292, 260), Vector2(-292, 300), Vector2(-286, 340),
	Vector2(-275, 370), Vector2(-250, 390)]

var car: Car
var game: Game
var horse: FlyingAnimal
var herd: AnimalHerd
var terrain: Terrain3D
var pictures := ""
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	var parts := OS.get_cmdline_user_args()
	for arg in parts:
		if arg.begins_with("pictures="):
			pictures = arg.get_slice("=", 1)
	seed(5)
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	game = current_scene
	await game.change_level(6)
	car = get_first_node_in_group("player")
	terrain = game.find_children("*", "Terrain3D", true, false)[0]
	herd = game.find_child("WingedHorse", true, false)
	horse = herd.get_members()[0]
	await _wait(0.5)
	if pictures:
		await _take_pictures()
		quit()
		return
	if parts.is_empty() or "way" in parts:
		await _test_way()
	if parts.is_empty() or "slow" in parts:
		await _test_slow()
	if parts.is_empty() or "along" in parts:
		await _test_along()
	if parts.is_empty() or "flee" in parts:
		await _test_flee()
	print("FAIL winged horse" if failed else "PASS winged horse")
	quit(1 if failed else 0)


func _test_way() -> void:
	_put(Vector3(WAY[0].x, 0, WAY[0].y), Vector3(WAY[1].x, 0, WAY[1].y))
	var next := 1
	var time := 0.0
	while next < WAY.size() and time < 60.0:
		await physics_frame
		time += 1.0 / 60.0
		var side := car.to_local(Vector3(WAY[next].x, car.global_position.y, WAY[next].y))
		if Vector2(side.x, side.z).length() < 6.0:
			next += 1
		Input.action_press("steer_left" if side.x > 0.0 else "steer_right", clampf(absf(side.x) / 6.0, 0.0, 1.0))
		Input.action_release("steer_right" if side.x > 0.0 else "steer_left")
		Input.action_press("accelerate", 0.7 if car.linear_velocity.length() < 10.0 else 0.0)
	for action: String in ["accelerate", "steer_left", "steer_right"]:
		Input.action_release(action)
	_check("a car gets there from the track", next == WAY.size(), "place %d of %d after %.0f s" % [next, WAY.size(), time])


func _test_slow() -> void:
	_put(horse.global_position + Vector3(0, 0, -30), horse.global_position)
	var states := {}
	for i in 60 * 12:
		var way := horse.global_position - car.global_position
		car.linear_velocity = Vector3(way.x, 0, way.z).normalized() * (3.0 if way.length() > 7.0 else 0.0) + Vector3.UP * car.linear_velocity.y
		await physics_frame
		states[horse.state] = true
	_check("it stays while a car comes slowly", not states.has(Animal.State.FLY) and not states.has(Animal.State.CHASE) and not states.has(Animal.State.FLEE)
			and car.global_position.distance_to(horse.global_position) < 10.0, str(states.keys().map(func(s: int) -> String: return Animal.State.keys()[s])))


## Drives past it, on and on in a wide circle.
func _test_along() -> void:
	for speed: float in [8.0, 12.0]:
		_put(horse.global_position + Vector3(6, 0, -22), horse.global_position + Vector3(6, 0, 0))
		var chased := 0.0
		var beside := INF
		var off := -1.0
		var highest := 0.0
		var from_car: Array[float] = []
		var jump := 0.0
		var before := horse.global_position
		for i in 60 * 24:
			var turn := car.global_position - herd.global_position
			var to_side := clampf((Vector2(turn.x, turn.z).length() - 25.0) / 25.0, 0.0, 1.0)
			var ahead := car.global_basis.z.slerp(Vector3(-turn.z, 0, turn.x).normalized().lerp(-turn.normalized(), to_side * 0.7).normalized(), 0.02)
			car.global_basis = Basis.looking_at(Vector3(ahead.x, 0, ahead.z).normalized(), Vector3.UP, true)
			car.linear_velocity = car.global_basis.z * speed + Vector3.UP * minf(car.linear_velocity.y, 1.0)
			await physics_frame
			jump = maxf(jump, before.distance_to(horse.global_position) * 60.0)
			before = horse.global_position
			if horse.state == Animal.State.CHASE:
				chased += 1.0 / 60.0
				beside = minf(beside, horse.global_position.distance_to(car.global_position))
			elif horse.state == Animal.State.FLY:
				if off < 0.0:
					off = i / 60.0
				if i > off * 60.0 + 60 * 8:
					highest = maxf(highest, _height())
					from_car.append(horse._flat(horse.global_position - car.global_position).length())
		from_car.sort()
		_check("%d km/h: it gallops along, then takes off" % roundi(speed * 3.6), chased > 2.0 and beside < 7.0 and off > 0.0,
				"%.1f s beside, %.1f m away, off after %.1f s" % [chased, beside, off])
		_check("and circles above the car", highest > 9.0 and from_car and from_car[from_car.size() / 2] < 55.0 and jump < 60.0 and horse.state == Animal.State.FLY,
				"%.0f m high, usually %.0f m away, fastest %.0f m/s" % [highest, from_car[from_car.size() / 2] if from_car else INF, jump])
		await _test_landing()


func _test_landing() -> void:
	_put(herd.global_position + Vector3(0, 0, -100), herd.global_position)
	car.freeze = true
	var time := 0.0
	var speed := 0.0
	while time < 90.0 and horse.state == Animal.State.FLY:
		speed = horse._speed
		await physics_frame
		time += 1.0 / 60.0
	_check("it lands running once the car is gone", time < 90.0 and speed > 3.0 and _height() < 0.5, "after %.0f s with %.1f m/s" % [time, speed])
	await _wait(5.0)
	_check("and stands on its meadow", horse.state != Animal.State.FLY and _height() < 0.2 and horse._flat(horse.global_position - horse.home).length() < 35.0
			and horse._speed < 2.0, "%.0f m from its middle" % horse._flat(horse.global_position - horse.home).length())
	car.freeze = false
	horse._cooldown = 0.0


func _test_flee() -> void:
	_put(horse.global_position + Vector3(0, 0, -40), horse.global_position)
	var off := false
	var thrown := false
	for i in 60 * 8:
		if i < 60 * 3:
			car.linear_velocity = car.global_basis.z * 18.0 + Vector3.UP * minf(car.linear_velocity.y, 1.0)
		await physics_frame
		off = off or horse.state == Animal.State.FLY
		thrown = thrown or horse.state == Animal.State.THROWN
	_check("it escapes a car that comes straight at it at 65 km/h by flying", off and not thrown, "")
	await _test_landing()
	game.time_of_day.hour = 23.0
	await _wait(1.0)
	var gone := herd.get_members().is_empty()
	game.time_of_day.hour = 12.0
	await _wait(1.0)
	_check("it is gone at night and back by day", gone and herd.get_members().size() == 1, "")


func _take_pictures() -> void:
	_put(horse.global_position + Vector3(-14, 0, 6), horse.global_position)
	car.freeze = true
	await _wait(1.0)
	horse.set_physics_process(false)
	for what: String in ["Idle", "Eating", "Walk", "Gallop", "Fly", "Glide"]:
		horse._player.play(what)
		horse._player.seek(0.3, true)
		await _picture(what, Vector3(3.6, 1.6, 3.6))
	for time: float in [0.0, 0.45]:
		horse._player.play("Fly")
		horse._player.seek(time, true)
		await _picture("front_%.2f" % time, Vector3(1.0, 1.0, 7.5))
	horse._player.play("Idle")
	horse._player.seek(0.0, true)
	await _picture("meadow", Vector3(-16, 6, 26))
	horse.set_physics_process(true)


func _picture(what: String, from: Vector3) -> void:
	var usual := root.get_camera_3d()
	var camera := Camera3D.new()
	current_scene.add_child(camera)
	camera.look_at_from_position(horse.global_position + horse.global_basis.orthonormalized() * from, horse.global_position + Vector3.UP * 1.2)
	camera.fov = 50.0
	camera.make_current()
	paused = true
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/horse_%s.png" % [pictures, what])
	paused = false
	usual.make_current()
	camera.queue_free()


func _height() -> float:
	return horse.global_position.y - horse._find_ground(horse.global_position).height


func _put(place: Vector3, look_at: Vector3) -> void:
	place.y = terrain.data.get_height(place) + 0.6
	car.start_again_at(Transform3D(Basis.looking_at(((look_at - place) * Vector3(1, 0, 1)).normalized(), Vector3.UP, true), place))


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		await physics_frame


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, detail])
