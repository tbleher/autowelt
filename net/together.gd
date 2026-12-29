class_name Together
extends Node
## Two players drive together, each on their own device ("Zusammen fahren" in the menu). Each
## device decides about its own car and tells the other 30 times a second where it is; there a
## second car follows (RemoteDriver). They share the ball (BallShare). Everything else (animals, traffic, ferry, what was
## built) each device has for itself. A child of Game, it goes on while the game is paused:
## a player in the menu does not stop the other one, whose car just stands still.

signal changed
## Something to tell the player, in German.
signal notice(text: String)

enum Phase { OFF, OPENING, WAITING, JOINING, CONNECTED }

## Raise this when what the devices tell each other changes.
const PROTOCOL := 2
## A state is sent every so many physics steps.
const SEND_EVERY := 2
## Without news for so long the other car vanishes, and after a while the connection is given up.
## A tablet whose player looks at something else for a moment comes back.
const QUIET_TIME := 3.0
const LOST_TIME := 60.0
const PING_INTERVAL := 1.0
const VALUES_KEPT := 200
## Colour of the other car when both players drive the same vehicle, and of its dot on the minimap.
const OTHER_COLOR := Color(0.05, 0.72, 0.7)
## Remembered places of the other car: distance between them, and their number.
const TRAIL_SPACING := 8.0
const TRAIL_LENGTH := 12

var phase := Phase.OFF
var code := ""
## Why the last attempt or connection ended, or "".
var problem := ""
## The other device's car on this device, or null while it is somewhere else.
var other_car: Car
## Makes the connection; the tests put in their own.
var make_link := func() -> PeerLink: return WebLink.new()

var _game: Game
var _car: Car
var _link: PeerLink
var _guest := false
var _visit := 0
var _jump := 0
var _last_place := Vector3.INF
## Level and visit of the other device, its last state and that car's good places.
var _their_level := ""
var _their_visit := -1
var _state: CarState
var _ball: BallShare
var _trail: Array[Transform3D] = []
var _greeted := false
var _repainted := false
## The guest is taken to the host once, when it is known where that is.
var _go_there := false
var _going := false
var _silence := 0.0
var _ping_wait := 0.0
var _taking_hour := false
var _round_trips: PackedFloat32Array = []
var _pauses: PackedFloat32Array = []


## Whether this build can connect to other devices.
static func is_possible() -> bool:
	return WebLink.is_possible()


func setup(game: Game, car: Car) -> void:
	name = "Together"
	_game = game
	_car = car
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Before the cars, so that they get this step's state.
	process_physics_priority = -3
	game.level_loading.connect(func(_name: String) -> void:
		_remove_car()
		_last_place = Vector3.INF)
	game.level_changed.connect(_on_level_changed)
	game.time_of_day.changed.connect(func() -> void:
		if _greeted and not _taking_hour:
			_say({"hour": game.time_of_day.hour}))


## Shows a code for the other device.
func host() -> void:
	_begin(false)
	_link.host()


func join(typed: String) -> void:
	_begin(true)
	_link.join(typed)


## Ends the connection or the attempt.
func leave() -> void:
	if phase == Phase.OFF:
		return
	if phase == Phase.CONNECTED:
		_say({"bye": true})
		# Time for that to leave.
		var link := _link
		_link = null
		link.closed.disconnect(_on_closed)
		get_tree().create_timer(0.5).timeout.connect(link.close)
		_dispose(link)
	_finish("")


func is_connected_to_other() -> bool:
	return phase == Phase.CONNECTED


## Whether the other player drives in the same level.
func is_same_level() -> bool:
	return _their_level != "" and _their_level == _game.get_level_path()


## Where the other player is, for the menu.
func get_their_level_name() -> String:
	return _game.level_names.get(_their_level, "")


## Puts the player's car beside the other one, in its level.
func go_to_other() -> void:
	if phase != Phase.CONNECTED or _going:
		return
	if not is_same_level():
		var index := _find_level(_their_level)
		if index < 0:
			notice.emit("Diese Strecke gibt es hier nicht")
			return
		_going = true
		await _game.change_level(index)
		_going = false
	# In the new level, once the next state tells where.
	_go_there = true


