class_name BuildInfo
## Which version this is and what it runs on, for finding errors on other
## people's devices. The version is written by addons/lite_export.

const PATH := "res://build_info.json"


static func get_version() -> String:
	if FileAccess.file_exists(PATH):
		var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if info is Dictionary:
			return info.get("version", "unbekannt")
	return "Entwicklung"


## The page's "autowelt" object (see web_head.html), or null outside the browser.
static func get_page() -> JavaScriptObject:
	return JavaScriptBridge.get_interface("autowelt") if OS.has_feature("web") else null


## Remembers what the game is doing, in case the browser ends it.
static func set_stage(stage: String) -> void:
	var page := get_page()
	if page:
		page.setStage(stage)


static func get_report(game: Game, car: Car, frame_times: PackedFloat32Array,
		physics_time := 0.0) -> String:
	var lines: PackedStringArray = []
	# Not "Version: ..." at the start: Safari takes that for a web address when the
	# report is copied, and encodes all spaces and umlauts.
	lines.append("Autowelt – Geräteinfo")
	lines.append("Version: " + get_version())
	lines.append("Godot: %s, %s" % [Engine.get_version_info().string, RenderingServer.get_current_rendering_method()])
	lines.append("System: %s %s" % [OS.get_name(), OS.get_version()])
	if not OS.has_feature("web"):
		lines.append("Prozessor: %s (%d Kerne)" % [OS.get_processor_name(), OS.get_processor_count()])
	lines.append("Grafik: %s, %s" % [RenderingServer.get_video_adapter_name(),
			RenderingServer.get_video_adapter_api_version()])
	var viewport := Engine.get_main_loop().root as Window
	lines.append("Auflösung: %d x %d, 3D-Bild mit %d %%" % [viewport.size.x, viewport.size.y,
			roundi(viewport.scaling_3d_scale * 100.0)])
	lines.append("Touchscreen: " + ("ja" if DisplayServer.is_touchscreen_available() else "nein"))
	if viewport.content_scale_factor != 1.0:
		lines.append("Bedienelemente vergrößert: %.2f-fach" % viewport.content_scale_factor)
	if game and game.get_level_index() >= 0:
		lines.append("Strecke: " + game.get_level_name(game.get_level_index()))
	if game:
		lines.append("Tageszeit: " + game.time_of_day.get_name_shown())
		lines.append("Lenkhilfe: " + ("an" if AutoSteer.enabled else "aus"))
		if game.together.describe():
			lines.append("Zusammen fahren: " + game.together.describe())
		lines.append("Fahrzeuglicht: " + CarLights.MODE_NAMES[CarLights.mode])
	if car:
		var p := car.global_position
		lines.append("Fahrzeug: %s bei (%d, %d, %d)" % [car.spec.display_name, p.x, p.y, p.z])
	var camera := viewport.get_camera_3d()
	if camera:
		var p := camera.global_position
		var r := camera.global_rotation_degrees
		lines.append("Kamera: (%.1f, %.1f, %.1f), Drehung (%d, %d, %d)" % [p.x, p.y, p.z, r.x, r.y, r.z])
	lines.append(_describe_frames(frame_times))
	if game and game.get_resolution_history():
		lines.append("Bilddauer je 3D-Auflösung: " + game.get_resolution_history())
	if physics_time > 0.0:
		lines.append("Physik: %.1f ms pro Schritt, 60 Schritte pro Sekunde" % (physics_time * 1000.0))
	# Browsers do not tell how much video memory there is, only what the game uses.
	lines.append("Grafikspeicher benutzt: %d MB (Texturen %d, Geometrie %d)" % [
			_megabytes(Performance.RENDER_VIDEO_MEM_USED), _megabytes(Performance.RENDER_TEXTURE_MEM_USED),
			_megabytes(Performance.RENDER_BUFFER_MEM_USED)])
	lines.append("Zeichenaufrufe: %d, Dreiecke: %d" % [
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	lines.append("Bilder gepackt: " + PictureFile.describe())
	var page := get_page()
	if page:
		lines.append(str(page.info()))
	return "\n".join(lines)


static func _describe_frames(frame_times: PackedFloat32Array) -> String:
	if frame_times.is_empty():
		return "Bildrate: noch nicht gemessen"
	var sorted := frame_times.duplicate()
	sorted.sort()
	var total := 0.0
	for time in sorted:
		total += time
	return "Bildrate beim Fahren: %d pro Sekunde (schnellste 5 %% unter %d ms, 95 %% unter %d ms, längstes %d ms)" % [
			roundi(sorted.size() / total), ceili(sorted[int(sorted.size() * 0.05)] * 1000.0), ceili(sorted[int(sorted.size() * 0.95)] * 1000.0),
			ceili(sorted[-1] * 1000.0)]


static func _megabytes(monitor: Performance.Monitor) -> int:
	return roundi(Performance.get_monitor(monitor) / 1048576.0)
