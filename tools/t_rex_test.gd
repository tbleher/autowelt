extends SceneTree
## Tests the T. rex in the test area: it catches a standing and a slow car, a fast one gets
## away, a car that drives into it bounces off, and no car tips over. Run it like the drive test.

const HOME := Vector3(-70, 0, 200)

var car: Car
var rex: Animal
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	var game: Game = current_scene
	for i in game.levels.size():
		if game.find_child("TRex", true, false):
			break
		var event := InputEventAction.new()
		event.action = "next_level"
		event.pressed = true
		Input.parse_input_event(event)
		await create_timer(0.7).timeout
	rex = (game.find_child("TRex", true, false) as AnimalHerd).get_members()[0]
	car = get_first_node_in_group("player")

	for speed: float in [0, 30, 45, 80]:
		_begin(Transform3D(Basis(), HOME + Vector3(0, 0.6, 14)))
		var caught := false
		var upright := 1.0
		for i in 60 * 14:
			_drive(speed)
			await physics_frame
			caught = caught or rex._player.current_animation == "Attack_Headbutt"
			upright = minf(upright, car.global_basis.y.y)
			if car.global_position.z > 285.0:
				break
		_check("car at %.0f km/h %s" % [speed, "gets away" if speed > 60.0 else "is caught"],
				caught == (speed < 60.0) and upright > 0.8, "upright %.2f" % upright)

	_begin(Transform3D(Basis(Vector3.UP, PI), HOME + Vector3(0, 0.6, 35)))
	rex._cooldown = 60.0
	var back := 0.0
	var stood := true
	for i in 60 * 5:
		_drive(70.0)
		await physics_frame
		back = maxf(back, car.linear_velocity.z)
		stood = stood and rex.state not in [Animal.State.THROWN, Animal.State.FLEE]
	_check("a car that drives into it bounces off", stood and back > 0.5, "%.1f m/s back" % back)
	print("FAIL t_rex" if failed else "PASS t_rex")
	quit()


func _begin(place: Transform3D) -> void:
	_drive(0.0)
	car.start_again_at(place)
	rex.global_position = HOME
	rex._heading = 0.0
	rex._speed = 0.0
	rex._cooldown = 0.0
	rex._stand(Animal.State.WATCH, "Idle", 1.0)


func _drive(speed: float) -> void:
	if car.get_speed_kmh() < speed:
		Input.action_press("accelerate")
	else:
		Input.action_release("accelerate")


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "FAIL", what, detail])
