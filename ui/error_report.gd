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
const TIMEOUT := 45.0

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
		{"name": "driving.csv", "text": driving.get_csv()},
		{"name": "events.txt", "text": driving.get_events()},
	]
	if screenshot and not screenshot.is_empty():
		files.append({"name": "screenshot.jpg", "base64": Marshalls.raw_to_base64(_make_jpg())})
	var report := {
		"game": ProjectSettings.get_setting("application/config/name"),
		"version": BuildInfo.get_version(),
		"message": message,
		"info": info,
		"files": files,
	}
	var headers: PackedStringArray = ["Content-Type: application/json"]
	# The server wants to see where a report comes from. Browsers say so themselves.
	if not OS.has_feature("web"):
		headers.append("Referer: " + server + "/")
	var error := _request.request(server + PATH, headers, HTTPClient.METHOD_POST, JSON.stringify(report))
	if error:
		_on_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, [], [])


func _make_jpg() -> PackedByteArray:
	var picture := screenshot.duplicate() as Image
	var scale := float(PICTURE_SIZE) / maxi(picture.get_width(), picture.get_height())
	if scale < 1.0:
		picture.resize(maxi(roundi(picture.get_width() * scale), 1), maxi(roundi(picture.get_height() * scale), 1),
				Image.INTERPOLATE_BILINEAR)
	picture.convert(Image.FORMAT_RGB8)
	return picture.save_jpg_to_buffer(PICTURE_QUALITY)


func _on_completed(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	busy = false
	var problem := ""
	if result != HTTPRequest.RESULT_SUCCESS:
		problem = "Keine Verbindung zum Server. Bist du online?"
	elif code == 429:
		problem = "Gerade kommen zu viele Meldungen an. Bitte versuche es später noch einmal."
	elif code != 200:
		problem = "Der Server hat die Meldung nicht angenommen (Fehler %d)." % code
	finished.emit(problem)
