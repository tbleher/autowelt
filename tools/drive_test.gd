extends SceneTree
## Drives a route automatically and reports how it went. Usage:
##   godot --headless --fixed-fps 60 --path . -s tools/drive_test.gd -- track
## Routes: track (closed loop), road (from junction to junction), mountain (up to the
## summit; tools/mountain_test.gd drives down the ice run), race, town,
## savanna (over the bridge), dinos and volcano (up to the rim) in the Dino-Savanne, city, tokyo and circuit (closed loops in the other levels).
## Add car=4 to drive another model (numbered like the keys).
## Add siren to switch it on and to keep the traffic, which must make way.
## With a folder as second argument and a display, it also saves screenshots.
## In a level with a LapTimer it drives two laps and a bit: both must be timed,
## and in the second the ghost car must follow the first one.

const PEDALS: Array[String] = ["accelerate", "brake_reverse", "steer_left", "steer_right"]
const LEVELS: Dictionary[String, int] = {"race": 1, "town": 2, "city": 3, "tokyo": 4, "circuit": 5, "savanna": 6, "dinos": 6, "volcano": 6}  # others: hills
const CRUISE_SPEED := 16.0
const TOWN_SPEED := 10.0  # tight corners
const TIME_LIMIT := 60 * 180

var _car: Car
var _cruise_speed := CRUISE_SPEED


func _initialize() -> void:
	change_scene_to_file("res://root.tscn")
	_run()


func _run() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var model := 1
	for arg: String in args.duplicate():
		if arg.begins_with("car="):
			model = arg.trim_prefix("car=").to_int()
			args.erase(arg)
	var siren := args.has("siren")
	args.erase("siren")
	var route: String = args[0] if args.size() > 0 else "track"
	var shots: String = args[1] if args.size() > 1 else ""
	var folder: String = (get_script() as Script).resource_path.get_base_dir()
	var routes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder + "/routes.json"))
	var points: Array[Vector3] = []
	for p: Array in routes[route]:
		points.append(Vector3(p[0], p[1], p[2]))
	var closed := route not in ["road", "mountain", "savanna", "dinos", "volcano"]
	_cruise_speed = TOWN_SPEED if route in ["town", "city", "tokyo", "mountain", "volcano"] else CRUISE_SPEED

	for i in 60:
		await physics_frame
	if LEVELS.has(route):
		await (current_scene as Game).change_level(LEVELS[route])
		# This drive follows the middle of the road; traffic_test.gd looks at traffic.
		# In the Dino-Savanne some animals attack cars; savanna_animals_test.gd looks at them.
		var animals := current_scene.get_node_or_null("World/Animals")
		if animals:
			animals.free()
		var traffic := current_scene.get_node_or_null("World/Traffic")
		if traffic and not siren:
			traffic.free()
	_car = current_scene.get_node("Car")
	_car.select_vehicle(model - 1)
	if siren:
		_car._siren.active = true
		_car.get_node("Model/BlueLights").active = true
	var first := 0 if closed else 3
	var ahead := points[first + 3] - points[first]
	_car._place_at(Transform3D(Basis(Vector3.UP, atan2(ahead.x, ahead.z)), points[first] + Vector3.UP * 0.6))

	var goal := points.size() if closed else points.size() - 14
	var lap_timer: LapTimer = null
	for node in current_scene.find_children("*", "Node3D", true, false):
		if node is LapTimer and not node.one_way:
			lap_timer = node
	var laps: Array[float] = []  # an array, because lambdas copy plain values
	var ghost_seen := 0
	var ghost_apart := 0.0
	if lap_timer:
		lap_timer.save_dir = ""
		lap_timer.best = null
		lap_timer.lap_finished.connect(func(time: float, _record: bool) -> void: laps.append(time))
		goal += points.size() + 15  # once more, and 30 m: over the finish line again
	var index := first
	var frames := 0
	var max_offset := 0.0
	var min_upright := 1.0
	var hits := 0
	var last_speed := 0.0
	var grounds := {}
	while index < goal and frames < TIME_LIMIT:
		await physics_frame
		frames += 1
		var here := _car.global_position
		var nearest := INF
		var start := index
		for j in range(start, start + 8):
			var distance := _flat(_point(points, j, closed)).distance_to(_flat(here))
			if distance < nearest:
				nearest = distance
				index = j
		max_offset = maxf(max_offset, nearest)
		min_upright = minf(min_upright, _car.global_basis.y.y)
		var speed := _car.linear_velocity.length()
		if last_speed - speed > 2.0:
			hits += 1
			print("Hit something at ", here.round())
		last_speed = speed
		var ghost := lap_timer.get_node("Ghost") as GhostCar if lap_timer else null
		if ghost and laps.size() == 1 and ghost.visible:
			ghost_seen += 1
			ghost_apart = maxf(ghost_apart, ghost.global_position.distance_to(_car.global_position))
		for wheel in (_car.get_node("WheelGround") as WheelGround).wheels:
			if wheel.touching:
				grounds[WheelGround.Ground.find_key(wheel.ground)] = true
		_steer_towards(_point(points, index + 4 + int(speed * 0.25), closed), speed)
		if shots and frames % 600 == 0:
			await process_frame
			root.get_texture().get_image().save_png("%s/%s_%04d.png" % [shots, route, frames])

	var passed := index >= goal and hits == 0 and max_offset < 4.0 and min_upright > 0.8
	var lap := ""
	if lap_timer:
		# The same line twice: the ghost must stay close, though faded out when closer than fade_distance.
		passed = passed and laps.size() == 2 and ghost_seen > 600 and ghost_apart < 10.0
		lap = ", laps %s, ghost shown %.0f s, at most %.1f m away" % [
			", ".join(laps.map(LapTimer.format)), ghost_seen / 60.0, ghost_apart]
	print("%s %s: %.0f s, point %d/%d, max offset %.1f m, hits %d, min upright %.2f, grounds %s%s" % [
		"PASS" if passed else "FAIL", route, frames / 60.0, index, goal, max_offset, hits, min_upright, grounds.keys(), lap])
	quit(0 if passed else 1)


func _point(points: Array[Vector3], index: int, closed: bool) -> Vector3:
	return points[index % points.size()] if closed else points[mini(index, points.size() - 1)]


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _steer_towards(target: Vector3, speed: float) -> void:
	for action in PEDALS:
		Input.action_release(action)
	var local := _car.to_local(target)
	var angle := atan2(local.x, local.z)
	if absf(angle) > 0.02:
		Input.action_press("steer_left" if angle > 0.0 else "steer_right", clampf(absf(angle) * 3.0, 0.0, 1.0))
	if speed < _cruise_speed:
		Input.action_press("accelerate")
