extends SceneTree
## Puts the Bauwerke from an error report (its bauwerke.json) into this computer's game,
## each as a new Bauwerk of its level that is then in the world, named after the report.
## Nothing of one's own is replaced; delete them in the game's build mode afterwards.
##   $G --headless --path . -s tools/load_bauwerke.gd -- path/to/bauwerke.json [storage=user://bauten]


func _initialize() -> void:
	var path := ""
	var storage := "user://bauten"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("storage="):
			storage = arg.trim_prefix("storage=")
		else:
			path = arg
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary:
		printerr("Cannot read %s: give the bauwerke.json of an error report" % path)
		quit(1)
		return
	for level: String in data:
		var bauwerk: Variant = data[level]
		if not level.is_valid_filename() or not bauwerk is Dictionary:
			printerr("Skipped %s" % level)
			continue
		var folder := storage.path_join(level)
		DirAccess.make_dir_recursive_absolute(folder)
		var next := 1
		for file in DirAccess.get_files_at(folder):
			if file.get_extension() == "json" and file.get_basename().is_valid_int():
				next = maxi(next, int(file.get_basename()) + 1)
		bauwerk.name = ("Bericht: " + str(bauwerk.get("name", ""))).left(Building.MAX_NAME_LENGTH)
		var file := FileAccess.open(folder.path_join("%d.json" % next), FileAccess.WRITE)
		file.store_string(JSON.stringify(bauwerk, "\t"))
		file.close()
		FileAccess.open(folder.path_join("current.txt"), FileAccess.WRITE).store_string(str(next))
		var objects: Variant = bauwerk.get("objects")
		print("%s: \"%s\" with %d objects, now in the world" % [level, bauwerk.name,
				(objects as Array).size() if objects is Array else 0])
	quit()
