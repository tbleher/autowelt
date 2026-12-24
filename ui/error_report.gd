class_name ErrorReport
extends Node
## Sends an error report to the games server, which turns it into a mail
## (tools/server/report.py). Nothing is sent before the player asks for it.

## Emitted with an empty text, or with what went wrong, for the player.
signal finished(problem: String)

const SERVER := "https://spiele.fam-bleher.de"
const PATH := "/fehlerbericht"
## The screenshot is made smaller than this before sending.
const PICTURE_SIZE := 1280
const PICTURE_QUALITY := 0.8
## Size if it must be a PNG, which is much bigger; the server takes 3 MB in all.
const PNG_SIZE := 800
const TIMEOUT := 45.0

## JSON.stringify writes these as they are, which is not valid JSON: the server once
## refused such reports. They come from error messages of the browser, for example.
static var _control_characters := RegEx.create_from_string("[\\x00-\\x08\\x0b\\x0c\\x0e-\\x1f\\x7f]")

## Where to send reports. The web build uses the server it was loaded from.
var server := SERVER
## The game as it was before the menu opened, or null.
var screenshot: Image
var busy := false

var _request := HTTPRequest.new()


func _ready() -> void:
	_request.timeout = TIMEOUT
	_request.request_completed.connect(_on_completed)
	add_child(_request)
	var page := BuildInfo.get_page()
	if page:
		server = str(page.origin)


## Call before the menu is shown. Takes a moment, as the graphics chip must finish.
func take_screenshot() -> void:
	screenshot = null
	# The headless test drives have no picture.
	if DisplayServer.get_name() != "headless":
		screenshot = get_viewport().get_texture().get_image()


func send(message: String, info: String, driving: DrivingLog) -> void:
	if busy:
		return
	busy = true
	var files: Array[Dictionary] = [
		{"name": "driving.csv", "text": _clean(driving.get_csv())},
		{"name": "events.txt", "text": _clean(driving.get_events())},
		# Which touches and mouse events arrived, for errors that happen on one browser only.
		{"name": "input.txt", "text": _clean(driving.get_input())},
	]
	# What the player has built, to rebuild it when an error has to do with it
	# (tools/load_bauwerke.gd puts it into the own game).
	var bauwerke := Building.collect_for_report(get_tree())
	if not bauwerke.is_empty():
		files.append({"name": "bauwerke.json", "text": _clean(JSON.stringify(bauwerke, "\t"))})
	if screenshot and not screenshot.is_empty():
		# Without a usable picture the report goes without one; the server would refuse all of it.
		var data := _make_picture()
		if data:
			files.append({"name": "screenshot." + PictureFile.get_format(data), "base64": Marshalls.raw_to_base64(data)})
		else:
			info += "\nBildschirmfoto: konnte nicht gepackt werden"
	var report := {
		"game": ProjectSettings.get_setting("application/config/name"),
		"version": BuildInfo.get_version(),
		"message": _clean(message),
		"info": _clean(info),
		"files": files,
	}
	var headers: PackedStringArray = ["Content-Type: application/json"]
	# The server wants to see where a report comes from. Browsers say so themselves.
	if not OS.has_feature("web"):
		headers.append("Referer: " + server + "/")
	var error := _request.request(server + PATH, headers, HTTPClient.METHOD_POST, JSON.stringify(report))
	if error:
		_on_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, [], [])


static func _clean(text: String) -> String:
	return _control_characters.sub(text, "", true)


func _make_picture() -> PackedByteArray:
	var data := PictureFile.encode(_get_smaller(PICTURE_SIZE), PICTURE_QUALITY, ["jpg"])
	return data if data else PictureFile.encode(_get_smaller(PNG_SIZE), PICTURE_QUALITY, ["png"])


func _get_smaller(size: int) -> Image:
	var picture := screenshot.duplicate() as Image
	var scale := float(size) / maxi(picture.get_width(), picture.get_height())
	if scale < 1.0:
		picture.resize(maxi(roundi(picture.get_width() * scale), 1), maxi(roundi(picture.get_height() * scale), 1),
				Image.INTERPOLATE_BILINEAR)
	picture.convert(Image.FORMAT_RGB8)
	return picture


func _on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	busy = false
	var problem := ""
	if result != HTTPRequest.RESULT_SUCCESS:
		problem = "Keine Verbindung zum Server. Bist du online?"
	elif code == 429:
		problem = "Gerade kommen zu viele Meldungen an. Bitte versuche es später noch einmal."
	elif code != 200:
		# The reason is English, for the developer.
		var reason := "Fehler %d" % code
		var json := JSON.new()
		if json.parse(body.get_string_from_utf8()) == OK and json.data is Dictionary:
			reason += ": " + str(json.data.get("error", "?"))
		problem = "Der Server hat die Meldung nicht angenommen (%s)." % reason
	finished.emit(problem)
