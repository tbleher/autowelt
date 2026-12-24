extends SceneTree
## Tests the ibexes in the hills: they let a slow car come fairly close, run up to their ledge from a fast
## one, cannot be followed there, and come back down. Run it like the drive test.
## With "pictures=<folder>" (needs a GPU, without --headless) it also saves what they look like.

var car: Car
var herd: AnimalHerd
var terrain: Terrain3D
var pictures := ""
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("pictures="):
			pictures = arg.get_slice("=", 1)
	seed(3)
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	car = get_first_node_in_group("player")
	herd = current_scene.find_child("Ibexes", true, false)
	terrain = current_scene.find_children("*", "Terrain3D", true, false)[0]
	var ibexes := herd.get_members()
	var refuge := (herd.get_node(AnimalHerd.REFUGE) as Marker3D).global_position
	_check("the ledge is on the ground", absf(_height(refuge) - refuge.y) < 3.0, "%.1f m, marker %.1f m" % [_height(refuge), refuge.y])

	# A car standing at some distance does not disturb them.
	_put_car(herd.global_position + Vector3(-34, 0, -8), herd.global_position)
	await _wait(6.0)
	_check("calm beside a standing car", ibexes.all(func(a: Animal) -> bool: return a.is_awake_and_calm()), _states())
	await _picture("herd", ibexes[0], 6.0)
	ibexes[0]._stand(Animal.State.GRAZE, "Eating", 9.0)
	await _wait(1.0)
	await _picture("grazing", ibexes[0], 4.0)

	# Straight at them, and on after them up the ridge with the pedal down.
	_put_car(herd.global_position + Vector3(-8, 0, -45), herd.global_position)
	car.linear_velocity = car.global_basis.z * 14.0
	Input.action_press("accelerate")
	var seen := false
	var arrived := {}
	var car_top := 0.0
	for i in 60 * 35:
		await physics_frame
		var nearest := _nearest(ibexes)
		var side := car.to_local(nearest.global_position)
		Input.action_press("steer_left" if side.x > 0.0 else "steer_right", clampf(absf(side.x) / 10.0, 0.0, 1.0))
		Input.action_release("steer_right" if side.x > 0.0 else "steer_left")
		car_top = maxf(car_top, car.global_position.y)
		for ibex in ibexes:
			if ibex.global_position.distance_to(refuge) < 9.0:
				arrived[ibex] = true
			if pictures and not seen and ibex.state == Animal.State.FLEE and ibex.global_position.z > 415.0:
				seen = true
				await _picture("climbing", ibex, 5.0)
	for action: String in ["accelerate", "steer_left", "steer_right"]:
		Input.action_release(action)
	_check("all reach the ledge", arrived.size() == ibexes.size(), "%d of %d, %s" % [arrived.size(), ibexes.size(), _states()])
	_check("no car can follow", car_top < refuge.y - 6.0, "car up to %.0f m, ledge %.0f m" % [car_top, refuge.y])
	await _picture("ledge", _nearest(ibexes), 6.0)

	if pictures:
		(current_scene as Game).time_of_day.hour = 23.0
		_put_car(Vector3(100, 0, 100), Vector3.ZERO)
		await _wait(1.0)
		(current_scene as Game).time_of_day.hour = 12.0
		await _picture("asleep", ibexes[0], 4.0)
		print("Pictures saved, the rest is not tested")
		quit()
		return

	# Quiet again but near: they come down by themselves.
	_put_car(herd.global_position + Vector3(-34, 0, 2), herd.global_position)
	# Or it rolls down the hill, and they pause when it is far away.
	car.held = true
	car.freeze = true
	var back := -1.0
	for i in 60 * 240:
		await physics_frame
		if _all_home():
			back = i / 60.0
			break
	_check("they come back down", back > 0.0, "after %.0f s, %s" % [back, _states()])

	# The car leaves: they are home again once it is out of sight, without having walked.
	for ibex in ibexes:
		ibex._step_to(ibex.refuge)
		ibex._stand(Animal.State.WATCH, "Idle", 2.0)
	_put_car(Vector3(100, 0, 100), Vector3.ZERO)
	await _wait(1.0)
	_check("home when nobody sees them", _all_home(), _states())

	print("FAIL ibex" if failed else "PASS ibex")
	quit(1 if failed else 0)


func _all_home() -> bool:
	return herd.get_members().all(func(a: Animal) -> bool: return a._flat(a.global_position - herd.global_position).length() < herd.roam_radius * 1.3)


func _nearest(ibexes: Array[Animal]) -> Animal:
	var nearest := ibexes[0]
	for ibex in ibexes:
		if ibex.global_position.distance_to(car.global_position) < nearest.global_position.distance_to(car.global_position):
			nearest = ibex
	return nearest


func _states() -> String:
	return ", ".join(herd.get_members().map(func(a: Animal) -> String:
		return "%s (%.0f, %.0f, %.0f)" % [Animal.State.keys()[a.state], a.global_position.x, a.global_position.y, a.global_position.z]))


func _put_car(place: Vector3, look_at: Vector3) -> void:
	place.y = _height(place) + 0.6
	car.start_again_at(Transform3D(Basis.looking_at(((look_at - place) * Vector3(1, 0, 1)).normalized(), Vector3.UP, true), place))


func _height(at: Vector3) -> float:
	return terrain.data.get_height(at)


func _picture(what: String, of: Animal, away: float) -> void:
	if pictures.is_empty():
		return
	var usual := root.get_camera_3d()
	var camera := Camera3D.new()
	current_scene.add_child(camera)
	var middle := of.global_position + Vector3.UP * 0.8
	var from := middle + of.global_basis.x * away + Vector3.UP * away * 0.25
	from.y = maxf(from.y, _height(from) + 0.8)
	camera.look_at_from_position(from, middle)
	camera.fov = 50.0
	camera.make_current()
	paused = true
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/ibex_%s.png" % [pictures, what])
	paused = false
	usual.make_current()
	camera.queue_free()


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		await physics_frame


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, detail])
