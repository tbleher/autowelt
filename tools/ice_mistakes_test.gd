extends SceneTree
## Drives the timed downhill on the ice run like players who make mistakes, and counts
## spins, rides backwards and exits from the run, per vehicle, style and place.
## It is a measurement, not a pass/fail test: compare its numbers before and after
## changing the ice. Run it like the drive test. Arguments:
##   car=0,3        only these vehicles (default: all)
##   style=fast     only this style (see STYLES)
##   seeds=3        attempts per vehicle and style (default 2)
##   ice_grip=0.2   any other name=value sets that setting of the car's WheelGrip

const PEDALS: Array[String] = ["accelerate", "brake_reverse", "steer_left", "steer_right", "handbrake"]
## How a driver drives: speed (m/s), keyboard (full steering or none), seconds
## between looks at the road, how often they steer too long (per second), whether
## they steer against a slide and brake in bends.
const STYLES := {
	"careful": {speed = 15.0, keys = false, look = 0.05, slip = 0.0, counter = true, brake_bends = false},
	"keyboard": {speed = 17.0, keys = true, look = 0.2, slip = 0.3, counter = false, brake_bends = false},
	"fast": {speed = 22.0, keys = true, look = 0.2, slip = 0.3, counter = false, brake_bends = false},
	"gas held": {speed = 99.0, keys = true, look = 0.2, slip = 0.3, counter = false, brake_bends = false},
	"brakes": {speed = 19.0, keys = true, look = 0.2, slip = 0.3, counter = false, brake_bends = true},
}
## A car that slides more than this away from where its nose points has spun.
const SPIN_ANGLE := deg_to_rad(90.0)
## Further from the middle of the run, the car has left it (the ice is 7 m, the banks 9 m).
const OUT_DISTANCE := 14.0

var car: Car
var timer: LapTimer
var gates: Array[LapGate] = []
var run: Array[Vector3] = []
var result := {}
var rng := RandomNumberGenerator.new()
## Per place on the run (gate the car was heading for): spins and exits.
var spins_at: Dictionary[int, int] = {}
var exits_at: Dictionary[int, int] = {}


func _initialize() -> void:
	_run()


func _run() -> void:
	var options := {}
	for arg in OS.get_cmdline_user_args():
		var parts := arg.split("=")
		if parts.size() == 2:
			options[parts[0]] = parts[1]
	var folder := "res://tools"
	for p: Array in JSON.parse_string(FileAccess.get_file_as_string(folder + "/routes.json")).run:
		run.append(Vector3(p[0], p[1], p[2]))
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	car = get_first_node_in_group("player")
	var grip: WheelGrip = car.get_node("WheelGrip")
	for key: String in options:
		if key in grip:
			grip.set(key, float(options[key]))
			print("WheelGrip.%s = %s" % [key, options[key]])
	timer = current_scene.get_node("World/Downhill")
	timer.save_dir = ""
	timer.best = null
	for child in timer.get_children():
		if child is LapGate:
			gates.append(child)
	timer.lap_finished.connect(func(time: float, _record: bool) -> void: result.time = time)
	timer.lap_cancelled.connect(func() -> void: result.cancelled = true)

	var vehicles: Array = range(car.vehicles.size())
	if options.has("car"):
		vehicles = Array(options.car.split(",")).map(func(s: String) -> int: return int(s))
	var styles: Array = [options.style] if options.has("style") else STYLES.keys()
	var seeds := int(options.get("seeds", "2"))

	var totals := {}
	for style: String in styles:
		totals[style] = {runs = 0, spins = 0, backwards = 0.0, exits = 0, finished = 0, time = 0.0, missed = 0}
		for vehicle: int in vehicles:
			car.select_vehicle(vehicle)
			for attempt in seeds:
				rng.seed = hash([style, vehicle, attempt])
				var r := await _drive(STYLES[style])
				var t: Dictionary = totals[style]
				t.runs += 1
				t.spins += r.spins
				t.backwards += r.backwards
				t.exits += 1 if r.out_at >= 0 else 0
				if r.has("time"):
					t.finished += 1
					t.time += r.time
					t.missed += r.missed
				print("%-9s %-13s #%d: %s, %d spins, %.1f s backwards, longest %.1f s, %s" % [style,
						car.spec.display_name, attempt,
						"%.1f s (%d gates missed)" % [r.time, r.missed] if r.has("time") else "no finish, " + r.ended,
						r.spins, r.backwards, r.longest, "left the run before gate %d" % r.out_at if r.out_at >= 0 else "stayed on the run"])

	print("\nstyle      runs  spins  backwards  exits  finished  mean time  missed gates")
	for style: String in totals:
		var t: Dictionary = totals[style]
		print("%-9s  %4d  %5d  %7.1f s  %5d  %8d  %7.1f s  %12.1f" % [style, t.runs, t.spins, t.backwards, t.exits,
				t.finished, t.time / maxf(t.finished, 1), float(t.missed) / maxf(t.finished, 1)])
	print("\nheading for gate   spins  exits")
	for gate in gates.size():
		if spins_at.has(gate) or exits_at.has(gate):
			print("%16d  %6d  %5d" % [gate, spins_at.get(gate, 0), exits_at.get(gate, 0)])
	print("DONE ice mistakes")
	quit()


