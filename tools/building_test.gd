extends SceneTree
## Tests building in the test area. With the build mode, by touches: places each shape,
## moves one, makes it longer, turns it, undoes, removes, saves and loads. Then while
## driving: every vehicle over a wedge, a heavy block falls on the car (R gets it out),
## the car pushes a light block away and is stopped by a heavy one, the wheels tip a
## plank on a half cylinder, lost objects come back, and pushed ones are saved where
## they came to rest. Uses its own save folder, not the player's.
##   $G --headless --fixed-fps 60 --path . -s tools/building_test.gd

const STORAGE := "user://bauten_test"
const AREA := Vector3(100, 0, 0)

var game: Game
var car: Car
var building: Building
var build: BuildMode
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	_clear_storage()
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	game = current_scene as Game
	await _test_hill_rules()
	await _test_example()
	await game.change_level(game.levels.size() - 1)
	building = get_first_node_in_group(Building.GROUP)
	building.storage = STORAGE
	building.load_bauwerk()
	car = game.get_node("Car")
	build = game.get_node("HUD")._build
	car._place_at(Transform3D(Basis(), AREA + Vector3(0, 0.6, 0)))
	for i in 20:
		await physics_frame

	await _test_build_mode()
	await _test_bauwerke()
	await _test_driving()
	await _test_rescue()

	_clear_storage()
	print("FAIL building" if failed else "PASS building")
	quit()


## Where things may not stand in the hills: the tunnel, the timed downhills, the lake.
func _test_hill_rules() -> void:
	print("-- rules in the hills")
	var hills: Building = get_first_node_in_group(Building.GROUP)
	var probe := BuiltObject.new()
	probe.rebuild()
	var tunnel: Node3D = current_scene.find_children("Tunnel", "", true, false)[0]
	var at := tunnel.global_position + Vector3(0, 1, 0)
	_check("not in the tunnel", hills.check_place(probe, Transform3D(Basis(), at)) == "Nicht im Tunnel", "")
	for course: String in ["Downhill", "RoadDownhill"]:
		var gate: Node3D = current_scene.find_children(course, "", true, false)[0].get_node("Gate3")
		var problem := hills.check_place(probe, Transform3D(Basis(), gate.global_position + Vector3.UP))
		_check("not on " + course, problem == "Nicht auf der Abfahrt", problem)
	var lake: Water = get_first_node_in_group(Water.GROUP)
	var deep := Transform3D(Basis(), lake.global_position + Vector3(0, -0.3, 0))
	probe.fixed = false
	_check("movable not into the lake", hills.check_place(probe, deep) == "Ins Wasser nur feste Teile", "")
	probe.fixed = true
	_check("fixed into the lake", hills.check_place(probe, deep) == "", hills.check_place(probe, deep))
	probe.free()


## The example Bauwerk of the hills: it loads as a new Bauwerk, nothing moves by itself, and
## the hatchback gets through each of its three lanes.
func _test_example() -> void:
	print("-- example Bauwerk")
	var hills: Building = get_first_node_in_group(Building.GROUP)
	hills.storage = STORAGE
	hills.load_bauwerk()
	var hills_car: Car = current_scene.get_node("Car")
	_check("hills have an example", hills.has_example(), hills.get_example_path())
	_check("loads as a new Bauwerk", hills.add_example() and hills.bauwerk_name == Building.EXAMPLE_NAME
			and hills.get_objects().size() == 24, "%d parts" % hills.get_objects().size())
	for i in 180:
		await physics_frame
	var restless := 0
	for object in hills.get_objects():
		if not object.fixed and object.global_position.distance_to(object.home_position) > 0.1:
			restless += 1
	_check("nothing moves by itself", restless == 0, "%d parts moved" % restless)

	var lane := await _drive_lane(hills_car, 16.0, 40.0)
	_check("jumps lane", lane.reached and lane.up > 0.8 and lane.highest > 1.5,
			"%.1f m up, up %.2f" % [lane.highest, lane.up])
	lane = await _drive_lane(hills_car, 32.0, 25.0)
	_check("over the bridge", lane.reached and lane.up > 0.8 and lane.highest > 1.3,
			"%.1f m up, up %.2f" % [lane.highest, lane.up])
	var plank: BuiltObject = hills.get_objects().filter(func(o: BuiltObject) -> bool:
			return o.size == Vector3(3, 0.25, 9))[0]
	var near_end_down := plank.global_basis.z.y > 0.0
	var blocks := hills.get_objects().filter(func(o: BuiltObject) -> bool: return o.size == Vector3.ONE)
	lane = await _drive_lane(hills_car, 24.0, 20.0)
	var knocked := blocks.filter(func(o: BuiltObject) -> bool:
			return o.global_position.distance_to(o.home_position) > 0.5).size()
	_check("over the seesaw, which tips", lane.reached and near_end_down and plank.global_basis.z.y < 0.0,
			"plank's far end at %.2f" % plank.global_basis.z.y)
	_check("through the wall", knocked >= 4 and lane.up > 0.8, "%d of %d blocks knocked over" % [knocked, blocks.size()])
	hills.delete_current()
	hills_car._place_at(Transform3D(Basis(), Vector3(0, 0.6, 0)))


