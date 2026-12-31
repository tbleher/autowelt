class_name Together
extends Node
## Up to four players drive together, each on their own device ("Zusammen fahren" in the menu). Each
## device decides about its own car and tells the others 30 times a second where it is; there another
## car follows (RemoteDriver). They share the ball (BallShare) and build together (BuildShare). Everything else (animals, traffic,
## ferry) each device has for itself. A child of Game, it goes on while the game is paused:
## a player in the menu does not stop the others, for whom that car just stands still.
##
## Every device is connected to every other one. The player with the lowest number shows a code, the same
## for all while there is room; who has typed it is introduced to the rest: each of them opens a code of its own, which nobody sees.

signal changed
## Something to tell the player, in German.
signal notice(text: String)

enum Phase { OFF, OPENING, WAITING, JOINING, CONNECTED }

const MAX_PLAYERS := 4
## Raise this when what the devices tell each other changes.
const PROTOCOL := 4
## A state is sent every so many physics steps.
const SEND_EVERY := 2
## Without news for so long the other car vanishes, and after a while the connection is given up.
## A tablet whose player looks at something else for a moment comes back.
const QUIET_TIME := 3.0
const LOST_TIME := 60.0
const PING_INTERVAL := 1.0
## Colours of the other cars' dots on the minimap, and of the cars themselves where they could be
## mixed up. Each device gives them to the others in the order they came.
const COLORS: Array[Color] = [Color(0.05, 0.72, 0.7), Color(1.0, 0.5, 0.05), Color(0.6, 0.25, 0.85)]
const COLOR_NAMES: PackedStringArray = ["türkise", "orange", "lila"]
const WRONG_VERSION := "Auf den Geräten laufen verschiedene Versionen des Spiels. Lade auf allen die neueste."
## Remembered places of the other car: distance between them, and their number.
const TRAIL_SPACING := 8.0
const TRAIL_LENGTH := 12

var phase := Phase.OFF
## The code to show, or "". Also while connected, for one more player.
var code := ""
## Why the last attempt or connection ended, or "".
var problem := ""
## The devices this one is connected to.
var partners: Array[Partner] = []
## This player's number, or -1 until the inviter has told it. The lowest decides in a tie.
var number := -1
## Makes the connection; the tests put in their own.
var make_link := func() -> PeerLink: return WebLink.new()

var _game: Game
var _car: Car
## The connection for the code shown or typed. When somebody has typed the code shown, that connection
## goes to `_arriving` until it is open, and a new one waits here with the same code.
var _link: PeerLink
var _arriving: Array[PeerLink] = []
## Connections being made to players that the inviter has introduced, by their number.
var _meetings: Dictionary[int, PeerLink] = {}
## Who has been given a second code because the first one failed.
var _second_tries: Array[int] = []
## The highest number given to anyone from here.
var _highest := 0
var _visit := 0
var _jump := 0
var _last_place := Vector3.INF
var _ball: BallShare
var _build: BuildShare
## The player is taken to this one's car once it is known where that is.
var _go_to: Partner
var _going := false
var _ping_wait := 0.0
var _taking_hour := false


## Whether this build can connect to other devices.
static func is_possible() -> bool:
	return WebLink.is_possible()


func setup(game: Game, car: Car) -> void:
	name = "Together"
	_game = game
	_car = car
	_build = BuildShare.new(game, car, _say_all, func(data: PackedByteArray) -> void:
		_send_fast(data, partners.filter(is_same_level)))
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Before the cars, so that they get this step's state.
	process_physics_priority = -3
	game.level_loading.connect(func(_name: String) -> void:
		for partner in partners:
			_remove_car(partner)
		_build.leave_level()
		_last_place = Vector3.INF)
	game.level_changed.connect(_on_level_changed)
	game.time_of_day.changed.connect(func() -> void:
		if not _taking_hour:
			_say_all({"hour": game.time_of_day.hour}))


