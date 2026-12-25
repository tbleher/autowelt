extends SceneTree
## Tests the ferry in the test area: each vehicle drives on, is carried over without sliding,
## drives off, and is fetched again, also when it drove on right up to the front flap; pushing against the flap and a rescue on the way.
## Run it like the drive test. `-- 1 2 3` tests only those vehicles, `savanna` the ferry
## in the Dino-Savanne.

var car: Car
var ferry: Ferry
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	var game: Game = current_scene
	var args := Array(OS.get_cmdline_user_args())
	await game.change_level(6 if args.has("savanna") else game.levels.size() - 1)
	args.erase("savanna")
	await create_timer(1.0).timeout
	ferry = game.find_child("Ferry", true, false)
	car = get_first_node_in_group("player")
	var some := args.map(func(a: String) -> int: return int(a) - 1)
	for index in car.vehicles.size() if some.is_empty() else 0:
		some.append(index)
	for index: int in some:
		car.select_vehicle(index)
		await _cross(-1.0 if ferry.side < 0.0 else 1.0, false)
		await _cross(-1.0 if ferry.side < 0.0 else 1.0, true)
	await _misbehave()
	print("FAIL ferry" if failed else "PASS ferry")
	quit()


## With `to_the_flap` it does not stop in the middle, but drives on until the front flap stops it.
func _cross(from: float, to_the_flap: bool) -> void:
	var title := car.spec.display_name + (" at the front flap" if to_the_flap else "")
	_put(from, 22.0)
	var aboard := await _drive_until(from, func() -> bool: return absf(ferry.get_raft().to_local(car.global_position).z) < 1.0, 15.0)
	if to_the_flap:
		# Against the flap it bounces back a little, so the accelerator stays down for a while.
		Input.action_press("accelerate")
		await create_timer(2.0).timeout
		Input.action_release("accelerate")
	aboard = aboard and (ferry.phase == Ferry.Phase.CROSSING or await _stop_and_wait(Ferry.Phase.CROSSING, 6.0))
	var start := ferry.get_raft().to_local(car.global_position)
	var time := 0.0
	var worst := 0.0
	var upright := 1.0
	while ferry.phase == Ferry.Phase.CROSSING and time < 40.0:
		await physics_frame
		time += 1.0 / 60.0
		worst = maxf(worst, ferry.get_raft().to_local(car.global_position).distance_to(start))
		upright = minf(upright, car.global_basis.y.y)
	_check(title + " is carried over", aboard and ferry.side == -from and worst < 0.3 and upright > 0.98,
			"%.0f s, slid %.2f m" % [time, worst])
	await _stop_and_wait(Ferry.Phase.WAITING, 4.0)
	var off := await _drive_until(from, func() -> bool: return ferry.to_local(car.global_position).z * -from > ferry.width / 2.0 + 14.0, 15.0)
	_check(title + " drives off", off and car.global_basis.y.y > 0.9, "")


func _misbehave() -> void:
	car.select_vehicle(0)
	# Waiting on the other side calls the ferry.
	var other := -ferry.side
	_put(other, 12.0)
	var came := await _stop_and_wait(Ferry.Phase.CROSSING, 6.0)
	while ferry.phase != Ferry.Phase.WAITING:
		await physics_frame
	_check("comes when called", came and ferry.side == other, "")
	await create_timer(3.0).timeout
	_check("then waits", ferry.phase == Ferry.Phase.WAITING, "")
	# Full throttle against the flap during the crossing, then a rescue.
	await _drive_until(other, func() -> bool: return absf(ferry.get_raft().to_local(car.global_position).z) < 1.0, 15.0)
	await _stop_and_wait(Ferry.Phase.CROSSING, 6.0)
	Input.action_press("accelerate")
	var stayed := true
	for i in 60 * 5:
		await physics_frame
		stayed = stayed and ferry.is_aboard(car)
	Input.action_release("accelerate")
	_check("the flap holds the car", stayed and ferry.phase == Ferry.Phase.CROSSING, "")
	Input.action_press("reset_car")
	await physics_frame
	await physics_frame
	Input.action_release("reset_car")
	await create_timer(1.0).timeout
	var at := ferry.to_local(car.global_position)
	_check("rescue leads ashore", absf(at.z) > ferry.width / 2.0 - 1.0 or absf(at.x) > 5.0, "%s" % at)


## Facing the ferry, on the given side, so many metres before the end of the landing.
func _put(side: float, distance: float) -> void:
	var place := ferry.to_global(Vector3(0, 0, side * (ferry.width / 2.0 + distance)))
	var query := PhysicsRayQueryParameters3D.create(place + Vector3.UP * 30.0, place + Vector3.DOWN * 5.0, 1)
	var hit := car.get_world_3d().direct_space_state.intersect_ray(query)
	place.y = (hit.position.y if hit else 0.0) + 0.6
	car.start_again_at(Transform3D(ferry.global_basis * Basis(Vector3.UP, PI if side > 0.0 else 0.0), place))


func _drive_until(from: float, done: Callable, limit: float) -> bool:
	var ok := false
	for i in int(limit * 60.0):
		var speed := car.get_speed_kmh()
		_press("accelerate", speed < 14.0)
		var x := ferry.to_local(car.global_position).x * from
		var heading := (ferry.global_basis.inverse() * car.global_basis.z).x * from
		var turn := -x * 0.15 - heading * 1.5
		_press("steer_left", turn < -0.03)
		_press("steer_right", turn > 0.03)
		await physics_frame
		if done.call():
			ok = true
			break
	for action: String in ["accelerate", "steer_left", "steer_right"]:
		_press(action, false)
	return ok


func _stop_and_wait(phase: Ferry.Phase, limit: float) -> bool:
	for i in int(limit * 60.0):
		_press("brake_reverse", car.get_forward_speed() > 0.8)
		await physics_frame
		if ferry.phase == phase:
			_press("brake_reverse", false)
			return true
	_press("brake_reverse", false)
	return false


func _press(action: String, down: bool) -> void:
	if down:
		Input.action_press(action)
	else:
		Input.action_release(action)


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "FAIL", what, detail])
