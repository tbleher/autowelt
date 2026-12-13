extends SceneTree
## Watches the traffic in the town and reports crashes, red lights that were
## ignored, wheels on the pavement and cars that got stuck. Usage:
##   godot --headless --fixed-fps 60 --path . -s tools/traffic_test.gd
## Add minutes=10 for a longer run.

const PAVEMENT_HEIGHT := 0.09


func _initialize() -> void:
	change_scene_to_file("res://root.tscn")
	_run()


func _run() -> void:
	var minutes := 5
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("minutes="):
			minutes = arg.trim_prefix("minutes=").to_int()
	for i in 60:
		await physics_frame
	await (current_scene as Game).change_level(2)
	# Out of the way, or the cars would queue behind the player.
	var player := current_scene.get_node("Car") as Car
	player._place_at(Transform3D(Basis.IDENTITY, Vector3(-60, 0.5, 150)))
	await physics_frame
	await physics_frame

	var cars := get_nodes_in_group(TrafficCar.GROUP)
	var driven: Dictionary[Node, float] = {}
	var waiting: Dictionary[Node, float] = {}
	var longest: Dictionary[Node, float] = {}
	var entered: Dictionary[Node, bool] = {}
	var hits := 0
	var ignored := 0
	var pavement: Dictionary[String, int] = {}
	for i in minutes * 60 * 60:
		await physics_frame
		for car: TrafficCar in cars:
			var speed := car.linear_velocity.length()
			driven[car] = driven.get(car, 0.0) + speed / 60.0
			waiting[car] = 0.0 if speed > 0.5 else waiting.get(car, 0.0) + 1.0 / 60.0
			longest[car] = maxf(longest.get(car, 0.0), waiting[car])
			if car._shock > car.shock_time - 0.03:
				hits += 1
			if car._entered and not entered.get(car, false):
				if car._crossing.junction.get_signal(car._crossing.direction) == TrafficLight.Phase.RED:
					ignored += 1
			entered[car] = car._entered
			if i % 10 == 0 and _is_on_pavement(car):
				var place := "%s (%.0f, %.0f)" % [car.route.name, snappedf(car.position.x, 6), snappedf(car.position.z, 6)]
				pavement[place] = pavement.get(place, 0) + 1
	for car: TrafficCar in cars:
		print("%s/%s: %.1f km, longest wait %.0f s" % [car.route.name, car.model.resource_path.get_file(), driven[car] / 1000.0, longest[car]])
	var slowest: float = driven.values().min() / minutes
	var passed: bool = hits == 0 and ignored == 0 and pavement.is_empty() and longest.values().max() < 60.0 and slowest > 150.0
	print("%s traffic: %d cars, %d min, hits %d, red lights ignored %d, on pavement %s" % [
		"PASS" if passed else "FAIL", cars.size(), minutes, hits, ignored, pavement])
	quit(0 if passed else 1)


func _is_on_pavement(car: TrafficCar) -> bool:
	var space := car.get_world_3d().direct_space_state
	for wheel in car._wheels:
		var place := wheel.global_position
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(place + Vector3.UP * 0.2, place + Vector3.DOWN, 1))
		if hit and hit.position.y > PAVEMENT_HEIGHT:
			return true
	return false
