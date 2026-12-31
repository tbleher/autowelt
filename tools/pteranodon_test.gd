extends SceneTree
## Tests the Pteranodons of the Dino-Savanne: those at the river take off when a car comes, stay in the air
## while it is there and land again on dry ground near their place; those at the volcano circle
## without touching the ground. Run it like the drive test.

const LEVEL := 6

var car: Car
var game: Game
var terrain: Terrain3D
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	seed(4)
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	game = current_scene
	await game.change_level(LEVEL)
	terrain = game.find_children("*", "Terrain3D", true, false)[0]
	car = get_first_node_in_group("player")
	car.freeze = true
	var river: Array[FlyingAnimal] = []
	var volcano: Array[FlyingAnimal] = []
	for animal: Animal in get_nodes_in_group(Animal.GROUP):
		if animal is FlyingAnimal and not animal.spec.running_start:
			(volcano if (animal as FlyingAnimal).flight_height > 0.0 else river).append(animal)
	_check("there are some at the river and at the volcano", river.size() == 2 and volcano.size() == 4, "")
	var home: Vector3 = river[0].home
	_put(home + Vector3(70, 0, 0))
	await _wait(5.0)
	_check("they stay on the ground while no car is near", river.all(func(one: FlyingAnimal) -> bool: return one.state != Animal.State.FLY), "")
	for round in 3:
		_put(river[0].global_position + Vector3(6, 0, 0))
		# One that stands too far off is not alarmed by the other.
		var near := river.filter(func(one: FlyingAnimal) -> bool: return one.global_position.distance_to(river[0].global_position) < 10.0)
		var highest := 0.0
		var lowest_later := INF
		for i in 60 * 30:
			await physics_frame
			highest = maxf(highest, _height(river[0]))
			if i > 60 * 6:
				lowest_later = minf(lowest_later, _height(river[0]))
		_check("round %d: those near the car take off and stay up" % round, near.all(func(one: FlyingAnimal) -> bool: return one.state == Animal.State.FLY) and highest > 9.0
				and lowest_later > 5.0, "%d, %.0f m high, at least %.0f m later" % [near.size(), highest, lowest_later])
		_put(home + Vector3(70, 0, 0))
		var time := 0.0
		var steepest := 0.0
		while time < 90.0 and river.any(func(one: FlyingAnimal) -> bool: return one.state == Animal.State.FLY):
			var before := river[0].global_position
			await physics_frame
			steepest = maxf(steepest, before.distance_to(river[0].global_position) * 60.0)
			time += 1.0 / 60.0
		_check("round %d: all are on the ground again" % round, time < 90.0 and river.all(func(one: FlyingAnimal) -> bool:
				return _height(one) < 0.6 and not one._is_wet(one.global_position) and one._flat(one.global_position - home).length() < 25.0),
				"after %.0f s, fastest %.0f m/s" % [time, steepest])
		await _wait(2.0)
	_put(Vector3(285, 0, -130))
	var low := INF
	var far := 0.0
	var fastest_turn := 0.0
	for i in 60 * 30:
		await physics_frame
		for one in volcano:
			low = minf(low, _height(one))
			far = maxf(far, one._flat(one.global_position - one.home).length())
			fastest_turn = maxf(fastest_turn, absf(one._turn))
	_check("those at the volcano keep circling", low > 8.0 and far < 130.0 and volcano.all(func(one: FlyingAnimal) -> bool: return one.state == Animal.State.FLY),
			"at least %.0f m above the ground, at most %.0f m away" % [low, far])
	print("FAIL pteranodon" if failed else "PASS pteranodon")
	quit(1 if failed else 0)


func _height(animal: Animal) -> float:
	return animal.global_position.y - animal._find_ground(animal.global_position).height


func _put(place: Vector3) -> void:
	place.y = terrain.data.get_height(place) + 0.8
	car.global_transform = Transform3D(Basis(), place)


func _wait(time: float) -> void:
	for i in roundi(time * 60.0):
		await physics_frame


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, detail])
