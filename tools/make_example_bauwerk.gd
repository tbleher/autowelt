extends SceneTree
## Builds the example Bauwerk of the hills with the build mode's own placing, lets the movable
## parts settle, and writes it to world/building/examples/hills_world.json.
## $G --headless --path . -s tools/make_example_bauwerk.gd
##
## Three lanes on the meadow east of the start, each driven southwards (+Z) from the start:
## jumps, a seesaw with a wall behind it, and a bridge to drive over or under.

const OUT := "res://world/building/examples/hills_world.json"
const Shape := BuiltObject.Shape
const Stuff := BuiltObject.Stuff
# Colours by their index in BuiltObject.COLORS.
const RED := 0
const ORANGE := 1
const YELLOW := 2
const LIGHT_GREEN := 3
const GREEN := 4
const BLUE := 6
const WHITE := 10
const BROWN := 11

var building: Building
var build: BuildMode
var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(2.0).timeout
	var game := current_scene as Game
	building = get_first_node_in_group(Building.GROUP)
	build = game.get_node("HUD")._build
	building.clear_all()
	build.enter()
	build._focus = Vector3(24, 0, 15)
	await process_frame

	# Jumps: the steepest ramp, then two bumps.
	await _put(Shape.RAMP, Vector3(4, 1.5, 4), Vector2(16, 6), 0.0, Stuff.WOOD, ORANGE)
	await _put(Shape.HILL, Vector3(4, 0.5, 4), Vector2(16, 30), 0.0, Stuff.WOOD, LIGHT_GREEN)
	await _put(Shape.HILL, Vector3(4, 0.5, 4), Vector2(16, 37), 0.0, Stuff.WOOD, LIGHT_GREEN)

	# A seesaw: a foam plank across a narrow hill, as in the building test. With a higher ridge
	# cars got stuck on it with their middle.
	await _put(Shape.HILL, Vector3(4, 0.5, 1), Vector2(24, 16), 0.0, Stuff.STONE, WHITE)
	var plank := await _put(Shape.BOX, Vector3(3, 0.25, 9), Vector2(24, 16), 0.0, Stuff.FOAM, YELLOW, false)
	# Balanced on the ridge it would stay level, and dropped onto it, it tipped either way.
	# Laid on the ridge with its near end on the ground, cars from the start drive up it.
	var ridge := Vector3(24.0, plank.global_position.y - 0.125, 16.0)
	var ground := ridge.y - 0.5
	var angle := asin((ridge.y - ground) / 4.5)
	var turned := Basis(Vector3.RIGHT, angle)
	if turned.z.y < 0.0:
		turned = Basis(Vector3.RIGHT, -angle)
	plank.global_basis = turned
	plank.global_position = ridge + turned * Vector3(0.0, 0.125 + 0.01, 0.0)
	# Behind it a wall of foam blocks to drive through, in rows of alternating colours.
	for row in 3:
		for column in 4:
			var color: int = [RED, BLUE, YELLOW, GREEN][(column + row) % 4]
			await _put(Shape.BOX, Vector3(1, 1, 1), Vector2(22.5 + column, 30), 0.0, Stuff.FOAM, color, false)

	# A bridge: up a wedge, over a deck on four pillars, down a wedge. Small cars fit below.
	await _put(Shape.WEDGE, Vector3(4, 1.5, 6), Vector2(32, 3), 0.0, Stuff.WOOD, RED)
	for corner: Vector2 in [Vector2(30.5, 6.5), Vector2(33.5, 6.5), Vector2(30.5, 11.5), Vector2(33.5, 11.5)]:
		await _put(Shape.CYLINDER, Vector3(0.5, 0.5, 1.25), corner, 0.0, Stuff.STONE, WHITE, true, 90.0)
	# Stacking puts the deck on top of the pillars.
	await _put(Shape.BOX, Vector3(4, 0.25, 6), Vector2(32, 9), 0.0, Stuff.WOOD, BROWN)
	await _put(Shape.WEDGE, Vector3(4, 1.5, 6), Vector2(32, 15), 180.0, Stuff.WOOD, RED)

	# The movable parts settle, with physics running as while building; where they come
	# to rest becomes their place.
	for i in 240:
		await physics_frame
	for object in building.get_objects():
		if not object.fixed:
			var turn := object.global_basis.get_euler(EULER_ORDER_YXZ)
			object.home_position = object.global_position
			# Blocks settle turned by a fraction of a degree; a neat wall looks better.
			object.home_yaw = _tidy(rad_to_deg(turn.y))
			object.home_tilt = _tidy(rad_to_deg(turn.x))
			if absf(rad_to_deg(turn.z)) > 1.0:
				_fail("a movable part settled turned sideways by %.1f°" % rad_to_deg(turn.z))
	if plank.global_basis.z.y <= 0.0:
		_fail("the seesaw's near end is up: cars from the start would drive into it")
	building.bauwerk_name = Building.EXAMPLE_NAME
	var data := building.get_data()
	data.erase("level")
	for entry: Dictionary in data.objects:
		entry.erase("now")
		var home: Array = entry.home
		for i in home.size():
			home[i] = snappedf(home[i], 0.001)
	build.leave()
	# Leave nothing behind in the tools' own storage.
	building.clear_all()
	for file in DirAccess.get_files_at(building.get_folder()):
		DirAccess.remove_absolute(building.get_folder().path_join(file))
	if failed:
		print("FAIL: nothing written")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	var file := FileAccess.open(OUT, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "\t") + "\n")
	file.close()
	print("wrote %s: %d parts" % [OUT, data.objects.size()])
	quit()


## Builds one part where build mode would put it, and checks that it may stand there.
func _put(kind: Shape, size: Vector3, xz: Vector2, yaw: float, stuff: Stuff, color: int,
		fixed := true, tilt := 0.0) -> BuiltObject:
	var object := BuiltObject.new()
	object.shape = kind
	object.size = size
	object.stuff = stuff
	object.color = color
	object.fixed = fixed
	object.held = true
	object.rebuild()
	object.position = Vector3(xz.x, 0.0, xz.y)
	building.add_object(object)
	# Others see a new body only after the next physics step.
	await physics_frame
	var edit := {"xz": xz, "yaw": yaw, "tilt": tilt, "size": object.size, "lift": 0.0}
	if not build._apply_edit(object, edit):
		_fail("%s at %s: %s" % [BuiltObject.SHAPE_NAMES[kind], xz, build._edit_problem])
	if object.size != size:
		_fail("%s at %s: size %s instead of %s" % [BuiltObject.SHAPE_NAMES[kind], xz, object.size, size])
	# Trees do not stop fixed parts, but a part in a tree looks wrong.
	for piece in building.shrunk_shapes(object):
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = piece.shape
		query.transform = object.global_transform * piece.transform
		query.collision_mask = 2
		if not object.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			_fail("%s at %s stands in a tree" % [BuiltObject.SHAPE_NAMES[kind], xz])
	object.set_look(BuiltObject.Look.NORMAL)
	object.held = false
	await physics_frame
	return object


static func _tidy(angle: float) -> float:
	return 0.0 if absf(angle) < 2.0 else angle


func _fail(text: String) -> void:
	push_error(text)
	failed = true
