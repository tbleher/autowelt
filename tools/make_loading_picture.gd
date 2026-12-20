extends SceneTree
## Takes the picture for the loading page and the start of the game: the red car on
## the mountain road in the hills. Needs a display (see "Testing" in CLAUDE.md):
##   ... --resolution 1920x1200 -s tools/make_loading_picture.gd -- picture.png
## tools/make_loading_files.py then makes the files for the web page and the desktop.

## Where on the mountain road, as a point of its route, and where the camera stands,
## seen from the car: ahead, to the side and up.
const PLACE := 106
const CAMERA_AT := Vector3(12, 8, 2.2)
## How far above the car the camera looks: leaves room for the progress bar below.
const LOOK_UP := 2.6
const FOV := 36.0


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	change_scene_to_file("res://root.tscn")
	await create_timer(1.5).timeout
	root.msaa_3d = Viewport.MSAA_8X
	for layer: CanvasLayer in root.find_children("*", "CanvasLayer", true, false):
		layer.hide()
	var folder: String = (get_script() as Script).resource_path.get_base_dir()
	var route: Array = JSON.parse_string(FileAccess.get_file_as_string(folder + "/routes.json")).mountain
	var here := Vector3(route[PLACE][0], route[PLACE][1], route[PLACE][2])
	var next := Vector3(route[PLACE + 2][0], here.y, route[PLACE + 2][2])
	var ahead := here.direction_to(next)
	var car := get_first_node_in_group("player") as Car
	car._place_at(Transform3D(Basis(Vector3.UP, atan2(ahead.x, ahead.z)), here + Vector3.UP * 0.6))
	Input.action_press("steer_left", 0.6)
	await create_timer(1.5).timeout

	var camera := Camera3D.new()
	camera.fov = FOV
	camera.far = 4000.0
	root.add_child(camera)
	var at := car.global_position
	camera.look_at_from_position(at + ahead * CAMERA_AT.x + ahead.cross(Vector3.UP) * CAMERA_AT.y + Vector3.UP * CAMERA_AT.z,
			at + Vector3.UP * LOOK_UP)
	camera.make_current()
	for terrain in root.find_children("*", "Terrain3D", true, false):
		terrain.set_camera(camera)
	await create_timer(1.0).timeout
	root.get_texture().get_image().save_png(args[0])
	quit()
