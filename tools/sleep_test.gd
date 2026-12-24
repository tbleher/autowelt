extends SceneTree
## Tests the animals at night in the hills: who sleeps, what wakes them, that they lie down
## again, and that they get up in the morning. Run it like the drive test.

const AWAKE_AT_NIGHT: PackedStringArray = ["fox", "wolf", "deer", "stag"]

var car: Car
var time: TimeOfDay
var animals: Array[Animal] = []
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	car = get_first_node_in_group("player")
	car.freeze = true
	time = (current_scene as Game).time_of_day
	for animal: Animal in get_nodes_in_group(Animal.GROUP):
		animals.append(animal)
	await _wait(1.0)
	var unicorns: AnimalHerd = current_scene.find_child("Unicorn", true, false)
	_check("no unicorn by day", unicorns.get_members().is_empty(), "")
	_check("nobody sleeps by day", _asleep(animals) == 0, "%d asleep" % _asleep(animals))

	# Far from the car they are found asleep, close to it they lie down one by one.
	time.hour = 23.0
	await _wait(1.0)
	var wrong: PackedStringArray = []
	for animal in animals:
		var should := _kind(animal) not in AWAKE_AT_NIGHT
		var near := animal.global_position.distance_to(car.global_position) < Animal.ACTIVE_DISTANCE
		if (animal.state == Animal.State.SLEEP) != should and not near:
			wrong.append(_kind(animal))
	_check("the right kinds sleep", wrong.is_empty(), "wrong: %s, %d asleep" % [wrong, _asleep(animals)])

	_check("the unicorn comes at night, awake", unicorns.get_members().size() == 1
			and not unicorns.get_members()[0]._is_down(), "")
	var kinds := {}
	for animal in animals:
		if _kind(animal) not in AWAKE_AT_NIGHT and not kinds.has(_kind(animal)):
			kinds[_kind(animal)] = animal
	for kind: String in kinds:
		await _test_kind(kind, kinds[kind])

	# A ball rolling towards a sleeping animal wakes it.
	var alpaca: Animal = kinds.alpaca
	var ball: KickBall = get_first_node_in_group("ball")
	await _let_sleep(alpaca)
	_put_car(alpaca.global_position + Vector3(0, 0, 60))
	await _wait(1.0)
	ball.return_home()
	ball.global_position = alpaca.global_position + Vector3(12, 1.5, 0)
	ball.linear_velocity = Vector3(-9, 0, 0)
	var fled := false
	for i in 180:
		await physics_frame
		fled = fled or alpaca.state in [Animal.State.FLEE, Animal.State.THROWN]
	_check("a ball wakes the alpaca", fled, Animal.State.keys()[alpaca.state])

	# In the morning they get up by themselves.
	await _let_sleep(alpaca)
	_put_car(alpaca.global_position + Vector3(0, 0, 60))
	await _wait(1.0)
	time.hour = 7.5
	# One after the other, by chance.
	for i in 60:
		await _wait(1.0)
		if _asleep(animals) == 0:
			break
	_check("the unicorn has gone in the morning", unicorns.get_members().is_empty(), "")
	_check("all are up in the morning", _asleep(animals) == 0, "%d asleep" % _asleep(animals))
	print("FAIL sleep" if failed else "PASS sleep")
	quit()


## Distance between the car and the nearest animal of another herd, which might call or run by.
func _nearest_other(animal: Animal) -> float:
	var nearest := INF
	for other in animals:
		if other != animal and is_instance_valid(other):
			nearest = minf(nearest, other.global_position.distance_to(car.global_position))
	return nearest