## How good the connection is, for the device information; "" without one.
func describe() -> String:
	if phase != Phase.CONNECTED:
		return ""
	return "verbunden, hin und zurück %s, Pausen zwischen Nachrichten %s" % [_spread(_round_trips), _spread(_pauses)]


static func _spread(values: PackedFloat32Array) -> String:
	if values.is_empty():
		return "nicht gemessen"
	var sorted := values.duplicate()
	sorted.sort()
	return "meist %d ms, 95 %% unter %d ms, längstens %d ms" % [roundi(sorted[sorted.size() / 2]),
			ceili(sorted[int(sorted.size() * 0.95)]), ceili(sorted[-1])]


func _begin(guest: bool) -> void:
	leave()
	_guest = guest
	_ball = BallShare.new(_car, guest)
	problem = ""
	code = ""
	phase = Phase.JOINING if guest else Phase.OPENING
	_link = make_link.call()
	_link.code_ready.connect(func(text: String) -> void:
		code = text
		phase = Phase.WAITING
		changed.emit())
	_link.opened.connect(_on_opened)
	_link.closed.connect(_on_closed)
	add_child(_link)
	changed.emit()


func _on_opened() -> void:
	phase = Phase.CONNECTED
	_silence = 0.0
	_say({"hello": PROTOCOL, "hour": _game.time_of_day.hour})
	_say_level()
	notice.emit("Verbunden!")
	changed.emit()


func _on_closed(reason: String) -> void:
	_dispose(_link)
	_link = null
	var was_connected := phase == Phase.CONNECTED
	_finish(reason)
	if was_connected:
		notice.emit("Verbindung beendet")


func _finish(reason: String) -> void:
	if _link:
		_link.closed.disconnect(_on_closed)
		_link.close()
		_dispose(_link)
		_link = null
	problem = reason
	phase = Phase.OFF
	code = ""
	_their_level = ""
	_their_visit = -1
	_state = null
	if _ball:
		_ball.finish()
		_ball = null
	_trail.clear()
	_greeted = false
	_go_there = false
	_round_trips.clear()
	_pauses.clear()
	_remove_car()
	changed.emit()


## Frees a link once nothing it has begun can still be waiting.
func _dispose(link: PeerLink) -> void:
	get_tree().create_timer(30.0).timeout.connect(link.queue_free)


func _on_level_changed(_level: Level) -> void:
	_visit += 1
	if _ball:
		_ball.enter()
	_say_level()


func _say(message: Dictionary) -> void:
	if _link and phase == Phase.CONNECTED:
		_link.send_sure(JSON.stringify(message))


func _say_level() -> void:
	_say({"level": _game.get_level_path(), "visit": _visit & 0xff})


func _physics_process(delta: float) -> void:
	if phase != Phase.CONNECTED:
		return
	for text in _link.take_sure():
		_listen(text)
		if phase != Phase.CONNECTED:
			return
	for data in _link.take_fast():
		var state := CarState.from_bytes(data)
		if state:
			_take(state)
			continue
		var ball := BallState.from_bytes(data)
		if ball and ball.visit == _their_visit and is_same_level() and not _going:
			_ball.take(ball)
	_silence += delta
	if _silence > LOST_TIME:
		_link.close()
		return
	if _silence > QUIET_TIME and other_car:
		_remove_car()
		notice.emit("Das andere Auto macht Pause")
	_note_jumps(delta)
	if _greeted and Engine.get_physics_frames() % SEND_EVERY == 0:
		_link.send_fast(_get_state().to_bytes())
	_share_ball(delta)
	_ping_wait -= delta
	if _ping_wait <= 0.0:
		_ping_wait = PING_INTERVAL
		_say({"ping": Time.get_ticks_msec()})


