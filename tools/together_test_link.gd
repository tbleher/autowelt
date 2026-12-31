extends PeerLink
## Connects two games on this computer for together_test.gd, with the delays, pauses and losses of a
## bad Wi-Fi. It also carries the test's own messages.

const LOSS := 0.05

## What the test in the other game says: `told` is called with a Dictionary.
var told := Callable()
## Lets nothing through, like a tablet that is showing something else.
var silent := false

## Added to the ports: two tests at once need different ones.
var port_shift := 0
## Every game in a test needs codes of its own.
static var next_code := 420
## What the other game must join with. A link that goes on with the code of another one shows that one's
## code, but needs a port of its own here.
var real_code := ""
var shown_code := ""

var _socket := PacketPeerUDP.new()
var _connected := false
var _queue: Array[Array] = []
## When the other game was last heard.
var heard := 0
var _last_sure := 0.0
var _fast: Array[PackedByteArray] = []
var _sure := PackedStringArray()


func host(_for_more := false, previous: PeerLink = null) -> void:
	real_code = "%04d" % next_code
	next_code += 1
	shown_code = previous.shown_code if previous else real_code
	_open(_get_port(real_code), _get_port(real_code) + 1)
	code_ready.emit(shown_code)


func join(code: String) -> void:
	_open(_get_port(code) + 1, _get_port(code))


func close() -> void:
	if is_open:
		is_open = false
		closed.emit("")


func send_fast(data: PackedByteArray) -> void:
	if randf() > LOSS:
		_send(0, data, _now() + _delay())


func send_sure(text: String) -> void:
	_last_sure = maxf(_now() + _delay(), _last_sure + 0.0001)
	_send(1, text.to_utf8_buffer(), _last_sure)


## For the test; without delay, and it works while the link is silent.
func tell(message: Dictionary) -> void:
	_put(2, var_to_bytes(message))


func take_fast() -> Array[PackedByteArray]:
	var list := _fast
	_fast = []
	return list


func take_sure() -> PackedStringArray:
	var list := _sure
	_sure = PackedStringArray()
	return list


## Mostly 5 to 15 ms, now and then 60 more.
func _delay() -> float:
	return randf_range(0.005, 0.015) + (0.06 if randf() < 0.03 else 0.0)


func _now() -> float:
	return Time.get_ticks_usec() / 1e6


func _get_port(code: String) -> int:
	return 47811 + port_shift + (int(code) - 420) * 2


func _open(own: int, other: int) -> void:
	# Loading a level blocks a game for seconds: with a small buffer, messages for certain arrival got lost.
	if _socket.bind(own, "127.0.0.1", 1 << 22) != OK:
		push_error("Port %d is taken" % own)
	_socket.set_dest_address("127.0.0.1", other)


func _send(kind: int, data: PackedByteArray, at: float) -> void:
	if not silent:
		_queue.append([at, kind, data])


func _put(kind: int, data: PackedByteArray) -> void:
	_socket.put_packet(PackedByteArray([kind]) + data)


func _process(_delta: float) -> void:
	if not _connected:
		_put(3, [])
	var left: Array[Array] = []
	for entry in _queue:
		if entry[0] <= _now():
			_put(entry[1], entry[2])
		else:
			left.append(entry)
	_queue = left
	while _socket.get_available_packet_count() > 0:
		var data := _socket.get_packet()
		if data.is_empty():
			continue
		heard = Time.get_ticks_msec()
		if not _connected:
			_connected = true
			_put(3, [])
			answered.emit()
			is_open = true
			opened.emit()
		var content := data.slice(1)
		match data[0]:
			0 when not silent:
				_fast.append(content)
			1:
				_sure.append(content.get_string_from_utf8())
			2:
				told.call(bytes_to_var(content))
