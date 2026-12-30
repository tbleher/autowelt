class_name WebLink
extends PeerLink
## Connects two browsers directly (WebRTC). They find each other through the web server
## (tools/server/meet.py), which passes on one letter each way; the game's data goes from
## device to device. Only in the web build: the desktop would need Godot's webrtc-native add-on.

const FAILED := ("Die Geräte haben sich nicht gefunden. Sind alle im selben WLAN? "
		+ "Manche Gast-WLANs lassen Geräte nicht miteinander sprechen.")
const NO_SERVER := "Keine Verbindung zum Server. Bist du online?"
const WRONG_CODE := "Dieser Code gilt nicht mehr. Lass dir auf dem ersten Gerät einen neuen anzeigen."
const EXPIRED := "Der Code ist abgelaufen."
const BUSY := "Gerade kommt noch ein anderes Gerät dazu. Versuche es gleich noch einmal."
const TOO_MANY := "Gerade versuchen es zu viele. Bitte warte eine Minute."
## Seconds for collecting the own addresses; all useful ones come at once.
const GATHER_TIME := 4.0
## Seconds between questions whether somebody has typed the code.
const ASK_INTERVAL := 1.5
## The same for further players, while the others are driving already.
const ASK_INTERVAL_MORE := 2.5
## Seconds to wait while others are joining with the same code.
const BUSY_TIME := 30.0
## A code is valid for ten minutes on the server.
const CODE_TIME := 590.0
const CONNECT_TIME := 25.0
## Bigger messages than this are not from this game.
const MAX_MESSAGE := 4000

var _peer: WebRTCPeerConnection
var _fast: WebRTCDataChannel
var _sure: WebRTCDataChannel
var _description := {}
var _candidates := PackedStringArray()
var _ended := false
## The code and its key while this link has a code that others may use later.
var _room := {}


static func is_possible() -> bool:
	return OS.has_feature("web")


func host(for_more := false, previous: PeerLink = null) -> void:
	if previous is WebLink:
		_room = previous._room
		previous._room = {}
	var again := not _room.is_empty()
	if not await _start():
		return
	_peer.create_offer()
	var letter := await _write_letter()
	if _ended:
		return
	var question := {"do": "open", "offer": letter}
	if for_more:
		question.more = true
	question.merge(_room)
	var room := await _ask(question)
	if _ended:
		return
	if for_more:
		_room = {"code": room.code, "key": room.key}
	var code: String = room.code
	code_ready.emit(code)
	var asked := Time.get_ticks_msec()
	while not _ended:
		await get_tree().create_timer(ASK_INTERVAL_MORE if again else ASK_INTERVAL).timeout
		if _ended:
			return
		var answer: Variant = (await _ask({"do": "wait", "code": code, "key": room.key})).get("answer")
		if _ended:
			return
		if answer is String:
			_peer.set_remote_description("answer", answer)
			_wait_until_open()
			answered.emit()
			return
		if Time.get_ticks_msec() - asked > CODE_TIME * 1000.0:
			_end(EXPIRED)


func join(code: String) -> void:
	if not await _start():
		return
	var begin := Time.get_ticks_msec()
	var room := await _ask({"do": "join", "code": code})
	while not _ended and room.has("busy"):
		if Time.get_ticks_msec() - begin > BUSY_TIME * 1000.0:
			_end(BUSY)
			return
		await get_tree().create_timer(1.0).timeout
		if not _ended:
			room = await _ask({"do": "join", "code": code})
	if _ended:
		return
	# The browser makes the answer by itself.
	_peer.set_remote_description("offer", room.offer)
	var letter := await _write_letter()
	if _ended:
		return
	await _ask({"do": "answer", "code": code, "key": room.key, "answer": letter})
	if not _ended:
		_wait_until_open()


func close() -> void:
	_end("")


func end_code() -> void:
	if _room:
		# Nobody waits for the answer; without it the code ends after ten minutes.
		_send_question({"do": "close"}.merged(_room))
		_room = {}


func send_fast(data: PackedByteArray) -> void:
	# Whatever has not left yet is out of date already.
	if is_open and _fast.get_buffered_amount() < 1000:
		_fast.put_packet(data)


func send_sure(text: String) -> void:
	if is_open:
		_sure.put_packet(text.to_utf8_buffer())


func take_fast() -> Array[PackedByteArray]:
	return _take(_fast)


