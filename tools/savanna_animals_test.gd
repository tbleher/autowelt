extends SceneTree
## Tests the animals of the Dino-Savanne: who runs away, who charges, whom a car cannot move,
## who sleeps when, and that all stay on their side of the river. Run it like the drive test;
## kinds as arguments test only those (-- lion zebra).

const LEVEL := 6
const SIDES := {"elephant": -1, "giraffe": -1, "zebra": -1, "buffalo": -1, "lion": -1, "t_rex": 1, "apatosaurus": 1, "stegosaurus": 1,
	"brachiosaurus": 1, "ankylosaurus": 1, "parasaurolophus": 1, "triceratops": 1, "velociraptor": 1}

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
	car.freeze = true
	await _wait(0.5)
	var kinds := {}
	for animal: Animal in get_nodes_in_group(Animal.GROUP):
		kinds.get_or_add(_kind(animal), []).append(animal)
	var chosen := OS.get_cmdline_user_args()
	for kind: String in SIDES:
		if chosen and kind not in chosen:
			continue
		var herd: Array = kinds.get(kind, [])
		_check("%s: there are some, on dry land and on their side" % kind, not herd.is_empty() and herd.all(func(animal: Animal) -> bool:
				return signf(animal.global_position.x - _river_at(animal.global_position.z)) == SIDES[kind] and not animal._is_wet(animal.global_position)), "%d" % herd.size())
		if herd.is_empty():
			continue
		match kind:
			"zebra": await _test_shy(herd[0], true)
			"giraffe", "parasaurolophus": await _test_shy(herd[0], false)
			"elephant", "apatosaurus", "stegosaurus": await _test_strong(herd[0])
			"brachiosaurus":
				await _test_strong(herd[0])
				await _test_legs(herd[0])
			"ankylosaurus":
				await _test_strong(herd[0])
				await _test_tail(herd[0])
			"triceratops", "velociraptor": await _test_attack(herd[0], kind == "triceratops")
			"buffalo":
				await _test_attack(herd[0], true)
				await _wait(10.0)
				await _test_strong(herd[0])
				await _test_escape(herd[0])
			"lion": await _test_lion(herd[0])
	if not chosen or "crocodile" in chosen:
		await _test_crocodiles(kinds["crocodile"])
	if not chosen or "night" in chosen:
		# Beside the car they would only lie down after a while.
		_put(Vector3(-20, 0, 440))
		game.time_of_day.hour = 23.0
		await _wait(1.0)
		for kind: String in ["zebra", "buffalo", "lion", "elephant"]:
			var down := (kinds[kind] as Array).filter(func(animal: Animal) -> bool: return animal._is_down()).size()
			_check("%s at night" % kind, down == (kinds[kind].size() if kind in ["zebra", "buffalo"] else 0), "%d of %d lie" % [down, kinds[kind].size()])
	print("FAIL savanna animals" if failed else "PASS savanna animals")
	quit(1 if failed else 0)


## Runs from a car that comes near; a small one is thrown, a big one is not.
func _test_shy(animal: Animal, small: bool) -> void:
	# A standing car is only noticed from close by.
	await _put_near(animal, 6.0)
	var from := animal.global_position
	var fled := false
	for i in 240:
		await physics_frame
		fled = fled or animal.state == Animal.State.FLEE
	_check("%s flees" % _kind(animal), fled and _flat(animal.global_position - from).length() > 8.0, "%.0f m" % _flat(animal.global_position - from).length())
	await _drive_into(animal)
	_check("%s is %s" % [_kind(animal), "thrown" if small else "not thrown"], thrown == small, "")


func _test_strong(animal: Animal) -> void:
	await _put_near(animal, 14.0)
	await _drive_into(animal)
	_check("a car bounces off the %s" % _kind(animal), not thrown and speed_after < 4.0, "%.1f m/s afterwards" % speed_after)


## A car fits between its legs, lengthways and across.
func _test_legs(animal: Animal) -> void:
	# The other one may stand in the way.
	for other: Animal in animal._get_herd():
		if other != animal:
			other.global_position += Vector3(0, 0, 60)
	for across: bool in [false, true]:
		animal._stand(Animal.State.GRAZE, "Idle", 60.0)
		await _wait(0.5)
		var middle := animal.global_position + animal.global_basis.z.normalized() * 2.0
		var way := (animal.global_basis.x if across else animal.global_basis.z).normalized()
		_put(middle - way * 12.0)
		car.global_basis = Basis.looking_at(way, Vector3.UP, true)
		car.freeze = false
		var slowest := INF
		for i in 60 * 3:
			if i == 0:
				car.linear_velocity = way * 10.0
			await physics_frame
			slowest = minf(slowest, car.linear_velocity.dot(way))
			if _flat(car.global_position - middle).dot(way) > 9.0:
				break
		_check("a car drives through its legs %s" % ("across" if across else "lengthways"),
				_flat(car.global_position - middle).dot(way) > 9.0 and slowest > 5.0, "slowest %.1f m/s" % slowest)
	car.freeze = true


## It stays where it is, turns its back to the car and hits it with its tail.
func _test_tail(animal: Animal) -> void:
	_put(animal.global_position + Vector3(90, 0, 0))
	await _wait(3.0)
	await _put_near(animal, 5.2)
	var stood := animal.global_position
	car.freeze = false
	var swung := false
	var fastest := 0.0
	for i in 60 * 8:
		await physics_frame
		swung = swung or animal._player.current_animation == "Attack_Tail"
		fastest = maxf(fastest, _flat(car.linear_velocity).length())
	_check("the ankylosaurus hits the car with its tail", swung and fastest > 2.5, "swung %s, car %.1f m/s" % [swung, fastest])
	_check("the ankylosaurus does not run after it", _flat(animal.global_position - stood).length() < 5.0, "%.1f m" % _flat(animal.global_position - stood).length())
	car.freeze = true


