extends SceneTree
## Turns what shape.py wrote into the Terrain3D data of the Dino-Savanne:
##   $G --headless --path . -s tools/savanna/build_terrain.gd -- FOLDER
## This replaces the whole terrain: only for the first layout, see shape.py.

const DIRECTORY := "res://world/savanna/terrain_data"
const SIZE := 1024


func _initialize() -> void:
	_run()


func _run() -> void:
	var folder := OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(DIRECTORY)
	for file in DirAccess.get_files_at(DIRECTORY):
		DirAccess.remove_absolute(DIRECTORY.path_join(file))
	var terrain := Terrain3D.new()
	terrain.region_size = Terrain3D.SIZE_256
	root.add_child(terrain)
	await process_frame
	var images: Array[Image] = []
	images.resize(Terrain3DRegion.TYPE_MAX)
	for part: Array in [["height.bin", Terrain3DRegion.TYPE_HEIGHT], ["control.bin", Terrain3DRegion.TYPE_CONTROL]]:
		var bytes := FileAccess.get_file_as_bytes(folder.path_join(part[0]))
		images[part[1]] = Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, bytes)
	terrain.data.import_images(images, Vector3(-SIZE / 2.0, 0, -SIZE / 2.0), 0.0, 1.0)
	terrain.data.save_directory(DIRECTORY)
	print("Regions: ", terrain.data.region_locations.size(), ", height at the start: ", terrain.data.get_height(Vector3(-130, 0, 60)))
	quit()