func take_sure() -> PackedStringArray:
	var texts := PackedStringArray()
	for data in _take(_sure):
		texts.append(data.get_string_from_utf8())
	return texts


func _take(channel: WebRTCDataChannel) -> Array[PackedByteArray]:
	var list: Array[PackedByteArray] = []
	while is_open and channel.get_available_packet_count() > 0:
		var data := channel.get_packet()
		if data.size() <= MAX_MESSAGE:
			list.append(data)
	return list


func _process(_delta: float) -> void:
	if _peer == null or _ended:
		return
	_peer.poll()
	var state := _peer.get_connection_state()
	if is_open:
		if state in [WebRTCPeerConnection.STATE_FAILED, WebRTCPeerConnection.STATE_CLOSED] \
				or _sure.get_ready_state() >= WebRTCDataChannel.STATE_CLOSING:
			_end("Die Verbindung ist abgebrochen.")
	elif _fast.get_ready_state() == WebRTCDataChannel.STATE_OPEN \
			and _sure.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
		is_open = true
		opened.emit()


func _start() -> bool:
	var stun: Dictionary = await _ask({"do": "stun"})
	if _ended:
		return false
	var location: JavaScriptObject = JavaScriptBridge.get_interface("location")
	_peer = WebRTCPeerConnection.new()
	_peer.session_description_created.connect(func(type: String, sdp: String) -> void:
		_description = {"sdp": sdp}
		_peer.set_local_description(type, sdp))
	_peer.ice_candidate_created.connect(func(_media: String, _index: int, text: String) -> void:
		if text:
			_candidates.append(text))
	_peer.initialize({"iceServers": [{"urls": ["stun:%s:%d" % [location.hostname, int(stun.port)]]}]})
	# Both sides make the same two channels, so none has to be announced.
	_fast = _peer.create_data_channel("cars", {"negotiated": true, "id": 1, "ordered": false, "maxRetransmits": 0})
	_sure = _peer.create_data_channel("talk", {"negotiated": true, "id": 2})
	if _fast == null or _sure == null:
		_end("Dieser Browser kann sich nicht mit anderen Geräten verbinden.")
		return false
	return true


## The own description with all addresses in it, so that one letter each way is enough.
func _write_letter() -> String:
	var begin := Time.get_ticks_msec()
	while not _ended and Time.get_ticks_msec() - begin < GATHER_TIME * 1000.0:
		if _description and _peer.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE:
			break
		await get_tree().process_frame
	if _ended:
		return ""
	if _description.is_empty():
		_end(FAILED)
		return ""
	var letter: String = _description.sdp
	if not letter.ends_with("\n"):
		letter += "\r\n"
	for candidate in _candidates:
		letter += "a=%s\r\n" % candidate.trim_prefix("a=")
	return letter


func _wait_until_open() -> void:
	await get_tree().create_timer(CONNECT_TIME).timeout
	if not is_open:
		_end(FAILED)


## Asks the web server. Ends the link and returns {} if that fails.
func _ask(question: Dictionary) -> Dictionary:
	var result: Array = await _send_question(question).request_completed
	if _ended:
		return {}
	var code: int = result[1]
	if result[0] == HTTPRequest.RESULT_SUCCESS and code == 200:
		var json := JSON.new()
		if json.parse((result[3] as PackedByteArray).get_string_from_utf8()) == OK and json.data is Dictionary:
			return json.data
	if code == 409 and question.do == "join":
		return {"busy": true}
	if code == 404 and question.do == "join":
		_end(WRONG_CODE)
	elif code == 404 and question.do in ["wait", "open"]:
		_end(EXPIRED)
	elif code == 429:
		_end(TOO_MANY)
	else:
		_end(NO_SERVER if code == 0 else "Der Server hat nicht richtig geantwortet (Fehler %d)." % code)
	return {}


func _send_question(question: Dictionary) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.timeout = 15.0
	add_child(request)
	request.request_completed.connect(request.queue_free.unbind(4))
	# Beside the game's own page.
	var location: JavaScriptObject = JavaScriptBridge.get_interface("location")
	var folder := str(location.origin) + str(location.pathname).get_base_dir().trim_suffix("/")
	request.request(folder + "/treffpunkt/meet.py", ["Content-Type: application/json"],
			HTTPClient.METHOD_POST, JSON.stringify(question))
	return request


func _end(problem: String) -> void:
	if _ended:
		return
	_ended = true
	end_code()
	is_open = false
	if _peer:
		_peer.close()
	closed.emit(problem)