## Drives south (+Z) along a lane of the example from beside the start until past its end.
func _drive_lane(driver: Car, x: float, speed_kmh: float) -> Dictionary:
	_release()
	driver._place_at(Transform3D(Basis(), Vector3(x, 0.6, -6)))
	for i in 30:
		await physics_frame
	var level := driver.global_position.y
	var result := {"reached": false, "highest": 0.0, "up": 1.0}
	for i in 900:
		await physics_frame
		var ahead := driver.to_local(Vector3(x, 0, 60))
		var turn := atan2(ahead.x, ahead.z)
		Input.action_press("steer_left" if turn > 0.0 else "steer_right", clampf(absf(turn) * 2.0, 0.0, 1.0))
		Input.action_release("steer_right" if turn > 0.0 else "steer_left")
		if driver.get_speed_kmh() < speed_kmh:
			Input.action_press("accelerate", 0.8)
		else:
			Input.action_release("accelerate")
		result.highest = maxf(result.highest, driver.global_position.y - level)
		# Beyond the example's end, at about 45 m, stand trees.
		if driver.global_position.z > 42.0:
			result.reached = true
			break
	_release()
	for i in 60:
		await physics_frame
	result.up = driver.global_basis.y.y
	if not result.reached:
		print("    lane at x %.0f ended at z %.1f" % [x, driver.global_position.z])
	return result


func _test_build_mode() -> void:
	print("-- build mode")
	_check("available in the test area", build.is_available(), "")
	build.enter()
	_check("game paused", paused and build.active, "")
	for kind in BuiltObject.SHAPE_NAMES.size():
		build._focus = AREA + Vector3(kind * 8.0 - 16.0, 0.0, 20.0)
		build._yaw = 180.0
		build._process(0.0)
		build._choose_shape(kind)
		var problem: String = build._flash_text
		var objects := building.get_objects()
		var placed := objects.size() == kind + 1
		var bottom := INF
		if placed:
			var object: BuiltObject = objects.back()
			bottom = object.global_position.y - object.get_half_height(object.global_basis)
		_check("places a %s" % BuiltObject.SHAPE_NAMES[kind], placed and absf(bottom) < 0.05
				and build._selected == objects.back(), "problem '%s', bottom at %.2f" % [problem, bottom])

	# Chosen with the car in the middle of the view: it stands beside the car instead.
	var placed_before := building.get_objects().size()
	build._focus = car.global_position
	build._process(0.0)
	build._choose_shape(BuiltObject.Shape.BOX)
	var beside: BuiltObject = build._selected
	_check("a new part makes way for the car", building.get_objects().size() == placed_before + 1
			and beside != null and build._edit_problem == ""
			and building.check_place(beside, beside.global_transform) == "",
			"%s" % (beside.global_position - car.global_position if beside else Vector3.INF))
	_check("not right onto the car", beside != null and Vector2(beside.global_position.x - car.global_position.x,
			beside.global_position.z - car.global_position.z).length() > 1.5, "")
	build._undo()
	_check("undo takes a new part away", building.get_objects().size() == placed_before
			and build._selected == null, "")

	# The cuboid, moved by dragging it 3 m along X.
	var box := building.get_objects()[0]
	await _tap(_screen(box.global_position))
	_check("tap selects", build._selected == box, "")
	var from := box.global_position
	await _drag(_screen(from), _screen(from + Vector3(3, 0, 0)))
	var moved := box.global_position - from
	_check("drag moves it", absf(moved.x - 3.0) < 0.3 and absf(moved.z) < 0.3, "moved by %s" % moved)

	# Its +Z handle, dragged 2 m outwards: 2 m longer, the other end stays.
	var length := box.size.z
	var back_end := box.global_position.z - length / 2.0
	var handle := _find_handle(BuildMode.Handle.SIZE, 2, 1.0)
	await _drag(_screen(handle.at), _screen(handle.at + Vector3(0, 0, 2)))
	_check("handle makes it longer", is_equal_approx(box.size.z, length + 2.0)
			and absf(box.global_position.z - box.size.z / 2.0 - back_end) < 0.01,
			"length %.2f, back end moved by %.2f" % [box.size.z, box.global_position.z - box.size.z / 2.0 - back_end])

	# The ring's knob, dragged a quarter turn.
	var knob := _find_handle(BuildMode.Handle.TURN)
	var middle := box.global_position
	var ring: float = build._ring_radius()
	# A quarter turn from wherever the knob is: it may sit beside the part's front.
	var knob_angle := atan2(knob.at.x - middle.x, knob.at.z - middle.z) + PI / 2.0
	var turned_to := Vector3(middle.x + sin(knob_angle) * ring, knob.at.y, middle.z + cos(knob_angle) * ring)
	await _drag(_screen(knob.at), _screen(turned_to))
	_check("ring turns it", is_equal_approx(absf(box.home_yaw), 90.0), "yaw %.1f" % box.home_yaw)

	build._undo()
	box = build._selected
	_check("undo takes back the turn", box != null and is_zero_approx(box.home_yaw)
			and is_equal_approx(box.size.z, length + 2.0), "")

	# A movable cuboid through the car is not allowed.
	var probe := BuiltObject.new()
	probe.fixed = false
	probe.rebuild()
	var problem: String = building.check_place(probe, Transform3D(Basis(), car.global_position), true)
	probe.free()
	_check("not into the car", problem == "Stößt an das Auto", problem)

	await _tap(_screen(AREA + Vector3(0, 0, -30)))
	_check("tap on empty ground deselects", build._selected == null, "")

	var count := building.get_objects().size()
	await _tap(_screen(building.get_objects()[1].global_position))
	build._remove_selected()
	_check("removes", building.get_objects().size() == count - 1, "")
	build._undo()
	_check("undo brings it back", building.get_objects().size() == count, "")

	await _test_knob_free()
	await _test_narrow_screen()
	await _test_finger_and_mouse()
	await _test_upright()
	_test_hill()
	await _test_stacking()
	await _test_gravity()

	build.leave()
	_check("back to driving", not paused and not build.active, "")
	var saved := _saved_objects()
	_check("saved", saved.size() == count, "%d in the file" % saved.size())
	# Movable objects may still settle (gravity ran while building); saved again at rest.
	for i in 180:
		await physics_frame
	building.save()
	var before: Array = building._to_list()
	building.load_bauwerk()
	_check("loads the same", JSON.stringify(building._to_list()) == JSON.stringify(before), "")
	_check("current.txt", FileAccess.get_file_as_string(building.get_folder().path_join("current.txt")) == "1", "")


