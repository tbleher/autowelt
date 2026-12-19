extends SceneTree
## Writes the hills' terrain to a file for tools such as shape.py, or puts a changed
## piece back and saves only the regions it touches. Close the editor first.
##   $G --headless --path . -s tools/mountain/terrain_patch.gd -- dump FILE
##   $G --headless --path . -s tools/mountain/terrain_patch.gd -- apply FILE
## Dump: for each metre, rows along X, five floats: height, base texture, overlay,
## blend, autoshader. Patch: seven floats for each changed point: x, z and these five.

const DIRECTORY := "res://world/terrain_data"
const HALF := 512


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://world/hills_world.tscn")
	await create_timer(0.5).timeout
	var data: Terrain3DData = root.find_children("*", "Terrain3D", true, false)[0].data
	var args := OS.get_cmdline_user_args()
	if args[0] == "dump":
		_dump(data, FileAccess.open(args[1], FileAccess.WRITE))
	else:
		_apply(data, FileAccess.get_file_as_bytes(args[1]).to_float32_array())
	quit()


func _dump(data: Terrain3DData, file: FileAccess) -> void:
	for z in range(-HALF, HALF):
		for x in range(-HALF, HALF):
			var place := Vector3(x, 0, z)
			file.store_float(data.get_height(place))
			file.store_float(data.get_control_base_id(place))
			file.store_float(data.get_control_overlay_id(place))
			file.store_float(data.get_control_blend(place))
			file.store_float(1.0 if data.get_control_auto(place) else 0.0)


func _apply(data: Terrain3DData, patch: PackedFloat32Array) -> void:
	var changed := {}
	for i in range(0, patch.size(), 7):
		var place := Vector3(patch[i], 0, patch[i + 1])
		data.set_height(place, patch[i + 2])
		data.set_control_base_id(place, int(patch[i + 3]))
		data.set_control_overlay_id(place, int(patch[i + 4]))
		data.set_control_blend(place, patch[i + 5])
		data.set_control_auto(place, patch[i + 6] > 0.5)
		changed[data.get_region_location(place)] = true
	data.calc_height_range(true)
	for location: Vector2i in changed:
		data.get_region(location).set_modified(true)
		data.save_region(location, DIRECTORY, false)
		print("Saved region ", location)