func _test_kind(kind: String, animal: Animal) -> void:
	await _let_sleep(animal)
	var place := animal.global_position
	_put_car(place + Vector3(0, 0, 35))
	# Its last call from before it slept may still sound.
	if animal._voice:
		animal._voice.stop()
	var calls := false
	var slept := true
	for i in 60 * 3:
		await physics_frame
		slept = slept and animal.state == Animal.State.SLEEP
		calls = calls or animal._voice and animal._voice.playing
	_check(kind + " sleeps on beside a car 35 m away", slept and not calls and animal.global_position.is_equal_approx(place),
			"state %s, called %s, moved %.2f m, nearest other %.0f m from the car" % [Animal.State.keys()[animal.state], calls, animal.global_position.distance_to(place), _nearest_other(animal)])

	# Now the car stands beside it.
	_put_car(place + Vector3(0, 0, 4.5))
	var states := {}
	var farthest := 0.0
	var up_after := -1.0
	for i in 60 * 5:
		await physics_frame
		states[animal.state] = true
		farthest = maxf(farthest, animal.global_position.distance_to(place))
		if up_after < 0.0 and not animal._is_down():
			up_after = i / 60.0
	var reacts := true
	if animal.spec.reaction == AnimalSpec.Reaction.FLEE:
		reacts = states.has(Animal.State.FLEE) and farthest > 5.0
	_check(kind + " wakes up", states.has(Animal.State.GET_UP) and up_after > 0.0 and up_after < 2.5 and reacts,
			"up after %.1f s, %.0f m away after 5 s" % [up_after, farthest])

	# Lies down again on its own, although the car is not too far away.
	_put_car(animal.home + Vector3(0, 0, 70))
	var again := -1.0
	# Those that ran to a refuge wait there and have a long way back.
	for i in 60 * (240 if animal.refuge.is_finite() else 120):
		await physics_frame
		if animal.state == Animal.State.SLEEP:
			again = i / 60.0
			break
	_check(kind + " sleeps again", again > 10.0, "after %.0f s" % again)

	# Being thrown out of its sleep must not leave a bone where it lay.
	animal.knock_over(Vector3(5, 0, 0), get_first_node_in_group("ball"))
	await _wait(3.0)
	animal._play("Idle", 1.0)
	animal._player.advance(0.3)
	animal._player.seek(0.0, true)
	var skeleton: Skeleton3D = animal.find_children("*", "Skeleton3D", true, false)[0]
	var fresh := animal.spec.model.instantiate()
	root.add_child(fresh)
	var player: AnimationPlayer = fresh.find_children("*", "AnimationPlayer", true, false)[0]
	player.play("Idle")
	player.advance(0.0)
	var other: Skeleton3D = fresh.find_children("*", "Skeleton3D", true, false)[0]
	var worst := 0.0
	var which := ""
	for bone in skeleton.get_bone_count():
		var a := skeleton.global_transform.basis.get_scale().x * skeleton.get_bone_global_pose(bone).origin
		var b := skeleton.global_transform.basis.get_scale().x * other.get_bone_global_pose(bone).origin
		if a.distance_to(b) > worst:
			worst = a.distance_to(b)
			which = skeleton.get_bone_name(bone)
	fresh.free()
	_check(kind + " stands as before", worst < 0.02, "%s %.3f m off" % [which, worst])
	animal._start_grazing()


## Puts the car far away, so that all animals fall asleep, and the animal is found so.
func _let_sleep(animal: Animal) -> void:
	_put_car(animal.global_position + Vector3(0, 0, 400))
	for i in 60 * 60:
		await physics_frame
		if animal.state == Animal.State.SLEEP:
			return
	_check("%s falls asleep" % _kind(animal), false, Animal.State.keys()[animal.state])


func _put_car(place: Vector3) -> void:
	# Frozen and in the air when far away; only its distance on the map matters.
	car.global_position = place
	car.linear_velocity = Vector3.ZERO


func _kind(animal: Animal) -> String:
	return animal.spec.resource_path.get_file().get_basename()


func _asleep(some: Array[Animal]) -> int:
	return some.filter(func(animal: Animal) -> bool: return animal._is_down()).size()


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "FAIL", what, detail])


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout
