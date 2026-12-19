extends SceneTree
## Slides every vehicle down the ice run of the mountain in the hills: steering, then
## hands off. Then tries to drive up the run, which must fail, and to leave the map
## from the summit. Run it like the drive test, which drives up the road.

var car: Car
var run: Array[Vector3] = []
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	var folder: String = (get_script() as Script).resource_path.get_base_dir()
	for p: Array in JSON.parse_string(FileAccess.get_file_as_string(folder + "/routes.json")).run:
		run.append(Vector3(p[0], p[1], p[2]))
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	car = get_first_node_in_group("player")
	for steer: bool in [true, false]:
		for vehicle in car.vehicles.size():
			car.select_vehicle(vehicle)
			await _slide(steer)
	for vehicle in car.vehicles.size():
		car.select_vehicle(vehicle)
		await _climb()
	car.select_vehicle(7)
	for i in 16:
		await _escape(i * TAU / 16.0)
	print("FAIL mountain" if failed else "PASS mountain")
	quit()


func _slide(steer: bool) -> void:
	_put(8, 1.0, 5.0)
	var index := 8
	var top := 0.0
	var widest := 0.0
	var upright := 1.0
	var air := 0
	var flight := 0
	var time := 0.0
	var still := 0.0
	while index < run.size() - 12 and time < 120.0:
		await physics_frame
		time += 1.0 / 60.0
		index = _nearest(index)
		var speed := car.linear_velocity.length()
		top = maxf(top, speed * 3.6)
		upright = minf(upright, car.global_basis.y.y)
		widest = maxf(widest, _flat(run[index]).distance_to(_flat(car.global_position)))
		var touching: bool = car.get_node("WheelGround").wheels.any(func(w: WheelGround.WheelInfo) -> bool: return w.touching)
		flight = 0 if touching else flight + 1
		air = maxi(air, flight)
		_release()
		if steer:
			_steer(run[mini(index + 5 + int(speed * 0.25), run.size() - 1)])
		still = still + 1.0 / 60.0 if speed < 0.5 else 0.0
		if still > 2.0:
			break
	_release()
	var arrived := index >= run.size() - 12
	# Without steering, cars may leave the run or come to rest on the way.
	var good := arrived and widest < 12.0 and upright > 0.6 if steer else true
	failed = failed or not good
	print("%s %-13s %s: %s after %.0f s, up to %.0f km/h, %.1f m from the middle, upright %.2f, longest flight %.1f s" % [
			"ok  " if good else "BAD ", car.spec.display_name, "steering " if steer else "hands off",
			"down" if arrived else "point %d of %d" % [index, run.size()], time, top, widest, upright, air / 60.0])


func _climb() -> void:
	_put(run.size() - 15, -1.0, 25.0)
	var index := run.size() - 15
	var best := index
	for i in 60 * 25:
		await physics_frame
		for j in range(maxi(index - 8, 0), mini(index + 8, run.size())):
			if _flat(run[j]).distance_to(_flat(car.global_position)) < _flat(run[index]).distance_to(_flat(car.global_position)):
				index = j
		best = mini(best, index)
		_release()
		_steer(run[maxi(index - 8, 0)])
		Input.action_press("accelerate")
	_release()
	var good := run[best].y < 30.0
	failed = failed or not good
	print("%s %s drives up the run to a height of %.0f m" % ["ok  " if good else "BAD ", car.spec.display_name, run[best].y])


## Flat out from the summit in one direction.
func _escape(angle: float) -> void:
	car._place_at(Transform3D(Basis(Vector3.UP, angle), run[0] + Vector3.UP))
	await physics_frame
	var out := 0.0
	var lowest := INF
	for i in 60 * 30:
		await physics_frame
		Input.action_press("accelerate")
		var place := car.global_position
		out = maxf(out, maxf(absf(place.x), absf(place.z)))
		lowest = minf(lowest, place.y)
	_release()
	var good := out < 505.0 and lowest > -10.0
	failed = failed or not good
	if not good:
		print("BAD  towards %.0f degrees the car gets to %.0f m, lowest %.0f" % [rad_to_deg(angle), out, lowest])


func _put(index: int, way: float, speed: float) -> void:
	var ahead := (run[index + int(way) * 4] - run[index]).normalized()
	car._place_at(Transform3D(Basis(Vector3.UP, atan2(ahead.x, ahead.z)), run[index] + Vector3.UP * 0.7))
	car.linear_velocity = ahead * speed


func _nearest(from: int) -> int:
	var best := from
	for j in range(from, mini(from + 10, run.size())):
		if _flat(run[j]).distance_to(_flat(car.global_position)) < _flat(run[best]).distance_to(_flat(car.global_position)):
			best = j
	return best


func _steer(target: Vector3) -> void:
	var local := car.to_local(target)
	var angle := atan2(local.x, local.z)
	if absf(angle) > 0.02:
		Input.action_press("steer_left" if angle > 0.0 else "steer_right", clampf(absf(angle) * 3.0, 0.0, 1.0))


func _release() -> void:
	for action: String in ["accelerate", "brake_reverse", "steer_left", "steer_right"]:
		Input.action_release(action)


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)