func _test_driving() -> void:
	print("-- driving")
	building.clear_all()
	var wedge := _make(BuiltObject.Shape.WEDGE, Vector3(5, 1.5, 6), BuiltObject.Stuff.WOOD, true, Vector3(0, 0, 30))
	for vehicle in car.vehicles.size():
		car.select_vehicle(vehicle)
		await _start(Vector3(0, 0, 8))
		var highest := -INF
		var reached := false
		for i in 600:
			await physics_frame
			_steer_to(AREA + Vector3(0, 0, 70), 45.0)
			highest = maxf(highest, car.global_position.y)
			if car.global_position.z > AREA.z + 60.0:
				reached = true
				break
		_release()
		for i in 60:
			await physics_frame
		_check("%s over the wedge" % car.spec.display_name, reached and highest > 1.5
				and car.global_basis.y.y > 0.8, "highest %.1f m, up %.2f" % [highest, car.global_basis.y.y])
	building.remove_object(wedge)

	# A low hill, 1 : 8, is driven over at medium speed without a jump or a bump that tips.
	var hill := _make(BuiltObject.Shape.HILL, Vector3(5, 0.75, 6), BuiltObject.Stuff.WOOD, true, Vector3(0, 0, 30))
	for vehicle in car.vehicles.size():
		car.select_vehicle(vehicle)
		await _start(Vector3(0, 0, 8))
		var level := car.global_position.y
		var highest := -INF
		var reached := false
		var lowest_up := 1.0
		for i in 600:
			await physics_frame
			_steer_to(AREA + Vector3(0, 0, 70), 35.0)
			highest = maxf(highest, car.global_position.y)
			lowest_up = minf(lowest_up, car.global_basis.y.y)
			if car.global_position.z > AREA.z + 45.0:
				reached = true
				break
		_release()
		_check("%s over the hill" % car.spec.display_name, reached and highest > level + 0.5
				and highest < level + 1.5 and lowest_up > 0.8,
				"%.1f m up, least up %.2f" % [highest - level, lowest_up])
	building.remove_object(hill)

	# The steepest ramp throws cars up; each must land on its wheels and drive on.
	var ramp := _make(BuiltObject.Shape.RAMP, Vector3(4, 1.5, 4), BuiltObject.Stuff.WOOD, true, Vector3(0, 0, 30))
	for vehicle in car.vehicles.size():
		car.select_vehicle(vehicle)
		await _start(Vector3(0, 0, 8))
		var level := car.global_position.y
		var highest := -INF
		var reached := false
		for i in 600:
			await physics_frame
			_steer_to(AREA + Vector3(0, 0, 90), 40.0)
			highest = maxf(highest, car.global_position.y)
			if car.global_position.z > AREA.z + 60.0:
				reached = true
				break
		_release()
		for i in 60:
			await physics_frame
		_check("%s over the ramp" % car.spec.display_name, reached and highest > level + 1.8
				and car.global_basis.y.y > 0.8, "%.1f m up, up %.2f" % [highest - level, car.global_basis.y.y])
	building.remove_object(ramp)
	car.select_vehicle(0)

	# 8 m³ of stone, 20 t, falls on the car from 4 m.
	await _start(Vector3(0, 0, 0))
	var place := car.global_position
	var stone := _make(BuiltObject.Shape.BOX, Vector3(2, 2, 2), BuiltObject.Stuff.STONE, false, Vector3(0, 4, 0))
	stone.global_position = place + Vector3(0, 4, 0)
	for i in 180:
		await physics_frame
	var calm := car.linear_velocity.length() < 3.0 and car.global_position.distance_to(place) < 3.0
	_check("block on the car", calm and car.global_basis.y.y > 0.7, "car moved %.1f m, speed %.1f"
			% [car.global_position.distance_to(place), car.linear_velocity.length()])
	Input.action_press("reset_car")
	await physics_frame
	await physics_frame
	Input.action_release("reset_car")
	for i in 60:
		await physics_frame
	var away := Vector2(car.global_position.x - stone.global_position.x, car.global_position.z - stone.global_position.z)
	_check("R gets it out", away.length() > 2.5, "%.1f m from the block" % away.length())
	building.remove_object(stone)

	# A movable block between car and camera (or lying on the car) leaves the camera where it is;
	# a fixed one keeps it out, as the ground does.
	await _start(Vector3(0, 0, 0))
	var camera := game.get_node("FollowCamera") as Node3D
	for i in 60:
		await physics_frame
	var normal := camera.global_position.distance_to(car.global_position)
	var between: Vector3 = (camera.get("_focus") as Vector3).lerp(camera.global_position, 0.5)
	for movable in [true, false]:
		var block := _make(BuiltObject.Shape.BOX, Vector3(1, 1, 1), BuiltObject.Stuff.FOAM, not movable, between)
		# Held in the air on the line of sight, wherever placing put it.
		block.freeze = true
		block.global_position = between
		for i in 10:
			await physics_frame
		var now := camera.global_position.distance_to(car.global_position)
		if movable:
			_check("camera looks through movable blocks", now > normal - 0.5, "%.1f m, normally %.1f" % [now, normal])
		else:
			_check("fixed blocks keep the camera out", now < normal - 1.0, "%.1f m, normally %.1f" % [now, normal])
		building.remove_object(block)

	# A foam cube of 50 kg flies away; a stone block of 40 t stops the car.
	var foam := _make(BuiltObject.Shape.BOX, Vector3(1, 1, 1), BuiltObject.Stuff.FOAM, false, Vector3(0, 0, 25))
	await _start(Vector3(0, 0, 5))
	var foam_from := foam.global_position
	for i in 360:
		await physics_frame
		_steer_to(AREA + Vector3(0, 0, 45), 40.0)
		if car.global_position.z > foam_from.z:
			break
	await _stop()
	var pushed := foam.global_position.distance_to(foam_from)
	_check("pushes light foam away", pushed > 3.0, "moved %.1f m, mass %.0f kg" % [pushed, foam.mass])
	# Saved once it has come to rest.
	for i in 300:
		await physics_frame
		if foam.sleeping:
			break
	for i in 60:
		await physics_frame
	var saved := _saved_objects()
	var saved_now: Array = saved[0].get("now", []) if saved.size() == 1 else []
	_check("pushed object saved where it lies", saved_now.size() == 7
			and Vector3(saved_now[0], saved_now[1], saved_now[2]).distance_to(foam.global_position) < 0.1, "")
	building.remove_object(foam)

	var heavy := _make(BuiltObject.Shape.BOX, Vector3(3, 2, 3), BuiltObject.Stuff.STONE, false, Vector3(0, 0, 25))
	await _start(Vector3(0, 0, 5))
	var heavy_from := heavy.global_position
	await _drive(Vector3(0, 0, 45), 30.0, 5.0)
	var shifted := heavy.global_position.distance_to(heavy_from)
	_check("heavy stone stops the car", shifted < 0.5 and car.global_position.z < AREA.z + 25.0,
			"block moved %.2f m, mass %.0f kg, car at z %.1f" % [shifted, heavy.mass, car.global_position.z - AREA.z])
	building.remove_object(heavy)

	# A seesaw without a hinge: a foam plank across a half cylinder.
	_make(BuiltObject.Shape.HILL, Vector3(4, 0.5, 1), BuiltObject.Stuff.WOOD, true, Vector3(0, 0, 30))
	var plank := _make(BuiltObject.Shape.BOX, Vector3(3, 0.25, 9), BuiltObject.Stuff.FOAM, false, Vector3(0, 0.55, 30))
	plank.global_basis = Basis(Vector3.RIGHT, deg_to_rad(-6.5))
	for i in 60:
		await physics_frame
	var tilt_before := plank.global_basis.z.y
	await _start(Vector3(0, 0, 18))
	var tilt_most := tilt_before
	for i in 900:
		await physics_frame
		_steer_to(AREA + Vector3(0, 0, 50), 8.0)
		tilt_most = minf(tilt_most, plank.global_basis.z.y)
		if car.global_position.z > AREA.z + 36.0:
			break
	_release()
	_check("the wheels tip the plank", tilt_before > 0.05 and tilt_most < -0.05,
			"slope before %.2f, after %.2f" % [tilt_before, tilt_most])
	building.clear_all()

	var lost := _make(BuiltObject.Shape.BOX, Vector3(1, 1, 1), BuiltObject.Stuff.WOOD, false, Vector3(10, 0, 0))
	lost.global_position.y = -40.0
	for i in 60:
		await physics_frame
	_check("lost object comes back", lost.global_position.distance_to(lost.home_position) < 1.0,
			"at %s" % lost.global_position)
	building.clear_all()
	building.save()


