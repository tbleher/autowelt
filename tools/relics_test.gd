extends SceneTree
## Tests the relics of the Dino-Savanne: every vehicle drives through the ribcage both ways, the skull, the
## nest and the geysers are solid, and the geysers erupt. Run it like the drive test.

const LEVEL := 6

var car: Car
var game: Game
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	seed(4)
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	game = current_scene
	await game.change_level(LEVEL)
	car = get_first_node_in_group("player")
	for herd: Node in game.find_children("*", "AnimalHerd", true, false):
		herd.queue_free()
	await _wait(0.5)
	var ribs := _find("Ribcage")
	for number in car.vehicles.size():
		car.select_vehicle(number)
		for side: float in [1.0, -1.0]:
			var way := ribs.global_basis.z.normalized() * side
			var reached := await _drive(ribs.global_position, way, 16.0, 8.0)
			_check("vehicle %d through the ribcage" % (number + 1), reached > 10.0, "%.1f m past its middle" % reached)
	car.select_vehicle(0)
	for relic: String in ["Skull", "Nest", "Geyser1"]:
		var node := _find(relic)
		var reached := await _drive(node.global_position, node.global_basis.x.normalized(), 14.0, 6.0)
		_check("%s is solid" % relic, reached < 3.0, "%.1f m past its middle" % reached)
	await _test_washing()
	var geyser := _find("Geyser1") as Geyser
	geyser.erupt()
	await _wait(1.0)
	_check("the geyser erupts", geyser._water.emitting and geyser._steam.emitting, "")
	await _wait(geyser.duration)
	_check("the geyser stops", not geyser._water.emitting, "")
	print("FAIL relics" if failed else "PASS relics")
	quit(1 if failed else 0)


## Every geyser washes a car that stopped against its cone, but only while it erupts, and none further away.
func _test_washing() -> void:
	var dirt := car.find_children("*", "CarDirt", true, false)[0] as CarDirt
	for number in [1, 2, 3]:
		var geyser := _find("Geyser%d" % number) as Geyser
		# No eruption by chance meanwhile.
		for other: Geyser in game.find_children("*", "Geyser", true, false):
			other._next = 1000.0
			other._left = minf(other._left, 0.01)
		await _drive(geyser.global_position, geyser.global_basis.x.normalized(), 14.0, 6.0)
		var away := car.global_position.distance_to(geyser.global_position)
		car.linear_velocity = Vector3.ZERO
		dirt.amount = 1.0
		await _wait(2.0)
		_check("geyser %d at rest washes nothing" % number, dirt.amount > 0.99, "%.2f" % dirt.amount)
		geyser.erupt()
		await _wait(geyser.duration + 0.5)
		_check("geyser %d washes a bit" % number, dirt.amount > 0.3 and dirt.amount < 0.75,
				"dirt %.2f, car %.1f m away" % [dirt.amount, away])
		geyser._left = 1.0
		var far := geyser.global_position + Vector3(geyser.wash_radius + 2.5, 0, 0)
		_check("geyser %d leaves far cars alone" % number, geyser.shower(far) == 0.0, "")
		geyser._left = 0.01


## Drives past the middle of something at 8 m/s; returns how far beyond it the car got.
func _drive(middle: Vector3, way: Vector3, run_up: float, speed: float) -> float:
	var terrain: Terrain3D = game.find_children("*", "Terrain3D", true, false)[0]
	var place := middle - way * run_up
	place.y = terrain.data.get_height(place) + 0.8
	car.global_transform = Transform3D(Basis.looking_at(way, Vector3.UP, true), place)
	car.angular_velocity = Vector3.ZERO
	car.linear_velocity = way * speed
	Input.action_press("accelerate", 0.6)
	var furthest := -INF
	for i in 60 * 5:
		await physics_frame
		furthest = maxf(furthest, (car.global_position - middle).dot(way))
		if furthest > 10.0:
			break
	Input.action_release("accelerate")
	return furthest


func _find(node_name: String) -> Node3D:
	return game.find_child(node_name, true, false)


func _wait(time: float) -> void:
	for i in roundi(time * 60.0):
		await physics_frame


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, detail])