## Shows a code for other devices; while connected, for more of them.
func host() -> void:
	if phase == Phase.CONNECTED:
		if not can_invite():
			return
		_drop_invitation()
	else:
		leave()
		number = 0
		_build.session = BuildShare.make_session()
		phase = Phase.OPENING
		_ball = BallShare.new(_car)
	problem = ""
	_invite()
	changed.emit()


## Waits for the next player, with the same code as the link before, if there was one.
func _invite(previous: PeerLink = null) -> void:
	_link = _make_link(Partner.Role.INVITED)
	var link := _link
	link.code_ready.connect(func(text: String) -> void:
		if link != _link:
			return
		code = text
		if phase == Phase.OPENING:
			phase = Phase.WAITING
		changed.emit())
	link.answered.connect(func() -> void:
		if link != _link:
			return
		_arriving.append(link)
		_link = null
		if partners.size() + _arriving.size() < MAX_PLAYERS - 1:
			_invite(link)
		else:
			code = ""
			link.end_code()
			changed.emit())
	link.host(true, previous)


func join(typed: String) -> void:
	leave()
	problem = ""
	phase = Phase.JOINING
	_ball = BallShare.new(_car)
	_link = _make_link(Partner.Role.INVITER)
	_link.join(typed)
	changed.emit()


## Whether one more player can be invited from this device.
func can_invite() -> bool:
	return is_connected_to_other() and partners.size() < MAX_PLAYERS - 1 \
			and partners.all(func(partner: Partner) -> bool: return partner.greeted and number < partner.number)


## Whether a code is on its way or shown for more players.
func is_inviting() -> bool:
	return is_connected_to_other() and _link != null


## Takes back the code for more players.
func stop_inviting() -> void:
	if is_inviting():
		_drop_invitation()
		changed.emit()


## Ends all connections or the attempt.
func leave() -> void:
	if phase == Phase.OFF:
		return
	_say_all({"bye": true})
	for partner: Partner in partners.duplicate():
		# Time for that to leave.
		partner.link.closed.disconnect(_on_closed)
		get_tree().create_timer(0.5).timeout.connect(partner.link.close)
		_forget(partner)
	_finish("")


func is_connected_to_other() -> bool:
	return phase == Phase.CONNECTED


## Whether that player drives in the same level.
func is_same_level(partner: Partner) -> bool:
	return partner.level != "" and partner.level == _game.get_level_path()


## Where that player is, for the menu.
func get_level_name(partner: Partner) -> String:
	return _game.level_names.get(partner.level, "")


## "andere" while there is only one other car, else its colour: "Das ... Auto".
func get_car_name(partner: Partner) -> String:
	return "andere" if partners.size() < 2 else COLOR_NAMES[partner.slot]


## Puts the player's car beside that one, in its level.
func go_to(partner: Partner) -> void:
	if partner not in partners or _going:
		return
	if not is_same_level(partner):
		var index := _find_level(partner.level)
		if index < 0:
			notice.emit("Diese Strecke gibt es hier nicht")
			return
		_going = true
		await _game.change_level(index)
		_going = false
	# In the new level, once the next state tells where.
	if partner in partners:
		_go_to = partner


## How good the connections are, for the device information; "" without one.
func describe() -> String:
	var lines: PackedStringArray = []
	for partner in partners:
		lines.append(("" if partners.size() == 1 else "das %s Auto: " % get_car_name(partner)) + partner.describe())
	return "" if lines.is_empty() else "verbunden, " + "; ".join(lines)


## A connection that adds a partner when it opens.
func _make_link(role: Partner.Role, its_number := -1) -> PeerLink:
	var link: PeerLink = make_link.call()
	link.opened.connect(_on_opened.bind(link, role, its_number))
	link.closed.connect(_on_closed.bind(link))
	add_child(link)
	return link


