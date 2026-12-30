extends SceneTree
## Tests built objects with a turbo, in the test area: the button in build mode and saving, the speed
## gained by every vehicle, once per crossing, only along the arrows, several in a row, and jumps from
## steep ramps (`-- rules` and `-- ramps` do only one half, to run both at once). `-- edge` instead shoots cars over the edge of the hills: they must come back.
##   $G --headless --fixed-fps 60 --path . -s tools/turbo_test.gd
## `-- pictures=<folder>` without --headless saves pictures and tests nothing.

const STORAGE := "user://bauten_test_turbo"
const AREA := Vector3(100, 0, 0)

var game: Game
var car: Car
var building: Building
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(1.0).timeout
	game = current_scene as Game
	car = game.get_node("Car")
	var arguments := OS.get_cmdline_user_args()
	if "edge" in arguments:
		await _test_edge()
	else:
		await game.change_level(game.levels.size() - 1)
		building = get_first_node_in_group(Building.GROUP)
		building.storage = STORAGE + ("_ramps" if "ramps" in arguments else "")
		building.load_bauwerk()
		building.clear_all()
		if arguments and arguments[0].begins_with("pictures="):
			await _take_pictures(arguments[0].trim_prefix("pictures="))
		else:
			if not "ramps" in arguments:
				await _test_button()
				await _test_gain()
				await _test_rules()
			if not "rules" in arguments:
				await _test_ramps()
		building.clear_all()
	_clear_storage()
	print("FAIL turbo" if failed else "PASS turbo")
	quit(1 if failed else 0)


func _test_button() -> void:
	var build: BuildMode = game.get_node("HUD")._build
	await _start(Vector3.ZERO, 0.0)
	build.enter()
	build._focus = AREA + Vector3(0, 0, 20)
	build._process(0.0)
	build._choose_shape(BuiltObject.Shape.RAMP)
	var ramp: BuiltObject = build._selected
	var texts: Array[String] = [build._turbo_button.text]
	for i in 3:
		build._next_turbo()
		texts.append(build._turbo_button.text)
	_check("the button goes through the steps", texts == ["Turbo: Aus", "Turbo: +10", "Turbo: +20", "Turbo: +40"] and ramp.turbo == 40, str(texts))
	var again := BuiltObject.from_data(JSON.parse_string(JSON.stringify(ramp.to_data())))
	_check("saved and loaded", again.turbo == 40 and again.has_turbo(), "")
	again.free()
	var strange := ramp.to_data()
	strange["turbo"] = 5000
	again = BuiltObject.from_data(strange)
	_check("unknown steps are none", again.turbo == 0, "")
	again.free()
	build._undo()
	_check("undo", building.get_objects()[0].turbo == 20, "")
	build._select(building.get_objects()[0])
	build._toggle_fixed()
	_check("only fixed parts", not build._turbo_button.visible and not building.get_objects()[0].has_turbo(), "")
	build._undo()
	build._deselect()
	build._focus = AREA + Vector3(10, 0, 20)
	build._process(0.0)
	build._choose_shape(BuiltObject.Shape.SPHERE)
	_check("no spheres", not build._turbo_button.visible, "")
	build.leave()
	building.clear_all()


## Rolls over a flat strip at a speed; returns how much faster it is afterwards than without turbo.
func _gain(turbo: int, speed: float, yaw := 0.0, fixed := true) -> float:
	var after: Array[float] = []
	for value: int in [0, turbo]:
		var strip := _make(BuiltObject.Shape.BOX, Vector3(5, 0.25, 2), Vector3(0, -0.15, 12), value, yaw, fixed)
		await _start(Vector3.ZERO, speed)
		await _wait_until(func() -> bool: return car.global_position.z > AREA.z + 16.0, 6.0)
		await _wait(0.5)
		after.append(car.get_speed_kmh())
		building.remove_object(strip)
	return after[1] - after[0]


