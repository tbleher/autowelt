extends SceneTree
## Drives through the tunnel in the hills in both directions and at several speeds,
## into its walls, over its entrance, and rolls the ball through. Run it like the
## drive test.

var car: Car
var tunnel: Tunnel
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	car = get_first_node_in_group("player")
	tunnel = root.find_children("*", "Tunnel", true, false)[0]
	var camera: FollowCamera = root.find_children("*", "FollowCamera", true, false)[0]
	var half := tunnel.length / 2.0

	for vehicle in car.vehicles.size():
		car.select_vehicle(vehicle)
		for end: float in [-1.0, 1.0]:
			var result := await _drive(Vector3(0, 0.6, -end * (half + 22.0)), end, 0.0, 14.0, camera)
			_check("%s %s" % [car.spec.display_name, "there" if end > 0.0 else "back"],
					result.through and result.lowest > -0.4 and result.highest < 1.2 and result.upright > 0.9 and result.camera_out == 0, result)
	car.select_vehicle(0)
	for angle: float in [12.0, 30.0, 60.0]:
		var result := await _drive(Vector3(0, 0.6, -half + 10.0), 1.0, angle, 4.0, camera, 20.0)
		_check("into the wall at %d degrees" % angle, result.widest < tunnel.width / 2.0 and result.lowest > -0.4 and result.camera_out == 0, result)

	# From the hill over the entrance and down onto the way in.
	var start := tunnel.global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -half + 16))
	var terrain: Terrain3D = root.find_children("*", "Terrain3D", true, false)[0]
	start.origin.y = terrain.data.get_height(start.origin) + 1.0
	car._place_at(start)
	Input.action_press("accelerate")
	await _wait(4.5)
	Input.action_release("accelerate")
	var place := tunnel.to_local(car.global_position)
	_check("over the entrance", place.y > -0.5 and place.z < -half, "ends at %s, upright %.2f" % [place.snappedf(0.1), car.global_basis.y.y])

	var ball: KickBall = get_first_node_in_group("ball")
	ball.global_position = tunnel.to_global(Vector3(0, 1.2, -half - 6))
	ball.reset_physics_interpolation()
	ball.linear_velocity = tunnel.global_basis * Vector3(0.3, 0, 30)
	await _wait(14.0)
	place = tunnel.to_local(ball.global_position)
	_check("ball", place.z > half * 0.3 and place.y > 0.5, "rolled to %s" % place.snappedf(0.1))
	print("FAIL tunnel" if failed else "PASS tunnel")
	quit()


## Holds the pedal down from a place in the tunnel's own space; straight ahead unless
## an angle is given.
func _drive(from: Vector3, way: float, angle: float, seconds: float, camera: FollowCamera, speed := 0.0) -> Dictionary:
	var turn := (0.0 if way > 0.0 else PI) + deg_to_rad(angle)
	car._place_at(tunnel.global_transform * Transform3D(Basis(Vector3.UP, turn), from))
	camera.snap()
	await _wait(0.5)
	car.linear_velocity = car.global_basis.z * speed
	var result := {through = false, lowest = INF, highest = -INF, widest = 0.0, upright = 1.0, speed = 0.0, camera_out = 0}
	Input.action_press("accelerate")
	for i in roundi(seconds * 60.0):
		await physics_frame
		var place := tunnel.to_local(car.global_position)
		if absf(place.z) < tunnel.length / 2.0:
			result.lowest = minf(result.lowest, place.y)
			result.highest = maxf(result.highest, place.y)
			result.widest = maxf(result.widest, absf(place.x))
			result.upright = minf(result.upright, car.global_basis.y.y)
			result.speed = maxf(result.speed, car.get_speed_kmh())
			var eye := tunnel.to_local(camera.global_position)
			if absf(eye.z) < tunnel.length / 2.0 - 1.0 and (absf(eye.x) > tunnel.width / 2.0 or eye.y > tunnel.height or eye.y < 0.0):
				result.camera_out += 1
		elif place.z * way > 0.0:
			result.through = true
			if place.z * way > tunnel.length / 2.0 + 12.0:
				break
	Input.action_release("accelerate")
	return result


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		await physics_frame


func _check(what: String, good: bool, details: Variant) -> void:
	failed = failed or not good
	if details is Dictionary:
		details = "height %.2f to %.2f m, up to %.1f m from the middle, %.0f km/h, upright %.2f, camera outside %d frames" % [
				details.lowest, details.highest, details.widest, details.speed, details.upright, details.camera_out]
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, details])