func _on_opened(link: PeerLink, role: Partner.Role, its_number: int) -> void:
	if link == _link:
		_link = null
		code = ""
	elif link in _arriving:
		_arriving.erase(link)
	elif _meetings.get(its_number) == link:
		_meetings.erase(its_number)
	else:
		link.close()  # given up already
		return
	if role == Partner.Role.INVITED:
		# Higher than all others, so that numbers tell who was here first.
		_highest = maxi(_highest, number)
		for partner in partners:
			_highest = maxi(_highest, partner.number)
		_highest += 1
		its_number = _highest
	var partner := Partner.new(link, role, its_number)
	while partners.any(func(other: Partner) -> bool: return other.slot == partner.slot):
		partner.slot += 1
	partners.append(partner)
	phase = Phase.CONNECTED
	problem = ""
	partner.say({"hello": PROTOCOL, "hour": _game.time_of_day.hour, "number": number, "you": its_number,
			"build": _build.session})
	partner.say(_get_level_message())
	notice.emit(("Verbunden!" if partners.size() == 1 else "Noch ein Auto ist dabei!")
			+ (" Code für weitere: " + code if code else ""))
	changed.emit()


## The connection has failed or ended by itself.
func _on_closed(reason: String, link: PeerLink) -> void:
	_dispose(link)
	if link == _link:
		_link = null
		code = ""
		problem = reason
		if partners.is_empty():
			_finish(reason)
		changed.emit()
		return
	if link in _arriving:
		_arriving.erase(link)
		problem = reason
		if phase == Phase.CONNECTED:
			notice.emit("Ein Gerät konnte nicht dazukommen")
		elif _link == null and _arriving.is_empty():
			_finish(reason)
		changed.emit()
		return
	var meeting: Variant = _meetings.find_key(link)
	if meeting != null:
		_meetings.erase(meeting)
		# The one with the lower number opens the codes.
		var inviter := _find_inviter()
		if meeting > number and inviter and meeting not in _second_tries:
			_second_tries.append(meeting)
			_open_meeting(inviter, meeting)
			return
		notice.emit("Zwei der Geräte finden sich nicht")
		return
	for partner: Partner in partners.duplicate():
		if partner.link == link:
			_lose(partner, reason, "Verbindung beendet")


## The player whose device brings the others together.
func _find_inviter() -> Partner:
	for partner in partners:
		if partner.role == Partner.Role.INVITER:
			return partner
	return null


func get_partner(its_number: int) -> Partner:
	for partner in partners:
		if partner.number == its_number:
			return partner
	return null


## One player less; without any other it is over, unless a code is shown.
func _lose(partner: Partner, reason: String, text: String) -> void:
	_forget(partner)
	if partners.is_empty():
		if _link and phase == Phase.CONNECTED:
			phase = Phase.WAITING if code else Phase.OPENING
			problem = reason
			_ball.finish()
		else:
			_finish(reason)
	notice.emit(text)
	changed.emit()


func _forget(partner: Partner) -> void:
	_remove_car(partner)
	partners.erase(partner)
	if _go_to == partner:
		_go_to = null
	if partner.link.closed.is_connected(_on_closed):
		partner.link.closed.disconnect(_on_closed)
	_dispose(partner.link)


func _drop_link(link: PeerLink) -> void:
	link.closed.disconnect(_on_closed)
	link.opened.disconnect(_on_opened)
	link.close()
	_dispose(link)


func _drop_invitation() -> void:
	if _link:
		_drop_link(_link)
	_link = null
	code = ""


func _finish(reason: String) -> void:
	_drop_invitation()
	for link: PeerLink in _meetings.values() + _arriving:
		_drop_link(link)
	_meetings.clear()
	_arriving.clear()
	_second_tries.clear()
	problem = reason
	phase = Phase.OFF
	number = -1
	_highest = 0
	_go_to = null
	if _ball:
		_ball.finish()
		_ball = null
	if _build.active:
		_build.finish()
	changed.emit()


## Frees a link once nothing it has begun can still be waiting.
func _dispose(link: PeerLink) -> void:
	get_tree().create_timer(30.0).timeout.connect(link.queue_free)


func _on_level_changed(_level: Level) -> void:
	_visit += 1
	if _ball:
		_ball.enter()
	_build.enter()
	_say_all(_get_level_message())