## Several Bauwerke in a level: new, copy, switch, rename, delete; and what an error report gets.
func _test_bauwerke() -> void:
	print("-- several Bauwerke")
	build.enter()
	var first := building.get_objects().size()
	build._add_bauwerk(false)
	_check("new Bauwerk is empty and in the world", building.bauwerk_id == "2"
			and building.bauwerk_name == "Bauwerk 2" and building.get_objects().is_empty()
			and _current() == "2", "id %s, %d objects" % [building.bauwerk_id, building.get_objects().size()])
	build._choose_shape(BuiltObject.Shape.BOX)
	build._deselect()
	build._switch_to("1")
	_check("switching back brings the first", building.bauwerk_id == "1"
			and building.get_objects().size() == first and _current() == "1",
			"%d objects" % building.get_objects().size())
	var list := building.list_bauwerke()
	_check("list", list.size() == 2 and list[0].count == first and list[1].count == 1
			and list[1].name == "Bauwerk 2", "%s" % [list])
	build._add_bauwerk(true)
	_check("copy", building.bauwerk_id == "3" and building.bauwerk_name == "Mein Bauwerk (Kopie)"
			and building.get_objects().size() == first, building.bauwerk_name)
	building.rename("  Lenas   große Rampe ")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(building.get_folder().path_join("3.json")))
	_check("rename", building.bauwerk_name == "Lenas große Rampe" and saved.name == "Lenas große Rampe",
			building.bauwerk_name)
	var report := Building.collect_for_report(self, STORAGE)
	_check("error report has the Bauwerk in the world", report.has("test_world")
			and report.test_world.name == "Lenas große Rampe" and report.test_world.objects.size() == first,
			"%s" % report.keys())
	build._delete_bauwerk()
	_check("delete puts the one before in the world", building.bauwerk_id == "2"
			and not FileAccess.file_exists(building.get_folder().path_join("3.json"))
			and building.list_bauwerke().size() == 2, building.bauwerk_id)
	build._delete_bauwerk()
	build._delete_bauwerk()
	_check("deleting the last leaves an empty one", building.list_bauwerke().size() == 1
			and building.get_objects().is_empty() and building.bauwerk_name == Building.FIRST_NAME,
			"%s" % [building.list_bauwerke()])
	build.leave()


func _current() -> String:
	return FileAccess.get_file_as_string(building.get_folder().path_join("current.txt"))