## Runs after a car that drives slowly past, and charges into it or not.
func _test_attack(animal: Animal, charges: bool) -> void:
	await _put_near(animal, 14.0)
	car.freeze = false
	var seen := false
	var hit := false
	for i in 900:
		car.linear_velocity = Vector3(5.0, car.linear_velocity.y, 0.0)
		await physics_frame
		seen = seen or animal.state == (Animal.State.CHARGE if charges else Animal.State.CHASE)
		hit = hit or animal._player.current_animation == "Attack_Headbutt"
		if seen and hit == charges and i > 300:
			break
	_check("%s %s" % [_kind(animal), "charges" if charges else "chases"], seen and hit == charges, "seen %s, hit %s" % [seen, hit])


## A car that drives off at 15 m/s is not caught, and the animal gives up.
func _test_escape(animal: Animal) -> void:
	# Out of its sight first, until it has calmed down.
	_put(animal.global_position + Vector3(90, 0, 0))
	await _wait(12.0)
	await _put_near(animal, 5.0)
	var charged := false
	for i in 120:
		await physics_frame
		charged = charged or animal.state == Animal.State.CHARGE
		if charged:
			break
	var place := car.global_position
	for i in 60 * 9:
		place.x += 15.0 / 60.0 if i < 60 * 3 else 0.0
		_put(place)
		await physics_frame
	_check("one gets away from the %s" % _kind(animal), charged and animal.state != Animal.State.CHARGE,
			"charged %s, now %s" % [charged, Animal.State.keys()[animal.state]])


## They stay in the river and on its low banks, and snap at a car that stands there.
func _test_crocodiles(all: Array) -> void:
	var terrain: Terrain3D = game.find_children("*", "Terrain3D", true, false)[0]
	for number: int in [0, 3, 5]:
		var animal: Animal = all[number]
		var place := animal.global_position
		while terrain.data.get_height(place) < 0.7:
			place.x -= 0.5
		_put(place)
		animal.global_position = place + Vector3(11, 0, 0)
		var snapped := false
		var highest := -INF
		for i in 60 * 14:
			await physics_frame
			snapped = snapped or animal._player.current_animation == "Attack_Headbutt"
			highest = maxf(highest, animal.global_position.y)
		_check("crocodile %d snaps and stays at the water" % number, snapped and highest < 1.2, "snapped %s, at most %.1f m above the water" % [snapped, highest])


func _test_lion(animal: Animal) -> void:
	_check("the lion sleeps by day", animal.state == Animal.State.SLEEP, "")
	await _put_near(animal, 10.0)
	car.freeze = false
	var charged := false
	var hit := false
	for i in 900:
		# Slowly up to it: it sleeps on beside a car that stands 10 m away.
		if animal.state == Animal.State.SLEEP:
			var way := _flat(animal.global_position - car.global_position).normalized() * 3.0
			car.linear_velocity = Vector3(way.x, car.linear_velocity.y, way.z)
		await physics_frame
		charged = charged or animal.state == Animal.State.CHARGE
		hit = hit or animal._player.current_animation == "Attack_Headbutt"
		if hit:
			break
	_check("the lion wakes and charges", charged and hit, "charged %s, hit %s" % [charged, hit])
	_put(animal.global_position + Vector3(90, 0, 0))
	await _wait(14.0)
	_check("the lion lets go", animal.state != Animal.State.CHARGE, "")
	await _wait(35.0)
	_check("the lion lies down again", animal._is_down(), Animal.State.keys()[animal.state])


var thrown := false
var speed_after := 0.0


## Drives the car at 10 m/s into the animal's side, held in place so that it cannot step away.
func _drive_into(animal: Animal) -> void:
	car.freeze = false
	thrown = false
	var side := animal.global_basis.x
	var place := animal.global_position + side * 9.0
	car.global_transform = Transform3D(Basis.looking_at(-side, Vector3.UP, true), place + Vector3.UP * 0.7)
	car.linear_velocity = -side * 10.0
	car.angular_velocity = Vector3.ZERO
	var stay := animal.global_position
	for i in 70:
		if animal.state != Animal.State.THROWN and not thrown:
			animal.global_position = stay
		await physics_frame
		thrown = thrown or animal.state == Animal.State.THROWN
	speed_after = car.linear_velocity.dot(-side)
	car.freeze = true
	await _wait(3.0)


func _put_near(animal: Animal, distance: float) -> void:
	_put(animal.global_position + Vector3(distance, 0, 0))
	await _wait(0.3)


func _put(place: Vector3) -> void:
	car.freeze = true
	var terrain: Terrain3D = game.find_children("*", "Terrain3D", true, false)[0]
	place.y = terrain.data.get_height(place) + 0.8
	car.global_transform = Transform3D(Basis(), place)
	car.linear_velocity = Vector3.ZERO


## The middle of the river (see tools/savanna/shape.py), roughly.
func _river_at(z: float) -> float:
	return lerpf(-10.0, 10.0, clampf((z + 320.0) / 380.0, 0.0, 1.0)) if z < 60.0 else lerpf(10.0, 90.0, clampf((z - 60.0) / 400.0, 0.0, 1.0))


func _wait(time: float) -> void:
	for i in roundi(time * 60.0):
		await physics_frame


func _kind(animal: Animal) -> String:
	return animal.spec.resource_path.get_file().get_basename()


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, detail])