## While this game is paused its ball stands still, so the other device takes charge of it.
func _share_ball(delta: float) -> void:
	if get_tree().paused or _going:
		return
	var here := is_same_level() and is_instance_valid(other_car)
	_ball.update(get_tree().get_first_node_in_group(KickBall.GROUP) as KickBall,
			other_car.driver as RemoteDriver if here else null, delta)
	if _greeted and is_same_level() and Engine.get_physics_frames() % SEND_EVERY == 0:
		var state := _ball.get_state(_visit)
		if state:
			_link.send_fast(state.to_bytes())


## A message for certain arrival. It comes from another device: anything may be in it.
func _listen(text: String) -> void:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return
	var message: Dictionary = json.data
	if message.has("hello"):
		if message.hello != PROTOCOL:
			_say({"hello": PROTOCOL})
			_finish("Auf den Geräten laufen verschiedene Versionen des Spiels. Lade auf beiden die neueste.")
			return
		_greeted = true
		_go_there = _guest
	if message.get("ping") is float:
		_say({"pong": message.ping})
	if message.get("pong") is float:
		_keep(_round_trips, clampf(Time.get_ticks_msec() - message.pong, 0.0, 99999.0))
	if message.get("hour") is float and (_guest or not message.has("hello")):
		_taking_hour = true
		_game.time_of_day.hour = clampf(message.hour, 0.0, 24.0)
		_taking_hour = false
	if message.get("level") is String and message.get("visit") is float:
		_their_visit = int(message.visit) & 0xff
		_trail.clear()
		_state = null
		_remove_car()
		var first := _their_level == ""
		_their_level = message.level
		if is_same_level():
			_ball.welcome()
		if first and _guest:
			go_to_other()
		elif not first and get_their_level_name():
			notice.emit("Das andere Auto ist jetzt hier: " + get_their_level_name())
		changed.emit()
	if message.has("bye"):
		_finish("Das andere Gerät hat aufgehört.")
		notice.emit("Das andere Auto ist weggefahren")


func _keep(values: PackedFloat32Array, value: float) -> void:
	values.append(value)
	if values.size() > VALUES_KEPT:
		values.remove_at(0)


func _take(state: CarState) -> void:
	if state.visit != _their_visit:
		return
	_keep(_pauses, _silence * 1000.0)
	_silence = 0.0
	_state = state
	if not is_same_level() or _going:
		return
	if _go_there and not get_tree().paused:
		_go_there = false
		_place_beside(state.place)
	if not is_instance_valid(other_car):
		_make_car(state)
	if state.vehicle < other_car.vehicles.size():
		_dress(state.vehicle)
	if maxi(other_car.get_emergency_state(), 0) != state.emergency:
		other_car.set_emergency_state(state.emergency)
	(other_car.driver as RemoteDriver).take(state)
	if state.place.basis.y.y > 0.95 and (_trail.is_empty()
			or _trail.back().origin.distance_to(state.place.origin) > TRAIL_SPACING):
		_trail.append(state.place)
		if _trail.size() > TRAIL_LENGTH:
			_trail.pop_front()


## Shows the other player's vehicle, in another colour if it is the same as the player's own.
func _dress(vehicle: int) -> void:
	var repaint := vehicle == _car.selected
	if other_car.selected == vehicle and _repainted == repaint:
		return
	_repainted = repaint
	other_car.select_vehicle(vehicle)
	if repaint:
		(other_car.get_node("Model") as CarModel).paint(OTHER_COLOR)


func _get_state() -> CarState:
	var state := CarState.new()
	state.step = Engine.get_physics_frames()
	state.visit = _visit
	state.jump = _jump
	state.place = _car.global_transform
	state.vehicle = _car.selected
	state.emergency = maxi(_car.get_emergency_state(), 0)
	state.held = _car.held or get_tree().paused
	if not get_tree().paused:
		state.velocity = _car.linear_velocity
		state.spin = _car.angular_velocity
		state.throttle = _car.throttle_input
		state.brake = _car.brake_input
		state.steer = _car.steer_input
		state.handbrake = _car.handbrake_on
	return state


