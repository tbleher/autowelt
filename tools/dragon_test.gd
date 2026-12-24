extends SceneTree
## Tests the little dragon behind the volcano: a car gets there from the road and back, it runs along with a
## slow car and sneezes fire, and sleeps at night without sneezing. Run it like the drive test.
## "way" or "dragon" tests only that. With "pictures=<folder>" (needs a GPU, without --headless) it only
## saves what the dragon looks like.

## From the road east of the bridge, through the jungle and along the foot of the cliffs.
const WAY: Array[Vector2] = [Vector2(72, -300), Vector2(88, -316), Vector2(104, -332), Vector2(116, -353), Vector2(132, -359),
	Vector2(148, -372), Vector2(160, -388), Vector2(172, -404), Vector2(188, -416), Vector2(204, -420), Vector2(220, -420),
	Vector2(236, -424), Vector2(252, -424), Vector2(268, -424), Vector2(284, -420), Vector2(300, -424), Vector2(316, -424),
	Vector2(332, -424), Vector2(348, -420), Vector2(364, -412), Vector2(380, -408), Vector2(396, -400)]

var car: Car
var game: Game
var dragon: Animal
var sneezing: DragonSneeze
var terrain: Terrain3D
var pictures := ""
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	var parts := OS.get_cmdline_user_args()
	for arg in parts:
		if arg.begins_with("pictures="):
			pictures = arg.get_slice("=", 1)
	seed(5)
	change_scene_to_file("res://root.tscn")
	await create_timer(0.5).timeout
	game = current_scene
	await game.change_level(6)
	car = get_first_node_in_group("player")
	terrain = game.find_children("*", "Terrain3D", true, false)[0]
	dragon = (game.find_child("Dragon", true, false) as AnimalHerd).get_members()[0]
	sneezing = dragon.find_children("*", "DragonSneeze", true, false)[0]
	await _wait(0.5)
	if pictures:
		await _take_pictures()
		quit()
		return
	if parts.is_empty() or "way" in parts:
		await _test_way(WAY, "a car gets there from the road")
		var back := WAY.duplicate()
		back.reverse()
		await _test_way(back, "and back")
	if parts.is_empty() or "dragon" in parts:
		await _test_dragon()
	print("FAIL dragon" if failed else "PASS dragon")
	quit(1 if failed else 0)


func _test_way(way: Array[Vector2], what: String) -> void:
	_put(Vector3(way[0].x, 0, way[0].y), Vector3(way[1].x, 0, way[1].y))
	var next := 1
	var time := 0.0
	while next < way.size() and time < 90.0:
		await physics_frame
		time += 1.0 / 60.0
		var side := car.to_local(Vector3(way[next].x, car.global_position.y, way[next].y))
		if Vector2(side.x, side.z).length() < 6.0:
			next += 1
		_steer(side.x)
		var slow := car.linear_velocity.length() < 8.0
		Input.action_press("accelerate", 0.7 if slow else 0.0)
	Input.action_release("accelerate")
	_steer(0.0)
	_check(what, next == way.size(), "place %d of %d after %.0f s" % [next, way.size(), time])


func _test_dragon() -> void:
	# Slowly past it.
	var place := dragon.global_position
	_put(place + Vector3(-14, 0, 12), place + Vector3(14, 0, 12))
	var chased := false
	var fire := false
	var sneezes := 0
	var was := false
	for i in 60 * 30:
		if i < 60 * 4:
			car.linear_velocity = Vector3(3.0, car.linear_velocity.y, 0.0)
		await physics_frame
		chased = chased or dragon.state == Animal.State.CHASE
		fire = fire or sneezing._fire.emitting
		if sneezing.is_sneezing() and not was:
			sneezes += 1
		was = sneezing.is_sneezing()
	_check("it runs along with a slow car", chased, "")
	_check("it sneezes fire now and then", fire and sneezes >= 2 and sneezes <= 6, "%d times in 30 s" % sneezes)
	_check("it is not thrown or lost", dragon.global_position.distance_to(dragon.home) < 60.0, "%.0f m from home" % dragon.global_position.distance_to(dragon.home))

	# At night, found asleep.
	_put(Vector3(-130, 0, 60), Vector3.ZERO)
	game.time_of_day.hour = 23.0
	await _wait(1.0)
	_put(dragon.global_position + Vector3(-18, 0, 0), dragon.global_position)
	car.held = true
	car.freeze = true
	sneezes = 0
	for i in 60 * 14:
		await physics_frame
		sneezes += int(sneezing.is_sneezing())
	_check("it sleeps at night, its gem glowing", dragon.state == Animal.State.SLEEP and sneezes == 0 and sneezing._light.visible, Animal.State.keys()[dragon.state])


func _take_pictures() -> void:
	_put(dragon.global_position + Vector3(-14, 0, 6), dragon.global_position)
	car.freeze = true
	dragon._stand(Animal.State.WATCH, "Idle", 60.0)
	await _wait(1.5)
	await _picture("standing", Vector3(1.8, 1.4, 3.2))
	sneezing.sneeze()
	await _wait(0.88)
	await _picture("inhaling", Vector3(3.4, 1.2, 1.6))
	await _wait(0.42)
	await _picture("fire", Vector3(4.0, 1.2, 1.8))
	await _wait(1.0)
	dragon.set_physics_process(false)
	dragon._player.play("Gallop")
	dragon._player.advance(0.12)
	await _picture("running", Vector3(3.4, 1.0, 1.0))
	dragon.set_physics_process(true)
	game.time_of_day.hour = 23.0
	car.global_position += Vector3(-300, 0, 0)
	await _wait(1.0)
	await _picture("asleep", Vector3(2.4, 1.4, 3.0))
	await _picture("place", Vector3(-14, 6, 14))


func _picture(what: String, from: Vector3) -> void:
	var usual := root.get_camera_3d()
	var camera := Camera3D.new()
	current_scene.add_child(camera)
	camera.look_at_from_position(dragon.global_position + dragon.global_basis.orthonormalized() * from, dragon.global_position + Vector3.UP * 0.8)
	camera.fov = 50.0
	camera.make_current()
	paused = true
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/dragon_%s.png" % [pictures, what])
	paused = false
	usual.make_current()
	camera.queue_free()


func _steer(side: float) -> void:
	Input.action_press("steer_left" if side > 0.0 else "steer_right", clampf(absf(side) / 6.0, 0.0, 1.0))
	Input.action_release("steer_right" if side > 0.0 else "steer_left")


func _put(place: Vector3, look_at: Vector3) -> void:
	place.y = terrain.data.get_height(place) + 0.6
	car.start_again_at(Transform3D(Basis.looking_at(((look_at - place) * Vector3(1, 0, 1)).normalized(), Vector3.UP, true), place))


func _wait(seconds: float) -> void:
	for i in roundi(seconds * 60.0):
		await physics_frame


func _check(what: String, good: bool, detail: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, detail])