func _test_gain() -> void:
	for vehicle in car.vehicles.size():
		car.select_vehicle(vehicle)
		var gains: Array[float] = []
		for turbo: int in [10, 20, 40]:
			gains.append(await _gain(turbo, 40.0))
		_check("%s" % car.spec.display_name, absf(gains[0] - 10.0) < 3.0 and absf(gains[1] - 20.0) < 4.0 and absf(gains[2] - 40.0) < 6.0,
				"+%.1f, +%.1f, +%.1f km/h" % gains)
	car.select_vehicle(0)
	for speed: float in [15.0, 100.0]:
		var gain := await _gain(20, speed)
		_check("the same at %.0f km/h" % speed, absf(gain - 20.0) < 6.0, "+%.1f km/h" % gain)


func _test_rules() -> void:
	var gain := await _gain(40, 40.0, 180.0)
	_check("nothing against the arrows", absf(gain) < 2.0, "%+.1f km/h" % gain)
	gain = await _gain(40, 40.0, 90.0)
	_check("nothing across the arrows", absf(gain) < 2.0, "%+.1f km/h" % gain)

	# Rolling on one long part: once only.
	var road := _make(BuiltObject.Shape.BOX, Vector3(5, 0.25, 30), Vector3(0, -0.15, 20), 10, 0.0)
	await _start(Vector3.ZERO, 40.0)
	await _wait_until(func() -> bool: return car.global_position.z > AREA.z + 32.0, 6.0)
	_check("once on a long part", car.get_speed_kmh() < 52.0, "%.0f km/h" % car.get_speed_kmh())
	# Standing still on it does nothing; driving off does.
	await _start(Vector3(0, 0.2, 20), 0.0)
	await _wait(1.0)
	_check("standing on it", car.linear_velocity.length() < 0.3, "%.2f m/s" % car.linear_velocity.length())
	building.remove_object(road)

	var parts: Array[BuiltObject] = []
	for i in 8:
		parts.append(_make(BuiltObject.Shape.BOX, Vector3(6, 0.25, 2), Vector3(0, -0.15, 12 + i * 14.0), 40, 0.0))
	await _start(Vector3.ZERO, 40.0)
	var top := 0.0
	for i in 240:
		await physics_frame
		top = maxf(top, car.get_speed_kmh())
	_check("eight in a row add up, but not without end", top > 140.0 and top < 185.0, "%.0f km/h" % top)
	for part in parts:
		building.remove_object(part)


## Nobody may land on the roof, also not from the strongest one. Fast cars bump into the foot of
## steep ramps, with or without turbo: that is not counted.
func _test_ramps() -> void:
	for kind: Array in [[Vector3(5, 1.5, 4), 40.0], [Vector3(5, 1.25, 6), 60.0], [Vector3(5, 1.0, 8), 90.0]]:
		var jumped: Array[int] = []
		for turbo: int in [0, 20, 40]:
			var ramp := _make(BuiltObject.Shape.RAMP, kind[0], Vector3(0, 0, 20), turbo, 0.0)
			var results: PackedStringArray = []
			var good := true
			for vehicle in car.vehicles.size():
				car.select_vehicle(vehicle)
				await _start(Vector3.ZERO, kind[1])
				var highest := 0.0
				var least_up := 1.0
				for i in 330:
					await physics_frame
					highest = maxf(highest, car.global_position.y)
					least_up = minf(least_up, car.global_basis.y.y)
				var far := car.global_position.z - AREA.z - 24.0
				if turbo == 0:
					if far > 0.0:
						jumped.append(vehicle)
				elif vehicle in jumped:
					good = good and least_up > 0.5 and far > 5.0
				results.append("%.1f/%.2f/%.0f" % [highest, least_up, far])
			_check("ramp %.2f x %.0f m, +%d, at %.0f km/h" % [kind[0].y, kind[0].z, turbo, kind[1]], good and jumped.size() >= 4,
					"height/least upright/how far: " + ", ".join(results))
			building.remove_object(ramp)
	car.select_vehicle(0)