func _start() -> void:
	result.clear()
	timer.running = false
	var start := gates[0].global_transform
	car._place_at(Transform3D(start.basis, start * Vector3(0, 1.2, -9)))
	await physics_frame


## Drives one run in a style. Returns time (if finished), missed gates, spins,
## seconds backwards, the longest ride backwards and where the car left the run (or -1).
func _drive(style: Dictionary) -> Dictionary:
	await _start()
	var r := {spins = 0, backwards = 0.0, longest = 0.0, out_at = -1}
	var frames := 0
	var look_frames := maxi(int(style.look * 60.0), 1)
	var steer := 0.0
	var gas := false
	var brake := false
	var slip_frames := 0
	var spun := false
	var spin_time := 0.0
	var index := 0
	var out_frames := 0
	while frames < 60 * 90 and not result.has("time") and not result.has("cancelled") and out_frames < 60 * 3:
		await physics_frame
		frames += 1
		var next := timer._next if timer.running else 0
		var velocity := car.linear_velocity
		velocity.y = 0.0
		var speed := velocity.length()
		var nose := car.global_basis.z
		nose.y = 0.0
		var slide := absf(nose.signed_angle_to(velocity, Vector3.UP)) if speed > 3.0 else 0.0

		# Spins: sliding much more sideways than the nose points.
		if slide > SPIN_ANGLE:
			if not spun:
				spun = true
				r.spins += 1
				spins_at[next] = spins_at.get(next, 0) + 1
			spin_time += 1.0 / 60.0
			r.backwards += 1.0 / 60.0
			r.longest = maxf(r.longest, spin_time)
		elif slide < deg_to_rad(45.0):
			spun = false
			spin_time = 0.0

		index = _nearest(index)
		var away := _flat(run[index]).distance_to(_flat(car.global_position))
		if away > OUT_DISTANCE and index < run.size() - 15:
			if r.out_at < 0:
				r.out_at = next
				exits_at[next] = exits_at.get(next, 0) + 1
			out_frames += 1

		# The driver looks at the road now and then and keeps the keys in between.
		if frames % look_frames == 0:
			var goal := _goal(next)
			if car.to_local(goal).z < 4.0 and next + 1 < gates.size():
				goal = _goal(next + 1)
			var local := car.to_local(goal)
			var angle := atan2(local.x, local.z)
			var way := goal - car.global_position
			way.y = 0.0
			if style.counter and speed > 3.0:
				angle += clampf(velocity.signed_angle_to(way, Vector3.UP), -0.6, 0.6)
			if slip_frames > 0:
				pass  # still steering too long
			elif style.keys:
				steer = signf(angle) if absf(angle) > 0.08 else 0.0
				if steer != 0.0 and rng.randf() < style.slip * style.look:
					slip_frames = rng.randi_range(15, 40)
			else:
				steer = clampf(angle * 3.0, -1.0, 1.0) if absf(angle) > 0.02 else 0.0
			gas = speed < style.speed
			brake = speed > style.speed + 1.5 or (style.brake_bends and absf(angle) > 0.4 and speed > 8.0)
			if brake:
				gas = false
		slip_frames = maxi(slip_frames - 1, 0)

		for action in PEDALS:
			Input.action_release(action)
		if steer != 0.0:
			Input.action_press("steer_left" if steer > 0.0 else "steer_right", absf(steer))
		if gas:
			Input.action_press("accelerate")
		elif brake:
			Input.action_press("brake_reverse")
	for action in PEDALS:
		Input.action_release(action)
	r.ended = "the run ended" if result.has("cancelled") else "too slow"
	if result.has("time"):
		r.time = result.time
		r.missed = timer.missed
	return r


func _goal(index: int) -> Vector3:
	return gates[index].global_position


func _nearest(from: int) -> int:
	var best := from
	for j in range(maxi(from - 3, 0), mini(from + 10, run.size())):
		if _flat(run[j]).distance_to(_flat(car.global_position)) < _flat(run[best]).distance_to(_flat(car.global_position)):
			best = j
	return best


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)
