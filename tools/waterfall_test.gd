extends SceneTree
## Tests the waterfalls in the hills and the test area: every vehicle drives behind the
## water from one end of the bay to the other and stays dirty, a dirty car drives through
## the water from the pool and comes out much cleaner, and one standing in it is washed.
##   $G --headless --fixed-fps 60 --path . -s tools/waterfall_test.gd

var car: Car
var dirt: CarDirt
var fall: Waterfall
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	var game := current_scene as Game
	for level: int in [0, game.levels.size() - 1]:
		if game.get_level_index() != level:
			await game.change_level(level)
		car = game.get_node("Car")
		dirt = car.get_node("CarDirt")
		fall = current_scene.find_children("*", "Waterfall", true, false)[0]
		print("-- ", game.get_level_name(level))
		_check("no shower far away", fall.shower(fall.global_position + Vector3(0, 1, 60)) == 0.0, "")

		for vehicle in car.vehicles.size():
			car.select_vehicle(vehicle)
			dirt.amount = 1.0
			# Through the room behind the water, from one side of the fall to the other.
			var side := fall.fall_width / 2.0 + 2.5
			await _start(Vector3(-side, 0, 2.5), PI / 2.0)
			var reached := await _drive_to(Vector3(side, 0, 2.5), 12.0, 20.0)
			_check("%s drives behind the water" % car.spec.display_name, reached and dirt.amount > 0.95,
					"%s, dirt %.2f" % [_where(), dirt.amount])

		car.select_vehicle(0)
		dirt.amount = 1.0
		# From the pool through the water into the room behind it.
		await _start(Vector3(0, 0, fall.landing() + 6.0), PI)
		var through := await _drive_to(Vector3(0, 0, 2.0), 10.0, 20.0)
		_check("drives through the water", through and dirt.amount < 0.4, "%s, dirt %.2f" % [_where(), dirt.amount])

		dirt.amount = 1.0
		await _start(Vector3(0, 0, fall.landing() - 0.3), PI / 2.0)
		for i in 150:
			await physics_frame
		_check("washed standing under it", dirt.amount < 0.05, "dirt %.2f after 2.5 s, shower %.2f"
				% [dirt.amount, fall.shower(car.global_position)])

	print("FAIL waterfall" if failed else "PASS waterfall")
	quit()


## Puts the car at this place of the bay (in the waterfall's space), turned by `turn`.
func _start(at: Vector3, turn: float) -> void:
	var place := fall.global_transform * at
	place.y += 0.6
	var terrain := current_scene.find_children("*", "Terrain3D", true, false)
	if not terrain.is_empty():
		place.y = maxf(place.y, terrain[0].data.get_height(place) + 0.6)
	car._place_at(Transform3D(fall.global_basis * Basis(Vector3.UP, turn), place))
	for i in 30:
		await physics_frame


func _drive_to(at: Vector3, speed_kmh: float, seconds: float) -> bool:
	var target := fall.global_transform * at
	var reached := false
	for i in int(seconds * 60.0):
		await physics_frame
		var ahead := car.to_local(target)
		ahead.y = 0.0
		if ahead.length() < 2.0:
			reached = true
			break
		var turn := atan2(ahead.x, ahead.z)
		Input.action_press("steer_left" if turn > 0.0 else "steer_right", clampf(absf(turn) * 2.0, 0.0, 1.0))
		Input.action_release("steer_right" if turn > 0.0 else "steer_left")
		if car.get_speed_kmh() < speed_kmh:
			Input.action_press("accelerate", 0.7)
		else:
			Input.action_release("accelerate")
	for action: String in ["accelerate", "steer_left", "steer_right"]:
		Input.action_release(action)
	return reached


func _where() -> String:
	var at := fall.to_local(car.global_position)
	return "at x %.1f z %.1f" % [at.x, at.z]


func _check(what: String, good: bool, details: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, details])