## The rescue skips places where something has been built since, and puts the car on top
## of what stands on the start, as nothing else is left.
func _test_rescue() -> void:
	print("-- rescue")
	building.clear_all()
	var start := Transform3D(Basis(), AREA + Vector3(0, 0.6, -40))
	car.start_again_at(start)
	var good := Transform3D(Basis(), AREA + Vector3(0, 0.6, -20))
	var built_over := Transform3D(Basis(), AREA + Vector3(0, 0.6, 0))
	car._trail.remember(good)
	car._trail.remember(built_over)
	_make(BuiltObject.Shape.BOX, Vector3(4, 3, 4), BuiltObject.Stuff.STONE, true, Vector3(0, 0, 0))
	car._place_at(Transform3D(Basis(), AREA + Vector3(0, 0.6, 30)))
	await physics_frame
	car._rescue()
	_check("skips a place built over", car.global_position.distance_to(good.origin) < 1.0,
			"at %s" % (car.global_position - AREA))
	_make(BuiltObject.Shape.BOX, Vector3(4, 2, 8), BuiltObject.Stuff.STONE, true, Vector3(0, 0, -40))
	car._place_at(Transform3D(Basis(), AREA + Vector3(0, 0.6, 30)))
	await physics_frame
	car._rescue()
	_check("on top of what stands on the start", car.global_position.y > AREA.y + 2.5
			and Vector2(car.global_position.x, car.global_position.z).distance_to(Vector2(start.origin.x, start.origin.z)) < 1.0,
			"at %s" % (car.global_position - AREA))
	building.clear_all()


## A cylinder stands up at one tap, grows upwards from its foot, and lies down again.
## On a long plank the handle of its far end lay on the turn knob; the knob makes way, and
## turning through it turns the plank as far as the finger goes.
func _test_knob_free() -> void:
	print("-- turn knob beside other handles")
	var plank := _make(BuiltObject.Shape.BOX, Vector3(2, 0.25, 8), BuiltObject.Stuff.WOOD, true, Vector3(-30, 0, 40))
	build._focus = plank.global_position
	build._yaw = 0.0
	await process_frame
	await _tap(_screen(plank.global_position))
	var knob := _find_handle(BuildMode.Handle.TURN)
	var closest := INF
	for handle: Dictionary in build._handles():
		if handle.kind != BuildMode.Handle.TURN:
			closest = minf(closest, _screen(handle.at).distance_to(_screen(knob.at)))
	_check("knob free of other handles", closest > BuildMode.HANDLE_RADIUS * 2.0,
			"%.0f px from the nearest, moved by %.0f°" % [closest, knob.get("offset", 0.0)])
	var middle := plank.global_position
	var ring: float = build._ring_radius()
	var angle := atan2(knob.at.x - middle.x, knob.at.z - middle.z) + PI / 2.0
	await _drag(_screen(knob.at), _screen(Vector3(middle.x + sin(angle) * ring, knob.at.y, middle.z + cos(angle) * ring)))
	_check("turning through the moved knob", is_equal_approx(absf(plank.home_yaw), 90.0), "yaw %.1f" % plank.home_yaw)
	build._deselect()
	building.remove_object(plank)


## A phone held upright: the interface is made bigger (Game._fit_ui), so the layout is narrow.
## Every button must still be on the screen, whether a part is selected or not.
func _test_narrow_screen() -> void:
	print("-- narrow screen")
	var window := root
	var factor := window.content_scale_factor
	var window_size := window.size
	# Half the pixels of a Pixel 8 in Firefox, with the factor Game._fit_ui gives it.
	window.size = Vector2i(540, 987)
	window.content_scale_factor = 1.66
	var box := _make(BuiltObject.Shape.BOX, Vector3(2, 1, 2), BuiltObject.Stuff.WOOD, true, Vector3(-30, 0, 40))
	for selected in [false, true]:
		if selected:
			await _tap(_screen(box.global_position))
		await process_frame
		await process_frame
		var screen := Rect2(Vector2.ZERO, build._root.size).grow(0.5)
		var outside := PackedStringArray()
		for button: Button in build._root.find_children("*", "Button", true, false):
			if button.is_visible_in_tree() and not screen.encloses(button.get_global_rect()):
				outside.append(button.text if button.text else "shape")
		_check("all buttons on a narrow screen" + (" (selected)" if selected else ""), outside.is_empty(),
				", ".join(outside))
	_check("message below the top row", build._message.get_parent() == build._message_line, "")
	build._deselect()
	building.remove_object(box)
	window.content_scale_factor = factor
	window.size = Vector2i(1152, 648)
	await process_frame
	await process_frame
	_check("message back beside the buttons", build._message.get_parent() == build._top, "")
	window.size = window_size
	await process_frame