func _say_all(message: Dictionary) -> void:
	for partner in partners:
		partner.say(message)


func _get_level_message() -> Dictionary:
	return {"level": _game.get_level_path(), "visit": _visit & 0xff}


func _physics_process(delta: float) -> void:
	if phase != Phase.CONNECTED:
		# Also while waiting for somebody to come back.
		if _build.active:
			_build.update(number, _visit, true, {}, delta)
		return
	for partner: Partner in partners.duplicate():
		_hear(partner, delta)
	if partners.is_empty():
		return
	for partner in partners:
		if is_instance_valid(partner.car):
			# Who builds sees the others go on driving.
			partner.car.process_mode = Node.PROCESS_MODE_ALWAYS if _build.is_building() else Node.PROCESS_MODE_PAUSABLE
	_note_jumps(delta)
	if Engine.get_physics_frames() % SEND_EVERY == 0:
		_send_fast(_get_state().to_bytes(), partners)
	_share_ball(delta)
	var drivers: Dictionary[int, RemoteDriver] = {}
	for partner in partners:
		if partner.get_driver():
			drivers[partner.number] = partner.get_driver()
	_build.update(number, _visit, _ball.in_charge, drivers, delta)
	_ping_wait -= delta
	if _ping_wait <= 0.0:
		_ping_wait = PING_INTERVAL
		_say_all({"ping": Time.get_ticks_msec()})


func _send_fast(data: PackedByteArray, to: Array[Partner]) -> void:
	for partner in to:
		if partner.greeted:
			partner.link.send_fast(data)


func _hear(partner: Partner, delta: float) -> void:
	for text in partner.link.take_sure():
		_listen(partner, text)
		if partner not in partners:
			return
	for data in partner.link.take_fast():
		var state := CarState.from_bytes(data)
		if state:
			_take(partner, state)
			continue
		var parts := PartsState.from_bytes(data)
		if parts:
			if partner.greeted and parts.visit == partner.visit and is_same_level(partner) and not _going:
				_build.take(parts, partner.number)
			continue
		var ball := BallState.from_bytes(data)
		if ball and partner.greeted and ball.visit == partner.visit and is_same_level(partner) and not _going:
			_ball.take(ball, partner.number)
	partner.silence += delta
	if partner.silence > LOST_TIME:
		partner.link.close()
	elif partner.silence > QUIET_TIME and partner.car:
		_remove_car(partner)
		notice.emit("Das %s Auto macht Pause" % get_car_name(partner))


## While this game is paused its ball stands still, so another device takes charge of it.
func _share_ball(delta: float) -> void:
	if get_tree().paused or _going:
		return
	_ball.number = number
	var here := partners.filter(is_same_level)
	var chief := get_partner(_ball.chief)
	_ball.update(get_tree().get_first_node_in_group(KickBall.GROUP) as KickBall,
			chief.get_driver() if chief in here else null, delta)
	if here and Engine.get_physics_frames() % SEND_EVERY == 0:
		var state := _ball.get_state(_visit)
		if state:
			_send_fast(state.to_bytes(), here)


## A message for certain arrival. It comes from another device: anything may be in it.
func _listen(partner: Partner, text: String) -> void:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return
	var message: Dictionary = json.data
	if message.has("hello") and not partner.greeted:
		if not _greet(partner, message):
			return
	elif message.get("hour") is float:
		_take_hour(message.hour)
	if message.get("ping") is float:
		partner.say({"pong": message.ping})
	if message.get("pong") is float:
		Partner.keep(partner.round_trips, clampf(Time.get_ticks_msec() - message.pong, 0.0, 99999.0))
	if message.get("level") is String and message.get("visit") is float:
		_note_level(partner, message.level, int(message.visit) & 0xff)
	if message.has("part") and partner.greeted:
		_build.hear(message)
	if message.has("rest") and partner.greeted:
		_build.hear_rest(message, partner.number)
	if message.get("introduce") is float:
		_open_meeting(partner, int(message.introduce))
	if message.get("meet") is String and message.get("number") is float:
		_pass_meeting(partner, message.meet, int(message.number))
	if message.has("bye"):
		var who := get_car_name(partner)
		_lose(partner, "Das andere Gerät hat aufgehört.", "Das %s Auto ist weggefahren" % who)


