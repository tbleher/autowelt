extends SceneTree
## Tests the dirt on the cars: it builds up on dirt (test area), stays with its vehicle,
## is not copied to the ghost car, is washed off in the lake of the hills and comes back
## in the pigs' muddy wallow.
## Run it like the drive test.

var car: Car
var dirt: CarDirt
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	var game := current_scene as Game
	car = game.get_node("Car")
	dirt = car.get_node("CarDirt")
	car.select_vehicle(0)

	var meshes := _overlaid()
	_check("clean at the start", dirt.amount < 0.01 and meshes == 0, "%.2f, %d meshes with dirt" % [dirt.amount, meshes])

	# The test area has no terrain: all of it counts as dirt.
	await game.change_level(game.levels.size() - 1)
	car = game.get_node("Car")
	car._place_at(Transform3D(Basis(), Vector3(0, 0.5, 40)))
	await _drive_circle(30.0)
	var after_30 := dirt.amount
	_check("dirty after 30 s on dirt", after_30 > 0.2 and after_30 < 0.7 and _overlaid() > 0, "%.2f" % after_30)
	_check("in the colour of dirt", dirt.color.is_equal_approx(dirt.colors[WheelGround.Ground.DIRT]), str(dirt.color))
	await _drive_circle(90.0)
	_check("very dirty after two minutes", dirt.amount > 0.8, "%.2f" % dirt.amount)

	car.select_vehicle(2)
	await physics_frame
	_check("another vehicle is clean", dirt.amount < 0.01 and _overlaid() == 0, "%.2f" % dirt.amount)
	car.select_vehicle(0)
	await physics_frame
	_check("the first one is still dirty", dirt.amount > 0.8 and _overlaid() > 0, "%.2f" % dirt.amount)

	var ghost := GhostCar.new()
	root.add_child(ghost)
	ghost.use_model(car.get_node("Model"))
	var dirty_ghost := ghost.find_children("*", "MeshInstance3D", true, false) \
			.filter(func(m: MeshInstance3D) -> bool: return m.material_overlay != null).size()
	_check("the ghost car stays clean", dirty_ghost == 0, "%d meshes with dirt" % dirty_ghost)
	ghost.free()

	# Into the lake of the hills, from its east shore.
	await game.change_level(0)
	car = game.get_node("Car")
	car.select_vehicle(0)
	dirt.amount = 1.0
	var shore := await _find_water(0.5)
	car._place_at(Transform3D(Basis(Vector3.UP, -PI / 2), shore + Vector3.UP * 0.6))
	var time := 0.0
	while time < 20.0 and dirt.amount > 0.1:
		await physics_frame
		time += 1.0 / 60.0
		# Slowly back and forth in shallow water.
		Input.action_press("accelerate" if int(time / 3.0) % 2 == 0 else "brake_reverse", 0.4)
		Input.action_release("brake_reverse" if int(time / 3.0) % 2 == 0 else "accelerate")
	Input.action_release("accelerate")
	Input.action_release("brake_reverse")
	_check("washed in the lake", dirt.amount <= 0.1 and time > 3.0, "%.2f after %.1f s" % [dirt.amount, time])
	await create_timer(0.1).timeout
	_check("no dirt drawn when clean", dirt.amount > 0.005 or _overlaid() == 0, "")

	# Through the pigs' wallow, which is muddy: it dirties instead of washing.
	var wallow: Water = current_scene.find_children("PigWallow", "", true, false)[0]
	dirt.amount = 0.0
	car._place_at(Transform3D(Basis(Vector3.UP, PI / 2), wallow.global_position + Vector3(-12, 0.6, 0)))
	var muddy_time := 0.0
	var was_in := false
	while muddy_time < 8.0:
		await physics_frame
		muddy_time += 1.0 / 60.0
		was_in = was_in or (car.water_depth > 0.0 and car.water_muddy)
		Input.action_press("accelerate")
	Input.action_release("accelerate")
	_check("dirty after the muddy wallow", was_in and dirt.amount > 0.05 and not car.water_muddy,
			"%.2f, went in: %s, now %.1f m from its middle, %s" % [dirt.amount, was_in,
			car.global_position.distance_to(wallow.global_position), car.water_muddy])

	print("FAIL dirt" if failed else "PASS dirt")
	quit()


func _drive_circle(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame
		Input.action_press("steer_left", 0.3)
		if car.get_speed_kmh() < 30.0:
			Input.action_press("accelerate")
		else:
			Input.action_release("accelerate")
	Input.action_release("steer_left")
	Input.action_release("accelerate")


## A place east of the lake's middle where the water is less than `depth` deep.
func _find_water(depth: float) -> Vector3:
	var terrain: Node = current_scene.find_children("*", "Terrain3D", true, false)[0]
	var surface := -0.7
	for x in range(-195, -100):
		var place := Vector3(x, 0, -15)
		place.y = terrain.data.get_height(place)
		if surface - place.y < depth:
			return place
	return Vector3(-130, 0, -15)


func _overlaid() -> int:
	return car.get_node("Model").find_children("*", "MeshInstance3D", true, false) \
			.filter(func(m: MeshInstance3D) -> bool: return m.material_overlay != null).size()


func _check(what: String, good: bool, details: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, details])
