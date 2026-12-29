class_name Settings
## The player's choices from the menu, kept between visits in one file. Tests and tools
## (a script running the game) neither read nor change them, so they always run the same.

const PATH := "user://settings.cfg"


static func read(section: String, key: String, default: Variant) -> Variant:
	if _is_script_running():
		return default
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return default
	return file.get_value(section, key, default)


static func write(section: String, key: String, value: Variant) -> void:
	if _is_script_running():
		return
	var file := ConfigFile.new()
	file.load(PATH)
	file.set_value(section, key, value)
	file.save(PATH)


static func _is_script_running() -> bool:
	# A script that names classes of the game loads them, and static variables read their settings,
	# before the script has become the main loop's.
	var arguments := OS.get_cmdline_args()
	if "-s" in arguments or "--script" in arguments:
		return true
	var tree := Engine.get_main_loop() as SceneTree
	return tree != null and tree.get_script() != null