## Mobile Firefox sends mouse events for a finger held down. Made into touches, they were a
## second finger beside the first, and that "pinch" spun the view. A real pinch still works.
func _test_finger_and_mouse() -> void:
	print("-- finger and mouse")
	build._deselect()
	await process_frame
	var at: Vector2 = build._root.size / 2.0
	var view := [build._yaw, build._pitch, build._distance]
	var focus: Vector3 = build._focus
	_send_touch(1, at, true)
	await process_frame
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.button_mask = MOUSE_BUTTON_MASK_LEFT
	mouse.pressed = true
	mouse.position = at + Vector2(1, 1)
	Input.parse_input_event(mouse)
	for i in 30:
		var jitter := Vector2(2.0 * sin(i * 1.7), 2.0 * cos(i * 2.3))
		var drag := InputEventScreenDrag.new()
		drag.index = 1
		drag.position = at + jitter
		drag.relative = Vector2(1, -1) * (1 if i % 2 else -1)
		Input.parse_input_event(drag)
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.position = at + jitter + Vector2(1, 1)
		motion.relative = drag.relative
		Input.parse_input_event(motion)
		await process_frame
	mouse = mouse.duplicate()
	mouse.pressed = false
	mouse.button_mask = 0
	Input.parse_input_event(mouse)
	_send_touch(1, at, false)
	await process_frame
	var traces := root.get_children().filter(func(n: Node) -> bool: return n is DrivingLog.InputTrace)
	var trace := "\n".join((traces[0] as DrivingLog.InputTrace).lines) if traces.size() == 1 else ""
	_check("error reports see the finger and the mouse", "touch 1 down" in trace
			and "mouse button 1 down" in trace and "touch 0 down" in trace and ", device -1" in trace,
			"%d traces" % traces.size())
	var turned := absf(build._yaw - view[0]) + absf(build._pitch - view[1]) + absf(build._distance - view[2])
	_check("a held finger with mouse events leaves the view", turned < 0.5
			and build._focus.distance_to(focus) < 1.0, "view changed by %.1f, moved %.1f m"
			% [turned, build._focus.distance_to(focus)])

	# Two real fingers apart: moving one outwards zooms in.
	for i in 40:
		await process_frame
	_send_touch(0, at - Vector2(100, 0), true)
	_send_touch(1, at + Vector2(100, 0), true)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = at + Vector2(300, 0)
	drag.relative = Vector2(200, 0)
	Input.parse_input_event(drag)
	await process_frame
	var zoomed: float = build._distance
	_send_touch(1, drag.position, false)
	_send_touch(0, at - Vector2(100, 0), false)
	await process_frame
	_check("a pinch with two fingers zooms", zoomed < view[2] * 0.6, "distance %.1f -> %.1f" % [view[2], zoomed])
	build._distance = view[2]

	# Firefox lost the release of the right button: every later mouse move had it down. Dragging
	# with the left button (made into a touch) must not turn the view as well.
	# Long after the last real finger (game time runs faster than the clock here).
	build._finger_ticks = -100000
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.button_mask = MOUSE_BUTTON_MASK_RIGHT
	right.pressed = true
	right.position = at
	Input.parse_input_event(right)
	await process_frame
	var orbited: bool = build._orbiting
	var yaw: float = build._yaw
	var touch := InputEventScreenTouch.new()
	touch.device = InputEvent.DEVICE_ID_EMULATION
	touch.position = at
	touch.pressed = true
	Input.parse_input_event(touch)
	for i in 20:
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_LEFT
		motion.position = at + Vector2(i * 5, 0)
		motion.relative = Vector2(5, 0)
		Input.parse_input_event(motion)
		var drag_left := InputEventScreenDrag.new()
		drag_left.device = InputEvent.DEVICE_ID_EMULATION
		drag_left.position = motion.position
		drag_left.relative = motion.relative
		Input.parse_input_event(drag_left)
		await process_frame
	touch = touch.duplicate()
	touch.pressed = false
	touch.position = at + Vector2(100, 0)
	Input.parse_input_event(touch)
	await process_frame
	_check("left button ends a stuck right button", orbited and is_equal_approx(build._yaw, yaw),
			"orbiting %s, view turned %.1f°" % [orbited, build._yaw - yaw])
	build._orbiting = false


