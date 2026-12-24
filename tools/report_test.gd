extends SceneTree
## Drives a little, opens the menu and sends an error report to the test server:
##   tools/server/dev_server.py build 8060 /tmp/reports.mbox
## With a folder after "--" it saves pictures of the menu there (needs a real GPU).

var failed := false


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://root.tscn")
	await create_timer(2.0).timeout
	var car: Car = get_first_node_in_group("player")
	var menu: GameMenu = root.find_children("*", "GameMenu", true, false)[0]
	var report := menu._report
	report.server = "http://127.0.0.1:8060"
	Input.action_press("accelerate")
	await create_timer(4.0).timeout
	Input.action_press("reset_car")
	await create_timer(1.0).timeout
	Input.action_release("reset_car")
	car.select_vehicle(3)
	# Something built, which the report must carry.
	var block := BuiltObject.new()
	block.rebuild()
	block.home_position = car.global_position + Vector3(30, 0, 30)
	(get_first_node_in_group(Building.GROUP) as Building).add_object(block)
	block.go_home()
	await create_timer(31.0).timeout
	Input.action_release("accelerate")

	var begin := Time.get_ticks_usec()
	menu.open()
	print("opening the menu: %.1f ms" % ((Time.get_ticks_usec() - begin) / 1000.0))
	await _picture("menu")
	menu._start_report()
	await _picture("report")
	menu._send_report()
	_check("no empty report", not report.busy)
	# With control characters, which once made the server refuse the report.
	menu._message = "Das Auto hängt fest – im Tunnel.%c%c[31m" % [11, 27]
	menu._send_report()
	_check("sending", report.busy)
	var problem: String = await report.finished
	_check("sent", problem.is_empty() and menu._message.is_empty(), problem)
	await _picture("sent")

	# Encoders have failed on iPhones: the report must arrive all the same.
	report.screenshot = Image.create_empty(1170, 2097, false, Image.FORMAT_RGBA8)
	for broken: Array[String] in [["jpg"] as Array[String], ["jpg", "png"] as Array[String]]:
		PictureFile.broken_for_test = broken
		menu._start_report()
		menu._message = "Ohne " + " und ".join(broken)
		menu._send_report()
		problem = await report.finished
		_check("sent without " + " and ".join(broken), problem.is_empty(), problem)
	PictureFile.broken_for_test = []

	menu._start_report()
	var game_name: String = ProjectSettings.get_setting("application/config/name")
	ProjectSettings.set_setting("application/config/name", "bad/name")
	menu._message = "Abgelehnt"
	menu._send_report()
	problem = await report.finished
	ProjectSettings.set_setting("application/config/name", game_name)
	_check("refused: says why", problem.contains("400: bad game name"), problem)

	menu._start_report()
	menu._message = "Noch einmal"
	report.server = "http://127.0.0.1:1"
	menu._send_report()
	problem = await report.finished
	_check("offline: the text is kept", not problem.is_empty() and menu._message == "Noch einmal", problem)
	await _picture("offline")
	menu.close()
	_check("screenshot freed", report.screenshot == null)
	print("FAIL report" if failed else "PASS report")
	quit()


func _check(what: String, good: bool, details := "") -> void:
	print("%s %s %s" % ["ok  " if good else "BAD ", what, details])
	failed = failed or not good


func _picture(picture_name: String) -> void:
	await process_frame
	await process_frame
	var folder := OS.get_cmdline_user_args()
	if folder and DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_png(folder[0].path_join(picture_name + ".png"))
