extends SceneTree
## Tests the steering help (AutoSteer) as a small child would use it: the pedal is held down and nobody
## steers, from many places in all directions. The car must keep moving and hit nothing hard.
##   godot --headless --fixed-fps 60 --path . -s tools/auto_steer_test.gd -- hills
## Or savanna. "car=4" drives another vehicle, "runs=10" changes their number, "seconds=40" their length,
## "part=1/4" drives a quarter of them, to run parts at once, "only=3" drives just that one and prints
## where it is, "off" measures without the help, to compare.
## With "passages" it tests instead the tunnel (hills) or bridge and ferry (savanna), which the help must
## not avoid, and that the player's own steering counts.

const LEVELS: Dictionary[String, int] = {"hills": 0, "savanna": 6}
## At most so many hits, seconds of standing and seconds on its side per minute.
const MOST_HITS := 1.0
const MOST_STANDING := 5.0
const MOST_TIPPED := 1.5
## Losing so much speed within one step (m/s) counts as a hit.
const HIT := 2.5

var car: Car
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var level := "hills"
	var vehicle := 1
	var runs := 24
	var only := -1
	var seconds := 40.0
	var help := true
	var passages := false
	var part := 0
	var parts := 1
	for arg in OS.get_cmdline_user_args():
		if LEVELS.has(arg):
			level = arg
		elif arg == "passages":
			passages = true
		elif arg == "off":
			help = false
		elif arg.begins_with("car="):
			vehicle = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("part="):
			part = arg.get_slice("=", 1).get_slice("/", 0).to_int() - 1
			parts = arg.get_slice("/", 1).to_int()
		elif arg.begins_with("runs="):
			runs = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("only="):
			only = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("seconds="):
			seconds = arg.get_slice("=", 1).to_float()
	seed(5)
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	if LEVELS[level] > 0:
		await (current_scene as Game).change_level(LEVELS[level])
	car = get_first_node_in_group("player")
	car.select_vehicle(vehicle - 1)
	_check("off by default", not AutoSteer.enabled, "")
	AutoSteer.enabled = help
	var rescues: Array[String] = []
	car.rescued.connect(func(reason: String) -> void: rescues.append(reason))

	if passages:
		await _test_passages(level)
		print("FAIL auto steer" if failed else "PASS auto steer")
		quit(1 if failed else 0)
		return

	# From places along the level's tracks, in every direction, every third time backwards.
	var routes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tools/routes.json"))
	var points: Array = []
	for route: String in (["track", "road"] if level == "hills" else ["savanna", "dinos"]):
		points.append_array(routes[route])
	var count := 0
	var hits := 0
	var animal_hits := 0
	var still := 0.0
	var driven := 0.0
	var escapes := 0
	var tipped := 0.0
	for run in runs:
		var p: Array = points[(run * points.size()) / runs]
		var angle := run * 2.4
		if only >= 0 and run != only or run % parts != part:
			continue
		count += 1
		rescues.clear()
		car.start_again_at(Transform3D(Basis(Vector3.UP, angle), Vector3(p[0], p[1] + 0.8, p[2])))
		rescues.clear()
		car._auto_steer.escapes = 0
		for i in 30:
			await physics_frame
		var pedal := "brake_reverse" if run % 3 == 2 else "accelerate"
		Input.action_press(pedal)
		var last := car.linear_velocity
		var way := 0.0
		var stood := 0.0
		var run_hits: Array[String] = []
		var began := car.global_position
		for i in int(seconds * 60.0):
			await physics_frame
			var speed := car.linear_velocity
			var lost := (last - speed) * Vector3(1, 0, 1)
			if lost.length() > HIT and rescues.is_empty():
				run_hits.append("%.0f km/h at (%.0f, %.0f, %.0f)%s" % [last.length() * 3.6, car.global_position.x, car.global_position.y, car.global_position.z, _find_animal()])
			last = speed
			way += speed.length() / 60.0
			if speed.length() < 0.5:
				stood += 1.0 / 60.0
			if car.global_basis.y.y < 0.5:
				tipped += 1.0 / 60.0
			if only >= 0 and i % 30 == 0:
				var a := car._auto_steer
				print("%5.1f s (%.0f, %.1f, %.0f) %.0f km/h steer %.2f clear %.0f throttle %.1f brake %.1f escape %.1f up %.2f" % [i / 60.0, car.global_position.x, car.global_position.y,
						car.global_position.z, car.get_forward_speed() * 3.6, a.steer, a.clear, a.throttle, a.brake, a._escape, car.global_basis.y.y])
		Input.action_release(pedal)
		# Animals that charge at the car catch it in any case.
		var by_animals := run_hits.filter(func(hit: String) -> bool: return not hit.ends_with(")")).size()
		animal_hits += by_animals
		hits += run_hits.size() - by_animals
		still += stood
		driven += way
		escapes += car._auto_steer.escapes
		print("run %2d %s from (%.0f, %.0f): %.0f m driven, %.0f m away, stood %.1f s, %d escapes, rescues %s, hits %s" % [
				run, "back" if run % 3 == 2 else "ahead", p[0], p[2], way, car.global_position.distance_to(began), stood, car._auto_steer.escapes, rescues, run_hits])
	var minutes := count * seconds / 60.0
	if help and only < 0:
		_check("drives on", hits / minutes <= MOST_HITS and still / minutes <= MOST_STANDING and tipped / minutes <= MOST_TIPPED, "")
	print("%s, vehicle %d: %.1f hits, %.1f by big animals, %.1f escapes and %.1f s standing per minute, %.0f km/h on average, %.0f s tipped over" % [
			level, vehicle, hits / minutes, animal_hits / minutes, escapes / minutes, still / minutes, driven / (minutes * 60.0) * 3.6, tipped])
	quit(1 if failed else 0)