## The fastest anybody can get, thrown over the mountains around the hills: R or falling must bring it back.
func _test_edge() -> void:
	var start := car.global_position
	var out := 0
	var worst := ""
	for i in 12:
		var direction := Vector3.BACK.rotated(Vector3.UP, TAU * i / 12.0)
		var from := direction * 380.0
		var hit := car.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * 400.0, from + Vector3.DOWN * 100.0, 1))
		from = hit.position + Vector3.UP * 1.0 if hit else from + Vector3.UP * 60.0
		car.start_again_at(Transform3D(Basis(), start))
		car._place_at(Transform3D(Basis(Vector3.UP, TAU * i / 12.0), from))
		await physics_frame
		car.linear_velocity = (direction * cos(PI / 6.0) + Vector3.UP * 0.5) * Turbo.TOP_SPEED
		var farthest := 0.0
		var rescued := [false]
		var note := func(_reason: String) -> void: rescued[0] = true
		car.rescued.connect(note)
		for step in 60 * 25:
			await physics_frame
			farthest = maxf(farthest, Vector2(car.global_position.x, car.global_position.z).length())
			if rescued[0] or step > 300 and car.linear_velocity.length() < 0.5:
				break
		car.rescued.disconnect(note)
		var place := car.global_position
		var below := car.get_world_3d().direct_space_state.intersect_ray(
				PhysicsRayQueryParameters3D.create(place + Vector3.UP * 3.0, place + Vector3.DOWN * 5.0, 1, [car.get_rid()]))
		# R must work from there.
		car.free_from_trouble("test")
		await _wait(2.0)
		var back := car.global_position.distance_to(start) < 5.0 and car.global_basis.y.y > 0.8
		var stands: bool = rescued[0] or not below.is_empty() or back
		_check("direction %d" % (i * 30), stands, "up to %.0f m from the middle, %s at %s" % [farthest, "rescued" if rescued[0] else "stopped" if below else "stopped off the ground, back with R", place.snappedf(1.0)])


func _take_pictures(folder: String) -> void:
	_make(BuiltObject.Shape.RAMP, Vector3(4, 1.5, 4), Vector3(-6, 0, 14), 40, 0.0).color = 6
	_make(BuiltObject.Shape.WEDGE, Vector3(4, 1.5, 6), Vector3(0, 0, 14), 20, 0.0)
	_make(BuiltObject.Shape.BOX, Vector3(4, 0.25, 6), Vector3(6, 0, 14), 10, 0.0)
	await _start(Vector3(0, 0, -2), 0.0)
	await _wait(1.0)
	await _save(folder, "driving")
	var build: BuildMode = game.get_node("HUD")._build
	build.enter()
	build._focus = AREA + Vector3(0, 0, 14)
	await _frames(20)
	build._select(building.get_objects()[1])
	await _frames(20)
	await _save(folder, "building")
	build.leave()


func _save(folder: String, title: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join(title + ".png"))


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _make(kind: BuiltObject.Shape, size: Vector3, at: Vector3, turbo: int, yaw: float, fixed := true) -> BuiltObject:
	var object := BuiltObject.new()
	object.shape = kind
	object.size = size
	object.turbo = turbo
	object.fixed = fixed
	object.rebuild()
	object.home_yaw = yaw
	object.home_position = AREA + at + Vector3(0, object.size.y / 2.0 + 0.01, 0)
	building.add_object(object)
	object.go_home()
	return object


## Puts the car there, facing +Z, and lets it roll at this speed (km/h).
func _start(at: Vector3, speed: float) -> void:
	car._place_at(Transform3D(Basis(), AREA + at + Vector3(0, 0.5, 0)))
	await _wait(0.5)
	car.linear_velocity = Vector3(0, 0, speed / 3.6)


func _wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await physics_frame


func _wait_until(done: Callable, seconds: float) -> void:
	for i in int(seconds * 60.0):
		if done.call():
			return
		await physics_frame


## Deletes only what this test has saved itself.
func _clear_storage() -> void:
	if building == null or not building.storage.begins_with(STORAGE):
		return
	var folder := building.storage.path_join("test_world")
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))


func _check(what: String, good: bool, details: String) -> void:
	print("%s %s: %s" % ["ok  " if good else "FAIL", what, details])
	failed = failed or not good
