extends SceneTree
## Tests a race on the grand prix circuit. A computer driver also drives the player's car.
## "special" instead tests a car parked in the way, a new race, and changing vehicle and level.
##   $G --headless --fixed-fps 60 --path . -s tools/race_test.gd -- special
##   $G --headless --fixed-fps 60 --path . -s tools/race_test.gd -- car=1 strength=1 pace=0.9 laps=3
## Prints the lap times, the player's place, hits and how often cars were put back.

const LEVEL := "res://world/circuit/circuit.tscn"
const TIME_LIMIT := 60 * 200


func _initialize() -> void:
	_run()


func _run() -> void:
	var options := {"car": 1.0, "strength": 1.0, "pace": 0.9, "laps": 3.0, "alone": 0.0, "print": 0.0}
	for arg in OS.get_cmdline_user_args():
		options[arg.get_slice("=", 0)] = arg.get_slice("=", 1).to_float()
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	var game := current_scene as Game
	await game.change_level(game.levels.find_custom(func(path: String) -> bool: return game._to_path(path) == LEVEL))
	await create_timer(0.3).timeout
	var car: Car = get_first_node_in_group("player")
	car.select_vehicle(int(options.car) - 1)
	var race: Race = get_first_node_in_group(Race.GROUP)
	race.lap_timer.save_dir = ""
	race.laps = int(options.laps)
	if options.alone > 0.0:
		race.opponents = 0
	var timed := [0]
	race.lap_timer.lap_started.connect(func() -> void: timed[0] += 1)
	if options.has("special"):
		await _run_special(race, car, game)
		return
	race.start(int(options.strength))
	var before := car.global_position
	var driver := RaceDriver.new(car, race.line, options.pace)
	for racer in race.racers:
		driver.others.append(racer.car)
	car.driver = driver
	driver.find_place()
	var moved_early := 0.0
	var back := 0
	for racer in race.racers:
		racer.car.rescued.connect(func(_reason: String) -> void:
			timed.append(racer)
			print("  %s put back at point %d after %.0f s" % [racer.car.name, racer.index, race.time]))
	var hits := 0
	var last := {}
	var places := {}
	var top := 0.0
	var frames := 0
	var starts := []
	while race.is_active() and race.racers.any(func(r: Race.Racer) -> bool: return is_inf(r.finish_time) and r.car.driver) \
			and frames < TIME_LIMIT:
		await physics_frame
		frames += 1
		if race.phase == Race.Phase.GRID:
			moved_early = maxf(moved_early, Vector2(car.global_position.x - before.x, car.global_position.z - before.z).length())
			continue
		places[race.get_place()] = places.get(race.get_place(), 0) + 1
		if options.print > 0.0 and frames % 20 == 0:
			print("  point %d: %.0f km/h, wants %.0f, %.1f m aside, steer %.2f of %.0f°, slip %.0f°" % [driver.index, car.get_speed_kmh(), driver._speeds[driver.index] * 3.6,
					driver._get_offset(car, driver.index), driver.steer, rad_to_deg(car.get_max_steering()), rad_to_deg(car.global_basis.z.signed_angle_to(car.linear_velocity, Vector3.UP))])
		top = maxf(top, car.get_speed_kmh())
		for racer in race.racers:
			var speed := racer.car.linear_velocity.length()
			if last.has(racer) and last[racer] - speed > 2.5:
				hits += 1
				print("  %s hit something at point %d, %.0f km/h, after %.0f s" % [racer.car.name, racer.index, last[racer] * 3.6, race.time])
			last[racer] = speed
	back = timed.size() - 1
	var times: PackedStringArray = []
	for racer in race.racers:
		times.append(LapTimer.format(racer.finish_time))
	var all: bool = race.racers.all(func(r: Race.Racer) -> bool: return not is_inf(r.finish_time))
	var good: bool = all and moved_early < 0.3 and timed[0] == 0 and back <= 2 and race.final_place > 0
	print("%s race car=%d strength=%d pace=%.2f: player first of %s, place %d, places %s, top %.0f km/h, hits %d, put back %d, moved before green %.2f m" % [
		"PASS" if good else "FAIL", options.car, options.strength, options.pace, times, race.final_place, places, top, hits, back, moved_early])
	# Afterwards all is as before.
	race.stop()
	car.driver = null
	await physics_frame
	await physics_frame
	if get_nodes_in_group(Race.DOT_GROUP).size() > 0 or car.held or race.lap_timer._paused:
		print("FAIL the race left something behind")
		good = false
	quit(0 if good else 1)


func _run_special(race: Race, car: Car, game: Game) -> void:
	var good := true
	good = _check("the gantry has five columns of lamps", race._lamps.get_count() == 5, "%d" % race._lamps.get_count()) and good
	race.start(2)
	# The player's car stands across the road in a bend: all must find a way past.
	var at := 60
	car.held = false
	car.start_again_at(Transform3D(Basis.looking_at(race.line.leftwards(at), Vector3.UP, true), race.line.point(at) + Vector3.UP * 0.6))
	var frames := 0
	while race.racers.slice(1).any(func(r: Race.Racer) -> bool: return r.gates < 5) and frames < 60 * 100:
		await physics_frame
		frames += 1
	var gates := race.racers.slice(1).map(func(r: Race.Racer) -> int: return r.gates)
	good = _check("a parked car does not stop them", gates.min() >= 5, "a lap took %.0f s, gates %s" % [race.time, gates]) and good
	good = _check("the parked player is last", race.get_place() == 4, "place %d" % race.get_place()) and good

	# A new race while one runs.
	race.start(0)
	await create_timer(0.2).timeout
	var paints := race.racers.map(func(r: Race.Racer) -> Color: return (r.car.get_node("Model") as CarModel).get_shown_paint())
	var closest := INF
	for i in paints.size():
		for j in i:
			closest = minf(closest, Vector3(paints[i].r - paints[j].r, paints[i].g - paints[j].g, paints[i].b - paints[j].b).length())
	good = _check("all cars differ in colour", closest > 0.3, "%s" % [paints]) and good
	good = _check("a new race replaces the old one", get_nodes_in_group(Race.DOT_GROUP).size() == 3 and car.held, "") and good
	# A short cut: put beyond the next checkpoints, the lap must not count.
	await create_timer(5.0).timeout
	car.start_again_at(Transform3D(Basis.looking_at(race.line.direction(250), Vector3.UP, true), race.line.point(250) + Vector3.UP * 0.6))
	var driver := RaceDriver.new(car, race.line, 0.9)
	driver.find_place()
	car.driver = driver
	await create_timer(12.0).timeout
	good = _check("a short cut does not count", race.racers[0].gates <= 1, "gates %d, lap %d" % [race.racers[0].gates, race.get_lap()]) and good
	car.driver = null
	race.start(0)
	await create_timer(0.5).timeout
	car.select_vehicle(3)
	await create_timer(0.2).timeout
	good = _check("another vehicle ends the race", not race.is_active() and not car.held
			and get_nodes_in_group(Race.DOT_GROUP).is_empty(), "") and good
	race.start(1)
	await create_timer(1.0).timeout
	await game.change_level(0)
	await create_timer(1.0).timeout
	good = _check("another level ends the race", not car.held and get_nodes_in_group(Race.GROUP).is_empty()
			and get_nodes_in_group(Race.DOT_GROUP).is_empty(), "") and good
	print("PASS race special" if good else "FAIL race special")
	quit(0 if good else 1)


func _check(what: String, good: bool, detail: String) -> bool:
	print("%s %s: %s" % ["ok  " if good else "FAIL", what, detail])
	return good