## The first message of a partner. False if it cannot play with this device.
func _greet(partner: Partner, message: Dictionary) -> bool:
	if not message.hello is float or message.hello != PROTOCOL:
		# For older versions, which then say the same to their player.
		partner.say({"hello": PROTOCOL})
		partner.link.closed.disconnect(_on_closed)
		get_tree().create_timer(0.5).timeout.connect(partner.link.close)
		_lose(partner, WRONG_VERSION, "Verschiedene Versionen des Spiels")
		problem = WRONG_VERSION
		return false
	if partner.role == Partner.Role.INVITER:
		partner.number = clampi(int(message.number), 0, 999) if message.get("number") is float else 0
		number = clampi(int(message.you), 1, 1000) if message.get("you") is float else 1
		if message.get("hour") is float:
			_take_hour(message.hour)
		_build.session = message.build if BuildShare.is_session(message.get("build")) else BuildShare.make_session()
	partner.greeted = true
	_build.start(_build.session)
	_build.tell_all_to(partner)
	if partner.role == Partner.Role.INVITED:
		for other in partners:
			if other != partner:
				other.say({"introduce": partner.number})
	changed.emit()
	return true


func _take_hour(hour: float) -> void:
	_taking_hour = true
	_game.time_of_day.hour = clampf(hour, 0.0, 24.0)
	_taking_hour = false


func _note_level(partner: Partner, level: String, visit: int) -> void:
	partner.visit = visit
	partner.trail.clear()
	partner.state = null
	_remove_car(partner)
	var first := partner.level == ""
	partner.level = level
	# Lower numbers have been here for longer than this player.
	if is_same_level(partner) and not (first and partner.number < number):
		_ball.welcome()
	if first and partner.role == Partner.Role.INVITER:
		go_to(partner)
	elif not first and get_level_name(partner):
		notice.emit("Das %s Auto ist jetzt hier: %s" % [get_car_name(partner), get_level_name(partner)])
	changed.emit()


## The inviter has a new player: a code for that one, sent back by the same way.
func _open_meeting(inviter: Partner, its_number: int) -> void:
	if inviter.role != Partner.Role.INVITER or its_number <= number or get_partner(its_number) or _meetings.has(its_number) \
			or partners.size() + _meetings.size() >= MAX_PLAYERS - 1:
		return
	var link := _make_link(Partner.Role.INTRODUCED, its_number)
	_meetings[its_number] = link
	link.code_ready.connect(func(text: String) -> void:
		if inviter in partners:
			inviter.say({"meet": text, "number": its_number}))
	link.host()


## The inviter passes a code on to the new player, who joins with it.
func _pass_meeting(from: Partner, text: String, its_number: int) -> void:
	if text.length() != 4 or not text.is_valid_int():
		return
	if from.role == Partner.Role.INVITER and its_number < number:
		if _meetings.has(its_number):  # a second try
			_drop_link(_meetings[its_number])
			_meetings.erase(its_number)
		if not get_partner(its_number) \
				and partners.size() + _meetings.size() < MAX_PLAYERS - 1:
			var link := _make_link(Partner.Role.INTRODUCED, its_number)
			_meetings[its_number] = link
			link.join(text)
		return
	var newcomer := get_partner(its_number)
	if newcomer and newcomer != from and newcomer.role == Partner.Role.INVITED:
		newcomer.say({"meet": text, "number": from.number})


