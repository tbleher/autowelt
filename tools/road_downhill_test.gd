extends SceneTree
## Drives the timed downhill on the mountain road in the hills: braking for the bends
## more or less late, flat out, and with short cuts across the slope. Times are not
## saved. Flat out and short cuts must not pay. Also checks that it gets along with
## the timer of the ice run. Run it like the drive test.
## Add a folder (and a display) to save pictures.

const PEDALS: Array[String] = ["accelerate", "brake_reverse", "steer_left", "steer_right"]
## Sideways acceleration in bends that the drivers aim for, in m/s².
const DARING: Array[float] = [3.0, 5.0, 7.0, 9.0, 11.0, 13.0]
const BRAKING := 6.0
## The short cuts leave the road at one point of the route and head for another.
const SHORT_CUTS: Dictionary[String, Vector2i] = {
	"hairpin 1, short": Vector2i(57, 81), "hairpin 1, long": Vector2i(45, 93),
	"hairpin 2, short": Vector2i(122, 146), "hairpin 2, long": Vector2i(108, 160),
	"hairpin 3, short": Vector2i(192, 216), "hairpin 3, long": Vector2i(176, 232),
	"whole leg": Vector2i(35, 103),
}

var car: Car
var timer: LapTimer
var ice: LapTimer
var gates: Array[LapGate] = []
var points: Array[Vector3] = []
## Highest speed for the bend at each point, for 1 m/s² sideways.
var bends: Array[float] = []
var failed := false
var result := {}
var pictures := ""


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	pictures = args[0] if args else ""
	var folder: String = (get_script() as Script).resource_path.get_base_dir()
	for p: Array in JSON.parse_string(FileAccess.get_file_as_string(folder + "/routes.json")).mountain:
		points.push_front(Vector3(p[0], p[1], p[2]))
	for i in points.size():
		var a := points[maxi(i - 3, 0)]
		var b := points[i]
		var c := points[mini(i + 3, points.size() - 1)]
		var turn := absf(Vector2(b.x - a.x, b.z - a.z).angle_to(Vector2(c.x - b.x, c.z - b.z)))
		bends.append(sqrt(6.0 / maxf(turn, 0.01)))
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	car = get_first_node_in_group("player")
	timer = current_scene.get_node("World/RoadDownhill")
	ice = current_scene.get_node("World/Downhill")
	for each: LapTimer in [timer, ice]:
		each.save_dir = ""
		each.best = null
	for child in timer.get_children():
		if child is LapGate:
			gates.append(child)
	timer.lap_finished.connect(func(time: float, _record: bool) -> void: result.time = time)
	timer.lap_cancelled.connect(func() -> void: result.cancelled = true)

	for vehicle: int in [0, 3, 5, 7]:
		car.select_vehicle(vehicle)
		var best := INF
		var report := ""
		for daring in DARING:
			var time := await _drive(daring)
			report += "%.1f s (%d missed) " % [time, timer.missed]
			best = minf(best, time)
		_check("%s finishes" % car.spec.display_name, best < 90.0 and result.ghost > 300, report)
		var flat_out := await _drive(INF)
		_check("%s flat out" % car.spec.display_name, flat_out > best, "%.1f s, %d missed" % [flat_out, timer.missed])

	car.select_vehicle(0)
	# The same driver with and without short cuts, which are taken at several speeds.
	var honest := await _drive(7.0)
	for cut in SHORT_CUTS:
		var best := INF
		var report := ""
		for speed: float in [9.0, 13.0, 17.0, 22.0]:
			var time := await _drive(7.0, SHORT_CUTS[cut], speed)
			report += "%.1f s (%d missed) " % [time, timer.missed]
			if timer.missed:  # otherwise it was only a good line
				best = minf(best, time)
		_check("short cut %s" % cut, best > honest, "%sinstead of %.1f s" % [report, honest])

	await _check_both_timers()
	print("FAIL road downhill" if failed else "PASS road downhill")
	quit()


