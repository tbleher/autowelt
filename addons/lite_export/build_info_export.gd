@tool
extends EditorExportPlugin
## Writes down which version a build is: in build_info.json inside the game data
## (read by BuildInfo) and, for the web, on the loading page, so that the version
## can be read even on a phone that does not get through loading.
## The web page also gets web_head.html: notes for debugging (see there).

const INFO_PATH := "res://build_info.json"
const WEB_HEAD := "res://addons/lite_export/web_head.html"

var _html_path := ""
var _version := ""


func _get_name() -> String:
	return "BuildInfo"


func _export_begin(features: PackedStringArray, _is_debug: bool, path: String, _flags: int) -> void:
	var now := Time.get_datetime_dict_from_system()
	var commit := _git(["rev-parse", "--short", "HEAD"])
	if commit and _git(["status", "--porcelain"]):
		commit += "+"  # built with changes that are not committed
	_version = "%02d.%02d.%d %02d:%02d" % [now.day, now.month, now.year, now.hour, now.minute]
	if commit:
		_version += " · " + commit
	add_file(INFO_PATH, JSON.stringify({"version": _version}).to_utf8_buffer(), false)
	_html_path = path if features.has("web") and path.get_extension() == "html" else ""


## Godot has written the page by now.
func _export_end() -> void:
	if _html_path.is_empty():
		return
	var html := FileAccess.get_file_as_string(_html_path)
	var head := FileAccess.get_file_as_string(WEB_HEAD).replace("@VERSION@", _version)
	if not html.contains("</head>") or head.is_empty():
		push_error("Cannot add the version to " + _html_path)
		return
	var file := FileAccess.open(_html_path, FileAccess.WRITE)
	file.store_string(html.replace("</head>", head + "</head>"))


func _git(arguments: PackedStringArray) -> String:
	var output: Array = []
	var folder := ProjectSettings.globalize_path("res://")
	if OS.execute("git", PackedStringArray(["-C", folder]) + arguments, output) != 0:
		return ""
	return (output[0] as String).strip_edges()