func _send_touch(index: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = pressed
	Input.parse_input_event(event)


## The hill: a slice of a circle, at most a half cylinder; old half cylinders load as hills.
func _test_hill() -> void:
	print("-- hill")
	var size := BuiltObject.clamp_size(BuiltObject.Shape.HILL, Vector3(3, 5, 4))
	_check("hill at most half as high as deep", size == Vector3(3, 2, 4), str(size))
	size = BuiltObject.clamp_size(BuiltObject.Shape.HILL, Vector3(3, 0.5, 8))
	_check("low hill keeps its height", size == Vector3(3, 0.5, 8), str(size))
	var hill := BuiltObject.new()
	hill.shape = BuiltObject.Shape.HILL
	hill.size = Vector3(2, 1, 2)
	hill.rebuild()
	_check("highest hill is a half cylinder", is_equal_approx(hill.get_volume(), PI / 8.0 * 2.0 * 2.0 * 2.0)
			and is_equal_approx(hill._mesh.mesh.get_aabb().end.y, 0.5), "volume %.3f, top %.2f"
			% [hill.get_volume(), hill._mesh.mesh.get_aabb().end.y])
	hill.size = Vector3(2, 0.5, 4)
	hill.rebuild()
	# Circle of radius 4.25 m; the slice: r² / 2 * (2a - sin 2a), a = asin(2 / 4.25).
	var a := asin(2.0 / 4.25)
	_check("volume of a low hill", absf(hill.get_volume() - 4.25 * 4.25 / 2.0 * (2.0 * a - sin(2.0 * a)) * 2.0) < 0.001,
			"%.3f" % hill.get_volume())
	hill.free()
	var profile := BuiltObject.ramp_profile(4.0, 1.0)
	_check("ramp starts flat on the ground and ends at the lip", profile[0] == Vector2(-2, -0.5)
			and profile[-1].is_equal_approx(Vector2(2, 0.5)), str([profile[0], profile[-1]]))
	var lip := rad_to_deg(BuiltObject.ramp_angle(4.0, 1.0))
	var last := profile[-1] - profile[-2]
	_check("its lip is straight at the curve's angle", lip > 20.0 and lip < 35.0
			and absf(rad_to_deg(atan2(last.y, last.x)) - lip) < 0.5, "%.1f°" % lip)
	size = BuiltObject.clamp_size(BuiltObject.Shape.RAMP, Vector3(4, 6, 4))
	_check("ramp lip at most 30°", size == Vector3(4, 1.5, 4)
			and rad_to_deg(BuiltObject.ramp_angle(size.z, size.y)) < 30.5, str(size))
	var old := BuiltObject.from_data({"shape": "half_cylinder", "size": [1.0, 0.5, 4.0], "material": "wood",
			"color": 0, "fixed": true, "home": [1.0, 0.25, 2.0, 0.0, 0.0]})
	_check("old half cylinder loads as a hill across", old != null and old.shape == BuiltObject.Shape.HILL
			and old.size == Vector3(4, 0.5, 1) and absf(old.basis.x.z) > 0.99 if old else false,
			"%s %s" % [old.size, old.basis.x] if old else "null")
	if old:
		old.free()


func _test_upright() -> void:
	print("-- upright cylinder")
	var keep := building.get_objects()
	build._focus = AREA + Vector3(-20, 0, 40)
	build._process(0.0)
	build._choose_shape(BuiltObject.Shape.CYLINDER)
	var cylinder: BuiltObject = build._selected
	_check("Aufstellen offered", build._stand_button.visible and build._stand_button.text == "Aufstellen", "")
	build._stand_up()
	await process_frame
	var bottom := cylinder.global_position.y - cylinder.get_half_height(cylinder.global_basis)
	_check("stands upright on the ground", absf(cylinder.global_basis.z.y) > 0.99 and absf(bottom) < 0.05
			and build._stand_button.text == "Hinlegen", "axis %s, bottom %.2f" % [cylinder.global_basis.z, bottom])
	var ends: Array = build._handles().filter(func(h: Dictionary) -> bool:
		return h.kind == BuildMode.Handle.SIZE and h.axis == 2)
	_check("one length handle, at the top", ends.size() == 1 and ends[0].at.y > cylinder.global_position.y, "")
	var length := cylinder.size.z
	if ends.size() == 1:
		var handle: Dictionary = ends[0]
		await _drag(_screen(handle.at), _screen(handle.at + Vector3(0, 2, 0)))
	bottom = cylinder.global_position.y - cylinder.get_half_height(cylinder.global_basis)
	_check("grows upwards from its foot", is_equal_approx(cylinder.size.z, length + 2.0) and absf(bottom) < 0.05,
			"length %.2f, bottom %.2f" % [cylinder.size.z, bottom])
	build._stand_up()
	_check("lies down again", absf(cylinder.global_basis.z.y) < 0.01 and build._stand_button.text == "Aufstellen", "")
	build._deselect()
	build._choose_shape(BuiltObject.Shape.BOX)
	_check("no Aufstellen for a cuboid", not build._stand_button.visible, "")
	build._deselect()
	for object in building.get_objects():
		if not object in keep:
			building.remove_object(object)


## Objects stand on top of objects they would reach into, but not on neighbours or under a bridge.
func _test_stacking() -> void:
	print("-- stacking")
	var keep := building.get_objects()
	var small := _make(BuiltObject.Shape.BOX, Vector3(0.5, 0.5, 0.5), BuiltObject.Stuff.WOOD, true, Vector3(0, 0, 40))
	# A movable plank whose end lies on the small block, between the points under its corners.
	var plank := _make(BuiltObject.Shape.BOX, Vector3(2, 0.25, 6), BuiltObject.Stuff.WOOD, false, Vector3(0, 0, 50))
	# New bodies are seen by queries after the next physics step, as in the game.
	await physics_frame
	var on_block := build._apply_edit(plank, _edit_at(plank, Vector3(0, 0, 42.75)))
	var bottom := plank.global_position.y - 0.125
	_check("movable plank on a block under its end", on_block and absf(bottom - 0.5) < 0.03,
			"problem '%s', bottom at %.2f" % [build._edit_problem, bottom])
	building.remove_object(plank)
	# A fixed block half over the small one.
	var block := _make(BuiltObject.Shape.BOX, Vector3(1, 1, 1), BuiltObject.Stuff.STONE, true, Vector3(5, 0, 40))
	await physics_frame
	build._apply_edit(block, _edit_at(block, Vector3(0.5, 0, 39.5)))
	bottom = block.global_position.y - 0.5
	_check("fixed block on top too", absf(bottom - 0.5) < 0.03, "bottom at %.2f" % bottom)
	# A block right beside the small one stays on the ground.
	build._apply_edit(block, _edit_at(block, Vector3(0.75, 0, 40)))
	bottom = block.global_position.y - 0.5
	_check("beside, not on top", build._edit_problem == "" and absf(bottom) < 0.03,
			"problem '%s', bottom at %.2f" % [build._edit_problem, bottom])
	# Under a bridge 3 m up: a low block fits below, a tall one goes on top.
	var bridge := _make(BuiltObject.Shape.BOX, Vector3(4, 0.5, 4), BuiltObject.Stuff.WOOD, true, Vector3(10, 0, 40))
	bridge.home_position.y += 3.0
	bridge.go_home()
	await physics_frame
	build._apply_edit(block, _edit_at(block, Vector3(10, 0, 40)))
	bottom = block.global_position.y - 0.5
	_check("fits under a bridge", absf(bottom) < 0.03, "bottom at %.2f" % bottom)
	var edit := _edit_at(block, Vector3(10, 0, 40))
	edit.size = Vector3(1, 4, 1)
	build._apply_edit(block, edit)
	bottom = block.global_position.y - 2.0
	_check("too tall goes on the bridge", absf(bottom - 3.5) < 0.03, "bottom at %.2f" % bottom)
	# On the curved slope of a ramp, it rests where the slope is under its back edge: the space
	# above the curve is free.
	var ramp := _make(BuiltObject.Shape.RAMP, Vector3(4, 1, 4), BuiltObject.Stuff.WOOD, true, Vector3(20, 0, 40))
	edit = _edit_at(block, Vector3(20, 0, 39))
	edit.size = Vector3(0.5, 0.5, 0.5)
	await physics_frame
	build._apply_edit(block, edit)
	var profile := BuiltObject.ramp_profile(4.0, 1.0)
	var surface := 0.0
	for i in profile.size() - 1:
		if profile[i].x <= -0.75 and profile[i + 1].x >= -0.75:
			surface = lerpf(profile[i].y, profile[i + 1].y, inverse_lerp(profile[i].x, profile[i + 1].x, -0.75)) + 0.5
	bottom = block.global_position.y - 0.25
	_check("on the curve of a ramp", build._edit_problem == "" and absf(bottom - surface) < 0.05,
			"bottom at %.2f, slope %.2f" % [bottom, surface])
	building.remove_object(ramp)
	for object in building.get_objects():
		if not object in keep:
			building.remove_object(object)


## Physics runs while building: a plank on a half cylinder settles like a seesaw.
## Without gravity nothing moves. The car stays where it is.
func _test_gravity() -> void:
	print("-- gravity while building")
	var car_at := car.global_position
	var keep := building.get_objects()
	_make(BuiltObject.Shape.HILL, Vector3(2, 0.5, 1), BuiltObject.Stuff.STONE, true, Vector3(0, 0, 60), 90.0)
	var plank := _make(BuiltObject.Shape.BOX, Vector3(6, 0.25, 1.5), BuiltObject.Stuff.WOOD, false, Vector3(0, 0, 70))
	await physics_frame
	build._apply_edit(plank, _edit_at(plank, Vector3(1.0, 0, 60)))
	var level_at := plank.global_position
	for i in 180:
		await process_frame
	var slope := absf(plank.global_basis.x.y)
	_check("seesaw tips while building", slope > 0.1 and plank.global_position.y < level_at.y,
			"slope %.2f, height %.2f -> %.2f" % [slope, level_at.y, plank.global_position.y])
	build._toggle_gravity()
	plank.go_home()
	for i in 60:
		await process_frame
	_check("without gravity it stays", plank.global_position.distance_to(level_at) < 0.01, "")
	build._toggle_gravity()
	_check("car held still", car.global_position.distance_to(car_at) < 0.01,
			"moved %.2f m" % car.global_position.distance_to(car_at))
	for object in building.get_objects():
		if not object in keep:
			building.remove_object(object)


func _edit_at(object: BuiltObject, at: Vector3) -> Dictionary:
	return {"xz": Vector2(AREA.x + at.x, AREA.z + at.z), "yaw": 0.0, "tilt": 0.0,
			"size": object.size, "lift": 0.0}


## A built object standing on the ground of the test area.
func _make(kind: BuiltObject.Shape, size: Vector3, stuff: BuiltObject.Stuff, fixed: bool,
		at: Vector3, yaw := 0.0) -> BuiltObject:
	var object := BuiltObject.new()
	object.shape = kind
	object.size = size
	object.stuff = stuff
	object.fixed = fixed
	object.rebuild()
	object.home_yaw = yaw
	object.home_position = AREA + at + Vector3(0, object.get_half_height(BuiltObject.make_basis(yaw, 0.0)) + 0.01, 0)
	building.add_object(object)
	object.go_home()
	return object


func _start(at: Vector3) -> void:
	_release()
	car._place_at(Transform3D(Basis(), AREA + at + Vector3(0, 0.6, 0)))
	for i in 30:
		await physics_frame


## Brakes and backs away from what is in front of the car.
func _stop() -> void:
	_release()
	Input.action_press("brake_reverse")
	for i in 150:
		await physics_frame
	_release()


func _drive(to: Vector3, speed_kmh: float, seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame
		_steer_to(AREA + to, speed_kmh)
	_release()


func _steer_to(target: Vector3, speed_kmh: float) -> void:
	var ahead := car.to_local(target)
	var turn := atan2(ahead.x, ahead.z)
	Input.action_press("steer_left" if turn > 0.0 else "steer_right", clampf(absf(turn) * 2.0, 0.0, 1.0))
	Input.action_release("steer_right" if turn > 0.0 else "steer_left")
	if car.get_speed_kmh() < speed_kmh:
		Input.action_press("accelerate", 0.8)
	else:
		Input.action_release("accelerate")


func _release() -> void:
	for action: String in ["accelerate", "steer_left", "steer_right", "brake_reverse"]:
		Input.action_release(action)


func _screen(at: Vector3) -> Vector2:
	build._process(0.0)
	return build._camera.unproject_position(at)


func _find_handle(kind: BuildMode.Handle, axis := -1, sign := 0.0) -> Dictionary:
	for handle: Dictionary in build._handles():
		if handle.kind == kind and handle.get("axis", -1) == axis and handle.get("sign", 0.0) == sign:
			return handle
	push_error("No such handle")
	return {}


func _tap(at: Vector2) -> void:
	_touch(at, true)
	_touch(at, false)
	await process_frame


func _drag(from: Vector2, to: Vector2) -> void:
	_touch(from, true)
	var steps := 10
	for i in steps:
		var event := InputEventScreenDrag.new()
		event.position = from.lerp(to, (i + 1.0) / steps)
		event.relative = (to - from) / steps
		build._input(event)
	_touch(to, false)
	await process_frame


func _touch(at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = at
	event.pressed = pressed
	build._input(event)


func _saved_objects() -> Array:
	var path := building.get_folder().path_join(building.bauwerk_id + ".json")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data.get("objects", []) if data is Dictionary else []


func _clear_storage() -> void:
	for level in ["test_world", "hills_world"]:
		var folder := STORAGE.path_join(level)
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for file in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder.path_join(file))


func _check(what: String, good: bool, details: String) -> void:
	failed = failed or not good
	print("%s %s: %s" % ["ok  " if good else "BAD ", what, details])