func _check_both_timers() -> void:
	var laps: Label = current_scene.find_child("Laps", true, false)
	# Back on the road after more gates than may be left out.
	await _cross(timer)
	result.clear()
	var late := gates[6].global_transform
	car._place_at(Transform3D(late.basis, late * Vector3(0, 0.8, -4)))
	car.linear_velocity = late.basis.z * 10.0
	await _wait(60)
	_check("too many gates left out", not timer.running and result.has("cancelled"), "")
	await _wait(60 * 13)  # until the last run is no longer shown
	ice.last_time = 11.0
	timer.last_time = 22.0
	await _start(ice)
	await _wait(20)
	_check("HUD at the ice run", laps.visible and laps.text.contains("11,00"), laps.text.replace("\n", " "))
	await _start(timer)
	await _wait(20)
	_check("HUD at the road", laps.visible and laps.text.contains("22,00"), laps.text.replace("\n", " "))
	var was_on := GhostCar.enabled
	await _press("toggle_ghost")
	_check("one press switches the ghost", GhostCar.enabled != was_on, "")
	await _press("toggle_ghost")

	await _cross(timer)
	var first := timer.running and not ice.running
	await _cross(ice)
	_check("only one run at a time", first and ice.running and not timer.running and not timer.can_restart(), "")
	await _cross(timer)
	_check("the other way round", timer.running and not ice.running and not ice.can_restart(), "")
	car._place_at(Transform3D(Basis(), Vector3(0, 1, 0)))
	await _wait(5)
	_check("a new attempt is offered", timer.can_restart() and not ice.can_restart(), "")
	await _press("restart_run")
	await _wait(60)
	var place := gates[0].to_local(car.global_position)
	_check("the car waits before the start", place.z < -7.0 and place.z > -11.0 and absf(place.x) < 1.0
			and car.linear_velocity.length() < 0.5 and car.global_basis.y.y > 0.95, str(place.snappedf(0.1)))
	var map: Minimap = current_scene.find_child("Minimap", true, false)
	_check("both starts are on the minimap", map._places.has(gates[0]) and map._places.has(ice._gates[0]), "")
	_check("records in files of their own", timer._path() != ice._path(), timer._path())


func _start(which: LapTimer) -> void:
	result.clear()
	result.ghost = 0
	which.running = false
	var start := which._gates[0].global_transform
	car._place_at(Transform3D(start.basis, start * Vector3(0, 1.2, -9)))
	await physics_frame


## Rolls over the start line.
func _cross(which: LapTimer) -> void:
	await _start(which)
	var start := which._gates[0].global_transform
	car._place_at(Transform3D(start.basis, start * Vector3(0, 0.8, -4)))
	car.linear_velocity = start.basis.z * 10.0
	await _wait(40)


## Returns the time, or INF. Brakes for the bends as `daring` says.
func _drive(daring: float, cut := Vector2i(-1, -1), cut_speed := 12.0) -> float:
	await _start(timer)
	var frames := 0
	var index := 15
	while frames < 60 * 120 and not result.has("time") and not result.has("cancelled"):
		await physics_frame
		frames += 1
		for action in PEDALS:
			Input.action_release(action)
		var here := car.global_position
		var speed := car.linear_velocity.length()
		if index >= cut.x and index < cut.y:
			# Until close to the other end of the short cut.
			if here.distance_to(points[cut.y]) < 9.0:
				index = cut.y
		else:
			var nearest := INF
			var from := index
			for j in range(from, mini(from + 12, points.size())):
				var distance := points[j].distance_to(here)
				if distance < nearest:
					nearest = distance
					index = j
		var cutting := index >= cut.x and index < cut.y
		var goal := points[cut.y] if cutting else points[mini(index + 3 + int(speed * 0.2), points.size() - 1)]
		var limit := cut_speed if cutting else INF
		if not cutting:
			for j in range(index, mini(index + 50, points.size())):
				limit = minf(limit, sqrt(bends[j] * bends[j] * daring + 2.0 * BRAKING * 2.0 * maxi(j - index - 2, 0)))
		var local := car.to_local(goal)
		var angle := atan2(local.x, local.z)
		if absf(angle) > 0.02:
			Input.action_press("steer_left" if angle > 0.0 else "steer_right", clampf(absf(angle) * 3.0, 0.0, 1.0))
		if speed < limit:
			Input.action_press("accelerate")
		elif speed > limit + 1.0:
			Input.action_press("brake_reverse")
		if timer.running and (timer.get_node("Ghost") as GhostCar).visible:
			result.ghost += 1
		if pictures and frames % 240 == 30:
			await process_frame
			root.get_texture().get_image().save_png("%s/road_%d_%04d.png" % [pictures, car.selected, frames])
	for action in PEDALS:
		Input.action_release(action)
	return result.get("time", INF)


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