func _test_passages(level: String) -> void:
	if level == "hills":
		var tunnel: Node3D = current_scene.find_child("Tunnel", true, false)
		for side: float in [-1.0, 1.0]:
			await _pass_through("tunnel", tunnel, side, 85.0, 30.0)
		# The player's steering comes first, and nothing else is changed by the help.
		Input.action_press("steer_left", 0.5)
		for i in 60:
			await physics_frame
		_check("the player steers", absf(car.steering - 0.5 * car.get_max_steering()) < 0.02, "")
		Input.action_release("steer_left")
		return
	for animal: Node in current_scene.get_node("World/Animals").get_children():
		animal.free()
	var bridge: Node3D = current_scene.find_child("Bridge", true, false)
	for side: float in [-1.0, 1.0]:
		await _pass_through("bridge", bridge, side, 50.0, 30.0)
	var ferry: Ferry = current_scene.find_child("Ferry", true, false)
	for i in 2:
		await _pass_through("ferry", ferry, ferry.side, ferry.width / 2.0 + 24.0, 70.0)


## From one side of something to the other with the accelerator held, starting a bit askew.
func _pass_through(title: String, place: Node3D, side: float, distance: float, time: float) -> void:
	var start := place.to_global(Vector3(0.5, 0.0, side * distance))
	var query := PhysicsRayQueryParameters3D.create(start + Vector3.UP * 60.0, start + Vector3.DOWN * 40.0, 1, [car.get_rid()])
	var hit := car.get_world_3d().direct_space_state.intersect_ray(query)
	start.y = hit.position.y + 0.7
	var ahead := (place.global_position - start) * Vector3(1, 0, 1)
	car.start_again_at(Transform3D(Basis.looking_at(ahead.normalized(), Vector3.UP, true).rotated(Vector3.UP, 0.01), start))
	Input.action_press("accelerate")
	var passed := false
	var used := 0.0
	while not passed and used < time:
		await physics_frame
		used += 1.0 / 60.0
		var at := place.to_local(car.global_position)
		passed = at.z * -side > distance - 12.0 and absf(at.x) < 40.0
	Input.action_release("accelerate")
	_check("%s from side %d" % [title, side], passed, "%.0f s, at %s, %d escapes, clear %.0f" % [used, place.to_local(car.global_position).round(), car._auto_steer.escapes, car._auto_steer.clear])


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s %s" % ["ok  " if good else "BAD ", what, detail])


## The big animal beside the car, if any: some charge at it, which no steering can prevent.
func _find_animal() -> String:
	for animal: Animal in get_nodes_in_group(Animal.GROUP):
		if animal.spec.fearless and animal.get_closest_point(car.global_position).distance_to(car.global_position) < 5.0:
			return " %s %s" % [animal.spec.display_name, Animal.State.find_key(animal.state)]
	return ""
