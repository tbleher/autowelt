extends SceneTree
## Tests the car wash in the town: every vehicle drives in from the road, through the hall
## and back to the road, both ways, without getting stuck, and comes out clean. Beside the
## hall nothing is washed, and the machine stops when the car has gone.
##   $G --headless --fixed-fps 60 --path . -s tools/car_wash_test.gd
## Add numbers to test only those vehicles (numbered like the keys): -- 1 2 3 4

## From the road through the hall to the road, in the car wash's space.
const WAY: Array[Vector3] = [Vector3(20.4, 0, 28), Vector3(17, 0, 19.5), Vector3(9, 0, 17.5), Vector3(2, 0, 14.5),
	Vector3(0, 0, 9), Vector3(0, 0, 0), Vector3(0, 0, -9), Vector3(3, 0, -15.5), Vector3(10, 0, -18)]

var car: Car
var dirt: CarDirt
var wash: CarWash
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	var game := current_scene as Game
	await game.change_level(2)
	game.get_node("World/Traffic").free()
	car = game.get_node("Car")
	dirt = car.get_node("CarDirt")
	wash = current_scene.find_children("*", "CarWash", true, false)[0]
	for beside: Vector3 in [Vector3(6, 0.5, 0), Vector3(0, 0.5, 12), Vector3(0, 7, 0)]:
		_check("no washing at %s" % beside, wash.shower(wash.global_transform * beside) == 0.0, "")

	var chosen := Array(OS.get_cmdline_user_args()).map(func(arg: String) -> int: return arg.to_int() - 1)
	for vehicle in car.vehicles.size():
		if not chosen.is_empty() and vehicle not in chosen:
			continue
		car.select_vehicle(vehicle)
		for back: bool in [false, true]:
			var way: Array[Vector3] = WAY.duplicate()
			if back:
				for i in way.size():
					way[i].z = -way[i].z
			dirt.amount = 1.0
			var first := wash.global_transform * way[0]
			car._place_at(Transform3D(Basis(Vector3.UP, atan2(way[1].x - way[0].x, way[1].z - way[0].z)),
					first + Vector3.UP * 0.6))
			for i in 30:
				await physics_frame
			var time := 0
			var reached := true
			for i in range(1, way.size()):
				var took := await _drive_to(way[i], 12.0, 12.0)
				time += maxi(took, 0)
				if took < 0:
					reached = false
					break
			_check("%s %s" % [car.spec.display_name, "southwards" if back else "northwards"],
					reached and dirt.amount < 0.05,
					"%s, dirt %.2f, %.1f s" % [wash.to_local(car.global_position), dirt.amount, time / 60.0])
	for i in 120:
		await physics_frame
	_check("machine stops", wash._power == 0.0 and not wash._water[0].emitting, "")
	print("FAIL car wash" if failed else "PASS car wash")
	quit(1 if failed else 0)


## Drives to a place in the car wash's space. Returns the physics steps it took, or -1.
func _drive_to(at: Vector3, speed_kmh: float, seconds: float) -> int:
	var target := wash.global_transform * at
	var result := -1
	for i in int(seconds * 60.0):
		await physics_frame
		var ahead := car.to_local(target)
		ahead.y = 0.0
		if ahead.length() < 2.0:
			result = i
			break
		var turn := atan2(ahead.x, ahead.z)
		Input.action_press("steer_left" if turn > 0.0 else "steer_right", clampf(absf(turn) * 2.0, 0.0, 1.0))
		Input.action_release("steer_right" if turn > 0.0 else "steer_left")
		if car.get_speed_kmh() < speed_kmh:
			Input.action_press("accelerate", 0.7)
		else:
			Input.action_release("accelerate")
	for action: String in ["accelerate", "steer_left", "steer_right"]:
		Input.action_release(action)
	return result


func _check(what: String, good: bool, details: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, details])
