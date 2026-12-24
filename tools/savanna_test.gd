extends SceneTree
## Tries to leave the Dino-Savanne over the cliffs around it, at full speed in all directions
## with the fastest and the strongest vehicle, and to cross the river without ferry or bridge.

var car: Car
var data: Terrain3DData
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	var game: Game = current_scene
	await game.change_level(6)
	data = game.find_children("*", "Terrain3D", true, false)[0].data
	car = get_first_node_in_group("player")
	var farthest := 0.0
	var highest := 0.0
	for i in 48:
		car.select_vehicle([7, 5][i % 2])
		var angle := TAU * i / 48.0
		var way := Vector3(sin(angle), 0, cos(angle))
		var from := way * (330.0 / maxf(absf(way.x), absf(way.z)))
		if data.get_height(from) < 1.0 or data.get_height(from) > 30.0:
			continue
		_put(from, angle)
		Input.action_press("accelerate")
		await create_timer(11.0).timeout
		var at := car.global_position
		var out := maxf(absf(at.x), absf(at.z))
		if out > 490.0:
			print("     out at ", at.round())
		farthest = maxf(farthest, out)
		highest = maxf(highest, at.y - data.get_height(from))
	_check("nobody leaves the map", farthest < 490.0, "%.0f m from the middle at most, %.0f m up" % [farthest, highest])
	var crossed := 0
	for z: float in range(-250, 380, 45):
		car.select_vehicle(7 if crossed % 2 == 0 else 5)
		_put(Vector3(-105, 0, z), PI / 2.0)
		await create_timer(10.0).timeout
		if car.global_position.x > 60.0 and absf(z - 60.0) > 20.0:
			crossed += 1
			print("     crossed at z = ", z, ", now at ", car.global_position.round())
	_check("nobody jumps the river", crossed == 0, "")
	print("FAIL savanna" if failed else "PASS savanna")
	quit()


func _put(at: Vector3, angle: float) -> void:
	at.y = data.get_height(at) + 1.0
	car.start_again_at(Transform3D(Basis(Vector3.UP, angle), at))


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "FAIL", what, detail])