## Rescues and the like, which the other device must not take for driving.
func _note_jumps(delta: float) -> void:
	var here := _car.global_position
	if _last_place != Vector3.INF and here.distance_to(_last_place) > 2.0 + _car.linear_velocity.length() * delta * 2.0:
		_jump += 1
	_last_place = here


func _make_car(state: CarState) -> void:
	other_car = (load(_car.scene_file_path) as PackedScene).instantiate() as Car
	other_car.name = "OtherCar"
	other_car.remove_from_group(&"player")
	other_car.add_to_group(KickBall.OTHER_PLAYER)
	# Traffic keeps clear of it, and the minimap shows it, also at the edge.
	other_car.add_to_group(Race.DOT_GROUP)
	other_car.set_meta(Minimap.FRIEND, true)
	other_car.set_meta(Race.DOT_COLOR, OTHER_COLOR)
	other_car.selected = clampi(state.vehicle, 0, other_car.vehicles.size() - 1)
	_repainted = false
	other_car.remote = true
	# Its level may stop while the player is in the menu, but this node does not.
	other_car.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(other_car)
	other_car.driver = RemoteDriver.new(other_car, _car)
	other_car.enter_world(_game.get_level(), state.place)
	# The keys for siren, lights and vehicles are the player's.
	for node: Node in [other_car] + other_car.find_children("*", "", true, false):
		node.set_process_unhandled_input(false)
	changed.emit()


func _remove_car() -> void:
	if is_instance_valid(other_car):
		other_car.queue_free()
		remove_child(other_car)
	other_car = null


func _find_level(path: String) -> int:
	for i in _game.levels.size():
		if _game._to_path(_game.levels[i]) == path:
			return i
	return -1


## Beside the other car if there is flat, free ground, else where it has driven before.
func _place_beside(other: Transform3D) -> void:
	var forward := other.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.1 else Vector3.BACK
	var left := Vector3.UP.cross(forward)
	for shift: Vector2 in [Vector2(4, 0), Vector2(-4, 0), Vector2(4, -4), Vector2(-4, -4), Vector2(0, -8),
			Vector2(6, 0), Vector2(-6, 0), Vector2(0, -12), Vector2(0, 9)]:
		var place := _find_ground(other.origin + left * shift.x + forward * shift.y, forward)
		if place != Transform3D.IDENTITY and has_room(_car, place, 7):
			_car.start_again_at(place)
			return
	for i in range(_trail.size() - 1, -1, -1):
		if _trail[i].origin.distance_to(other.origin) > 6.0 and has_room(_car, _trail[i], 7):
			_car.start_again_at(_trail[i])
			return
	notice.emit("Beim anderen Auto ist gerade kein Platz")


## A place standing on flat, dry ground near this point, or IDENTITY.
func _find_ground(point: Vector3, forward: Vector3) -> Transform3D:
	var space := _car.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 3.0, point + Vector3.DOWN * 4.0, 1, [_car.get_rid()])
	var hit := space.intersect_ray(query)
	if hit.is_empty() or hit.normal.y < cos(deg_to_rad(_car.max_rescue_slope)):
		return Transform3D.IDENTITY
	for water: Water in get_tree().get_nodes_in_group(Water.GROUP):
		var local := water.to_local(hit.position)
		if absf(local.x) < water.size.x / 2.0 and absf(local.z) < water.size.y / 2.0 and local.y < -0.3:
			return Transform3D.IDENTITY
	var up: Vector3 = hit.normal
	var side := up.cross(forward).normalized()
	return Transform3D(Basis(side, up, side.cross(up)), hit.position + up * 0.4)


## Whether nothing on these layers is where a car would stand.
static func has_room(car: Car, place: Transform3D, mask: int) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	# The biggest vehicle, without the lowest part, which uneven ground may reach into.
	box.size = Vector3(2.6, 1.2, 5.5)
	query.shape = box
	query.transform = Transform3D(place.basis, place.origin + place.basis.y * 1.4)
	query.collision_mask = mask
	query.exclude = [car.get_rid()]
	return car.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