func _take(partner: Partner, state: CarState) -> void:
	if state.visit != partner.visit:
		return
	Partner.keep(partner.pauses, partner.silence * 1000.0)
	partner.silence = 0.0
	partner.state = state
	if not is_same_level(partner) or _going:
		return
	if _go_to == partner and not get_tree().paused:
		_go_to = null
		_place_beside(partner)
	if not is_instance_valid(partner.car):
		_make_car(partner)
	var car := partner.car
	if state.vehicle < car.vehicles.size():
		_dress(partner, state.vehicle)
	if maxi(car.get_emergency_state(), 0) != state.emergency:
		car.set_emergency_state(state.emergency)
	partner.get_driver().take(state)
	if state.place.basis.y.y > 0.95 and (partner.trail.is_empty()
			or partner.trail.back().origin.distance_to(state.place.origin) > TRAIL_SPACING):
		partner.trail.append(state.place)
		if partner.trail.size() > TRAIL_LENGTH:
			partner.trail.pop_front()


## Shows the other player's vehicle, in another colour if it is the same as the player's own,
## and always if there are several others: the menu calls them by their colours.
func _dress(partner: Partner, vehicle: int) -> void:
	var paint := vehicle == _car.selected or partners.size() > 1
	if partner.car.selected == vehicle and partner.painted == paint:
		return
	partner.painted = paint
	partner.car.select_vehicle(vehicle)
	if paint:
		(partner.car.get_node("Model") as CarModel).paint(COLORS[partner.slot])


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


func _make_car(partner: Partner) -> void:
	var state := partner.state
	var car := (load(_car.scene_file_path) as PackedScene).instantiate() as Car
	partner.car = car
	car.name = "OtherCar%d" % partner.slot
	car.remove_from_group(&"player")
	car.add_to_group(KickBall.OTHER_PLAYER)
	# Traffic keeps clear of it, and the minimap shows it, also at the edge.
	car.add_to_group(Race.DOT_GROUP)
	car.set_meta(Minimap.FRIEND, true)
	car.set_meta(Race.DOT_COLOR, COLORS[partner.slot])
	car.selected = clampi(state.vehicle, 0, car.vehicles.size() - 1)
	partner.painted = false
	car.remote = true
	# Its level may stop while the player is in the menu, but this node does not.
	car.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(car)
	car.driver = RemoteDriver.new(car, _car)
	# When two others crash, their devices know what happens; a crash here as well would fight with that.
	for other in partners:
		if other != partner and is_instance_valid(other.car):
			car.add_collision_exception_with(other.car)
			other.car.add_collision_exception_with(car)
	car.enter_world(_game.get_level(), state.place)
	# The keys for siren, lights and vehicles are the player's.
	for node: Node in [car] + car.find_children("*", "", true, false):
		node.set_process_unhandled_input(false)
	changed.emit()


func _remove_car(partner: Partner) -> void:
	if is_instance_valid(partner.car):
		partner.car.queue_free()
		remove_child(partner.car)
	partner.car = null


func _find_level(path: String) -> int:
	for i in _game.levels.size():
		if _game._to_path(_game.levels[i]) == path:
			return i
	return -1


## Beside the other car if there is flat, free ground, else where it has driven before.
func _place_beside(partner: Partner) -> void:
	var other := partner.state.place
	var trail := partner.trail
	var forward := other.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.1 else Vector3.BACK
	var left := Vector3.UP.cross(forward)
	# Whoever has just joined does not see all cars yet, so each player begins with another place.
	var shifts: Array[Vector2] = [Vector2(4, 0), Vector2(-4, 0), Vector2(0, -8), Vector2(4, -4), Vector2(-4, -4),
			Vector2(6, 0), Vector2(-6, 0), Vector2(0, -12), Vector2(0, 9)]
	for i in shifts.size():
		var shift := shifts[(i + maxi(number - 1, 0)) % shifts.size()]
		var place := _find_ground(other.origin + left * shift.x + forward * shift.y, forward)
		if place != Transform3D.IDENTITY and has_room(_car, place, 7):
			_car.start_again_at(place)
			return
	for i in range(trail.size() - 1, -1, -1):
		if trail[i].origin.distance_to(other.origin) > 6.0 and has_room(_car, trail[i], 7):
			_car.start_again_at(trail[i])
			return
	notice.emit("Bei dem Auto ist gerade kein Platz")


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
