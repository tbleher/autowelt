extends SceneTree
## Vehicle lights: every vehicle has headlights and tail lights; at night they glow and the
## light cone shines, as the menu's setting says; braking lights the tail lights by day;
## the ghost car's copy has none. Also when the hills cast shadows (TerrainShade)
## and the town's street lamps are on.
## $G --headless --fixed-fps 60 --path . -s tools/lights_test.gd

const NOON := TimeOfDay.NOON

var failed := false


func _initialize() -> void:
	_run()


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s %s %s" % ["ok  " if ok else "BAD ", what, detail])
	failed = failed or not ok


func _run() -> void:
	var scene: Node = load("res://root.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	for i in 30:
		await process_frame
	var game := scene as Game
	var car := scene.get_node("Car") as Car
	for vehicle in car.vehicles.size():
		car.select_vehicle(vehicle)
		await process_frame
		var lights := _lights(car)
		var head := lights.get("_head") as MeshInstance3D
		var tail := lights.get("_tail") as MeshInstance3D
		_check("%s has lamps" % car.spec.display_name, head != null and tail != null
				and head.mesh.get_faces().size() > 0 and tail.mesh.get_faces().size() > 0)
	car.select_vehicle(0)
	await process_frame
	var lights := _lights(car)
	var beam := lights.get("_beam") as SpotLight3D
	var head := lights.get("_head") as MeshInstance3D
	var tail := lights.get("_tail") as MeshInstance3D

	await process_frame
	_check("off by day", not head.visible and not beam.visible and not tail.visible)
	game.time_of_day.hour = 23.0
	for mode in [CarLights.Mode.ON, CarLights.Mode.LAMPS, CarLights.Mode.OFF]:
		CarLights.mode = mode
		await process_frame
		var expected := [mode != CarLights.Mode.OFF, mode == CarLights.Mode.ON]
		_check("night, %s" % CarLights.MODE_NAMES[mode], head.visible == expected[0]
				and tail.visible == expected[0] and beam.visible == expected[1],
				"lamps %s, beam %s" % [head.visible, beam.visible])
	CarLights.mode = CarLights.Mode.ON
	game.time_of_day.hour = 13.0

	# The hills cast shadows only while the sun is low.
	var world := scene.get_node("World")
	for look: Array in [[19.0, true], [NOON, false], [7.5, true], [23.0, false]]:
		game.time_of_day.hour = look[0]
		var shade := world.get_node_or_null("TerrainShade") as TerrainShade
		_check("shadows of the hills at %s" % look[0], (shade != null and shade.visible) == look[1])
	game.time_of_day.hour = NOON

	# Braking by day lights the tail lights.
	car.linear_velocity = car.global_basis.z * 8.0
	await physics_frame
	Input.action_press("brake_reverse")
	for i in 5:
		await physics_frame
	await process_frame
	_check("braking lights the tail lights", tail.visible and not head.visible, "braking %.1f" % car.braking)
	Input.action_release("brake_reverse")

	var parts: Array[Node3D] = (car.get_node("Model") as CarModel).copy_model()
	var copied := parts[0].find_children("*", "", true, false).any(func(n: Node) -> bool: return n is CarLights)
	_check("the ghost's copy has no lights", not copied)
	_check("the car keeps its lights", _lights(car) != null)
	for part in parts:
		part.free()
	await _test_street_lights(game)
	print("FAIL lights" if failed else "PASS lights")
	quit(1 if failed else 0)


## The town's street lamps: on at night only, and for the browser's renderer the grounds are
## cut into pieces that few enough lamps reach, without leaving anything out.
func _test_street_lights(game: Game) -> void:
	await game.change_level(2)
	var lights := game.find_children("*", "StreetLights", true, false)[0] as StreetLights
	var lamps := game.find_children("LightCurved*", "Node3D", true, false).size()
	var spots := lights.find_children("*", "SpotLight3D", true, false).size()
	_check("every street lamp has a light", lamps > 0 and spots == lamps, "%d lamps, %d lights" % [lamps, spots])
	for look: Array in [[NOON, false], [19.0, false], [23.0, true]]:
		game.time_of_day.hour = look[0]
		await process_frame
		_check("street lamps at %s" % look[0], lights.visible == look[1])
	game.time_of_day.hour = NOON
	var grass := game.find_child("Grass", true, false) as MeshInstance3D
	var size := (grass.mesh as PlaneMesh).size
	var pieces := lights.split_grounds()
	var area := 0.0
	var most := 0
	for piece in pieces:
		var part := (piece.mesh as PlaneMesh).size
		if piece.get_parent() == grass:
			area += part.x * part.y
		most = maxi(most, lights._count_lights(piece, Rect2(-part / 2.0, part)))
	var town := game.get_node("World/Solid") as MeshGround
	var crowded := 0
	for part: MeshInstance3D in town.find_children("*", "MeshInstance3D", false, false):
		var box := part.global_transform * part.get_aabb()
		var near := lights._lights.filter(func(light: SpotLight3D) -> bool:
			var at := light.global_position
			return at.distance_to(at.clamp(box.position, box.end)) < light.spot_range).size()
		crowded = maxi(crowded, near)
	_check("few lamps reach each merged part of the town", crowded > 0 and crowded <= 7, "at most %d" % crowded)
	_check("grounds cut for the browser", is_equal_approx(area, size.x * size.y)
			and most <= StreetLights.LIGHTS_PER_GROUND, "%d pieces, at most %d lights" % [pieces.size(), most])


func _lights(car: Car) -> CarLights:
	for node in car.find_children("*", "", true, false):
		if node is CarLights:
			return node
	return null
