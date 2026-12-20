extends SceneTree
## Drives the timed downhill on the mountain in the hills: carefully, flat out,
## past all gates and off the course. Times are not saved. Full throttle must not
## be the fastest way, or the course is too easy. Run it like the drive test.
## Add a folder (and a display) to save pictures.

const PEDALS: Array[String] = ["accelerate", "brake_reverse", "steer_left", "steer_right"]

var car: Car
var timer: LapTimer
var gates: Array[LapGate] = []
var failed := false
var result := {}
var pictures := ""


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	pictures = args[0] if args else ""
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	car = get_first_node_in_group("player")
	timer = current_scene.get_node("World/Downhill")
	timer.save_dir = ""
	timer.best = null
	for child in timer.get_children():
		if child is LapGate:
			gates.append(child)
	timer.lap_finished.connect(func(time: float, _record: bool) -> void: result.time = time)
	timer.lap_cancelled.connect(func() -> void: result.cancelled = true)

	var laps: Label = current_scene.find_child("Laps", true, false)
	await create_timer(0.1).timeout
	_check("times hidden far from the course", not laps.visible, "")

	for vehicle: int in [0, 3, 5, 7]:
		car.select_vehicle(vehicle)
		var careful := INF
		for speed: float in [13.0, 15.0, 17.0]:
			careful = minf(careful, await _drive(speed))
		var missed := timer.missed  # on the last drive
		var ghost := result.ghost as int
		_check("%s finishes" % car.spec.display_name, careful < 60.0 and ghost > 300,
				"%.1f s, %d gates missed on the last drive, ghost shown for %.0f s" % [careful, missed, ghost / 60.0])
		var flat_out := await _drive(99.0)
		_check("%s flat out" % car.spec.display_name, flat_out > careful, "%.1f s, %d gates missed" % [flat_out, timer.missed])

	car.select_vehicle(0)
	await _drive(14.0, true)
	_check("missed gates cost time", result.has("time") and timer.missed >= 5
			and is_equal_approx(timer.total - timer.time, timer.missed * timer.penalty), "%d missed" % timer.missed)
	await _start()
	Input.action_press("accelerate")
	await _wait(240)
	Input.action_release("accelerate")
	var was_running := timer.running
	car._place_at(Transform3D(Basis(), Vector3(0, 1, 0)))
	await _wait(5)
	_check("leaving the course ends the run", was_running and not timer.running and result.has("cancelled"), "")
	_check("a new attempt is offered", timer.can_restart(), "")
	await _press("restart_run")
	await _wait(60)
	var place := gates[0].to_local(car.global_position)
	_check("the car waits before the start", place.z < -7.0 and place.z > -11.0 and absf(place.x) < 1.0
			and car.linear_velocity.length() < 0.5 and car.global_basis.y.y > 0.95 and not timer.can_restart(), str(place.snappedf(0.1)))
	await _press("reset_car")
	_check("a rescue stays at the top", car.global_position.distance_to(gates[0].global_position) < 15.0, str(car.global_position.round()))
	await _press("restart_run")
	await _wait(5)
	_check("not offered at other times", not timer.can_restart(), "")
	print("FAIL downhill" if failed else "PASS downhill")
	quit()


func _start() -> void:
	result.clear()
	result.ghost = 0
	timer.running = false
	var start := gates[0].global_transform
	car._place_at(Transform3D(start.basis, start * Vector3(0, 1.2, -9)))
	await physics_frame


## Returns the time, or INF. Keeps to a speed; may drive past the gates.
func _drive(limit: float, beside := false) -> float:
	await _start()
	var frames := 0
	while frames < 60 * 100 and not result.has("time") and not result.has("cancelled"):
		await physics_frame
		frames += 1
		for action in PEDALS:
			Input.action_release(action)
		var next := timer._next if timer.running else 0
		var goal := _goal(next, beside)
		if car.to_local(goal).z < 4.0 and next + 1 < gates.size():
			goal = _goal(next + 1, beside)
		var local := car.to_local(goal)
		var angle := atan2(local.x, local.z)
		var way := goal - car.global_position
		var velocity := car.linear_velocity
		var speed := velocity.length()
		way.y = 0.0
		velocity.y = 0.0
		if speed > 3.0:
			# Steer against the drift too.
			angle += clampf(velocity.signed_angle_to(way, Vector3.UP), -0.6, 0.6)
		if absf(angle) > 0.02:
			Input.action_press("steer_left" if angle > 0.0 else "steer_right", clampf(absf(angle) * 3.0, 0.0, 1.0))
		if speed < limit:
			Input.action_press("accelerate")
		elif speed > limit + 1.5:
			Input.action_press("brake_reverse")
		if timer.running and (timer.get_node("Ghost") as GhostCar).visible:
			result.ghost += 1
		if pictures and frames % 200 == 20:
			await process_frame
			root.get_texture().get_image().save_png("%s/downhill_%d_%04d.png" % [pictures, car.selected, frames])
	for action in PEDALS:
		Input.action_release(action)
	return result.get("time", INF)


func _goal(index: int, beside: bool) -> Vector3:
	var past := beside and index > 0 and index < gates.size() - 1
	# The gates stand alternately left and right: pass on the inner side.
	return gates[index].to_global(Vector3((-5.0 if index % 2 else 5.0) if past else 0.0, 0, 0))


func _press(action: String) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		await _wait(3)


func _wait(frames: int) -> void:
	for i in frames:
		await physics_frame


func _check(what: String, good: bool, details: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, details])
