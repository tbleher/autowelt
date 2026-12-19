extends SceneTree
## Tests the ball in the hills: lying still, kicks, trees, animals, water, hard
## shots in all directions and coming back. Run it like the drive test.

var ball: KickBall
var car: Car
var terrain: Terrain3D
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	ball = get_first_node_in_group("ball")
	car = get_first_node_in_group("player")
	terrain = root.find_children("*", "Terrain3D", true, false)[0]
	var home := ball.global_position

	await _wait(8.0)
	_check("lies still", ball.global_position.distance_to(home) < 0.3, "moved %.2f m" % ball.global_position.distance_to(home))

	for speed: float in [3.0, 8.0, 16.0, 30.0]:
		ball.return_home()
		car._place_at(Transform3D(Basis(Vector3.UP, PI), home + Vector3(0, -0.5, 3.5 + speed * 0.3)))
		await _wait(0.5)
		car.linear_velocity = Vector3(0, 0, -speed)
		var top := 0.0
		var height := 0.0
		for i in 60 * 12:
			await physics_frame
			top = maxf(top, minf(ball.linear_velocity.length(), ball.top_speed))
			height = maxf(height, ball.global_position.y - _height(ball.global_position) - 1.0)
			if i == 100:
				Input.action_press("handbrake")
		Input.action_release("handbrake")
		_check("kick at %d km/h" % (speed * 3.6), top > speed * 0.8, "ball %.0f km/h, %.1f m high, %.0f m away, car then upright %.2f" % [
				top * 3.6, height, ball.global_position.distance_to(home), car.global_basis.y.y])

	# Trees: at the trunk, and high into the crown.
	car._place_at(Transform3D(Basis(), Vector3(0, 0.5, 0)))
	for kind in ["pine", "leafy_tree"]:
		var tree: Node3D
		for node in root.find_children("*", "StaticBody3D", true, false):
			if node.scene_file_path.ends_with(kind + ".tscn"):
				tree = node
				break
		for aim: float in [1.2, 4.0]:
			var at := tree.global_position + Vector3.UP * aim
			_shoot(at + Vector3(6, 0, 0), Vector3(-15, 1, 0))
			await _wait(0.8)
			_check("%s at %.1f m" % [kind, aim], ball.global_position.x > tree.global_position.x, "ball goes %.1f m/s" % ball.linear_velocity.x)

	for animal_name in ["Cows", "Foxes", "Does"]:
		var herd: AnimalHerd = root.find_children(animal_name, "", true, false)[0]
		var animal: Animal = herd.get_members()[0]
		_shoot(animal.global_position + Vector3(4, 1.2, 0), Vector3(-14, 0, 0))
		var thrown := false
		for i in 90:
			await physics_frame
			thrown = thrown or animal.state == Animal.State.THROWN
		var going := ball.linear_velocity.x
		await _wait(4.0)
		_check("hits " + animal_name, thrown and animal.state != Animal.State.THROWN, "ball then %.1f m/s, animal %s, %.2f m above ground" % [
				going, Animal.State.keys()[animal.state], animal.global_position.y - _height(animal.global_position)])

	# Shy animals run away from a ball that rolls towards them.
	var stag: Animal = (root.find_children("Alpacas", "", true, false)[0] as AnimalHerd).get_members()[0]
	car._place_at(Transform3D(Basis(), stag.global_position + Vector3(0, 1, 80)))
	await _wait(1.0)
	_shoot(stag.global_position + Vector3(16, 1, 0), Vector3(-9, 0, 0))
	var fled := false
	for i in 120:
		await physics_frame
		fled = fled or stag.state == Animal.State.FLEE
	_check("alpaca flees from the ball", fled, "")
	car._place_at(Transform3D(Basis(), Vector3(0, 0.5, 0)))

	_shoot(Vector3(-195, 6, -15), Vector3.ZERO)
	await _wait(6.0)
	var afloat := ball.global_position.y + 0.7
	var time := 6.0
	while time < 200.0 and _height(ball.global_position) < -1.6 - 0.4:
		await _wait(1.0)
		time += 1.0
	_check("floats to the shore", absf(afloat) < 0.8 and time < 200.0, "middle %.2f m above the water, %d s" % [afloat, time])

	var lowest := INF
	var slowest := 0
	seed(3)
	for i in 40:
		var place := Vector3(randf_range(-380, 380), 0, randf_range(-380, 360))
		_shoot(place + Vector3.UP * (_height(place) + 2.0), Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * 36.0 + Vector3.UP * randf_range(-10, 10))
		for k in 60 * 12:
			await physics_frame
			var ground := _height(ball.global_position)
			if not is_nan(ground):
				lowest = minf(lowest, ball.global_position.y - ground)
		if ball.linear_velocity.length() > 2.0:
			slowest += 1
	_check("40 hard shots", lowest > 0.0, "lowest middle %.2f m above the ground, %d still rolling after 12 s" % [lowest, slowest])

	_shoot(Vector3(150, _height(Vector3(150, 0, 220)) + 1.5, 220), Vector3.ZERO)
	await _wait(ball.return_time + 40.0)
	_check("comes back", ball.global_position.distance_to(home) < 1.0, "%s" % ball.global_position)
	print("FAIL ball" if failed else "PASS ball")
	quit()


func _shoot(from: Vector3, velocity: Vector3) -> void:
	ball.return_home()
	ball.global_position = from
	ball.linear_velocity = velocity
	ball.reset_physics_interpolation()


func _height(at: Vector3) -> float:
	var data := terrain.data
	var corner := Vector3(floorf(at.x), 0, floorf(at.z))
	var part := Vector2(at.x - corner.x, at.z - corner.z)
	var near := lerpf(data.get_height(corner), data.get_height(corner + Vector3(1, 0, 0)), part.x)
	var far := lerpf(data.get_height(corner + Vector3(0, 0, 1)), data.get_height(corner + Vector3(1, 0, 1)), part.x)
	return lerpf(near, far, part.y)


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		await physics_frame


func _check(what: String, good: bool, details: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, details])
