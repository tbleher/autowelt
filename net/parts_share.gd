class_name PartsShare
extends RefCounted
## Movable parts of the common Bauwerk, the same for all players. As with the ball (BallShare), the device
## whose car touched a part last is in charge of it, and of what that part pushes in turn. It tells the
## others where the part is while it moves. There it moves by itself, too, so that nobody sees a delay,
## and is pulled towards the place received. Once it rests, all put it exactly there, and nobody is in
## charge until it is touched again. Used by BuildShare.

const NOBODY := -1
const ME := -2
## States are sent every so many physics steps.
const SEND_EVERY := 4
## Slower than this for so long, a part rests (m/s, and seconds).
const SLOW := 0.06
const REST_TIME := 0.5
## Without news for so long another device takes charge: its player is in the menu.
const QUIET_TIME := 0.8
## A part that nobody is in charge of but that lies elsewhere than agreed goes back after this time.
const DOUBT_TIME := 1.0
## Differences that do not count, in m and rad.
const SAME_PLACE := 0.03
const SAME_TURN := 0.04
## Seconds in which a part that was pushed by one of ours begins to move, or that loses its support by an edit.
const CAUSE_TIME := 0.6
const EDIT_TIME := 2.0
## Seconds without contact after which a car touches a part anew.
const APART_TIME := 0.5
## Cars closer than this may be what moves a part.
const NEAR := 8.0
## As in BallShare.
const CARRY_ON := 0.25
const CATCH_UP := 8.0
const PULL := 80.0
const TWIST := 60.0
const MAX_ERROR := 3.0


class Track:
	var object: BuiltObject
	var version := 0
	var claim := 0
	## NOBODY, ME or the number of the player whose device is in charge.
	var chief := NOBODY
	## Where all know it to rest.
	var agreed := Transform3D.IDENTITY
	## The last state received, and its sender's clock.
	var state: PartsState.Entry
	var step := -1
	var quiet := 0.0
	var still := 0.0
	var tries := 0
	## Seconds since our car touched it, and whether something has just begun to.
	var apart := INF
	var hit := false
	## So long it may move because of a part of ours.
	var pushed := 0.0


## A part has come to rest where we are in charge: Callable(id, claim, place).
var rested := Callable()
## Sends bytes that may get lost to all in this level.
var send := Callable()
## This player's number.
var number := 0
var visit := 0
## Whether the ball is ours.
var has_ball := false
## Whether the player is building now: what moves then has lost its support.
var is_building := false

var _car: Car
var _tracks: Dictionary[String, Track] = {}
var _edited := 0.0
var _turn := 0


func _init(car: Car) -> void:
	_car = car


## An object of this level; `place` where it rests if it is not where it was built. `mine`: it was just built or
## changed here, so this device says where it falls.
func add(object: BuiltObject, version: int, claim: int, place: Transform3D, mine: bool) -> void:
	var track := Track.new()
	track.version = version & 0xffff
	track.claim = claim
	track.agreed = place
	track.object = object
	if mine:
		track.chief = ME
		track.claim += 1
	if not object.body_entered.is_connected(_on_touched):
		object.contact_monitor = true
		object.max_contacts_reported = 8
		object.body_entered.connect(_on_touched.bind(object))
	_tracks[object.part] = track


func remove(id: String) -> void:
	_tracks.erase(id)


## Something was built, changed or removed here: what falls because of it is ours.
func note_edit() -> void:
	_edited = EDIT_TIME


## The player leaves the level: ours stay where they are.
func leave() -> void:
	for id in _tracks:
		if _tracks[id].chief == ME and is_instance_valid(_tracks[id].object):
			_rest(id, _tracks[id])
	_tracks.clear()


## The player puts parts back where they were built, for all.
func take_charge(object: BuiltObject) -> void:
	var track: Track = _tracks.get(object.part)
	if track:
		_claim(track)


## Whether another device looks after it, so that it must not be put back here when it is lost.
func is_others(object: BuiltObject) -> bool:
	var track: Track = _tracks.get(object.part)
	return track != null and track.chief != ME


## Another device says where parts are that it is in charge of.
func take(state: PartsState, from: int) -> void:
	for entry in state.entries:
		var track: Track = _tracks.get(entry.part)
		if track == null or track.version != entry.version or entry.claim < track.claim:
			continue
		if entry.claim == track.claim:
			var others := number if track.chief == ME else track.chief
			if track.chief == NOBODY or from > others or from == others and state.step <= track.step:
				continue
		track.chief = from
		track.claim = entry.claim
		track.state = entry
		track.step = state.step
		track.quiet = 0.0
		track.still = 0.0
		track.tries = 0


## Another device says that a part has come to rest. False if somebody has touched it since.
func take_rest(id: String, claim: int, place: Transform3D, from: int) -> bool:
	var track: Track = _tracks.get(id)
	if track == null or claim < track.claim:
		return false
	if claim == track.claim and (track.chief == ME and from > number or track.chief >= 0 and from > track.chief):
		return false
	track.claim = claim
	track.chief = NOBODY
	track.agreed = place
	track.state = null
	track.tries = 0
	track.still = 0.0
	if not track.object.held and not track.object.waiting:
		_put(track)
	return true


## Once per physics step while physics runs. `drivers`: the other cars here, by player number.
func update(drivers: Dictionary[int, RemoteDriver], delta: float) -> void:
	_edited = maxf(_edited - delta, 0.0)
	var wheels_on := {}
	for wheel: VehicleWheel3D in _car._front_wheels + _car._rear_wheels:
		if wheel.is_in_contact() and not _car.freeze:
			wheels_on[wheel.get_contact_body()] = true
	var moving: Array[String] = []
	for id in _tracks:
		var track := _tracks[id]
		var object := track.object
		if not is_instance_valid(object) or not object.is_inside_tree() or object.waiting:
			continue
		if object.held:
			track.still = 0.0
			if track.chief == ME:
				moving.append(id)
			continue
		track.pushed = maxf(track.pushed - delta, 0.0)
		var speed := object.linear_velocity.length() + object.angular_velocity.length() * 0.3
		var moves := not object.sleeping and speed > SLOW
		track.still = 0.0 if moves else track.still + delta
		var others: Array[Node3D] = object.get_colliding_bodies() if not object.sleeping else ([] as Array[Node3D])
		var touched := track.hit or wheels_on.has(object) or not _car.freeze and _car in others
		var begins := touched and track.apart > APART_TIME
		track.apart = 0.0 if touched else track.apart + delta
		track.hit = false
		if track.chief == ME:
			if moves:
				for other in others:
					var next: Track = _tracks.get((other as BuiltObject).part) if other is BuiltObject else null
					if next:
						next.pushed = CAUSE_TIME
			if track.still > REST_TIME:
				_rest(id, track)
			else:
				moving.append(id)
		elif track.chief == NOBODY:
			if begins and moves or moves and (touched or track.pushed > 0.0 \
					or (_edited > 0.0 or is_building) and not _is_car_near(object, drivers)):
				_claim(track)
			elif track.still > DOUBT_TIME and not _is_agreed(track):
				# Only here it was pushed. If it cannot stay where it should be, the first player decides.
				track.tries += 1
				track.still = 0.0
				if track.tries > 2 + maxi(number, 0):
					_claim(track)
				else:
					_put(track)
		else:
			track.quiet += delta
			if begins or track.quiet > QUIET_TIME + maxi(number, 0) * 0.1 \
					or touched and moves and not _is_near(object, drivers.get(track.chief)):
				_claim(track)
			else:
				_pull(track, drivers.get(track.chief), delta)
	if moving and Engine.get_physics_frames() % SEND_EVERY == 0:
		_send(moving)


func _send(ids: Array[String]) -> void:
	# If not all get through, others do the next time.
	_turn = (_turn + PartsState.MOST) % ids.size() if ids.size() > PartsState.MOST else 0
	var state: PartsState
	for i in ids.size():
		if state == null:
			state = PartsState.new()
			state.step = Engine.get_physics_frames()
			state.visit = visit
		var id := ids[(i + _turn) % ids.size()]
		var track := _tracks[id]
		var entry := PartsState.Entry.new()
		entry.part = id
		entry.version = track.version
		entry.claim = track.claim
		entry.place = track.object.global_transform
		entry.velocity = track.object.linear_velocity if not track.object.held else Vector3.ZERO
		entry.spin = track.object.angular_velocity if not track.object.held else Vector3.ZERO
		state.entries.append(entry)
		if state.entries.size() == PartsState.MOST or i == ids.size() - 1:
			send.call(state.to_bytes())
			state = null


func _claim(track: Track) -> void:
	track.chief = ME
	track.claim += 1
	track.state = null
	track.still = 0.0
	track.tries = 0


func _rest(id: String, track: Track) -> void:
	track.chief = NOBODY
	track.agreed = track.object.global_transform
	track.tries = 0
	rested.call(id, track.claim, track.agreed)


## Where it rests, and it stays asleep there until something touches it.
func _put(track: Track) -> void:
	var object := track.object
	if not _is_agreed(track, 0.001):
		var far := track.agreed.origin.distance_to(object.global_position) > 0.5
		object.global_transform = track.agreed
		if far:
			object.reset_physics_interpolation()
	object.linear_velocity = Vector3.ZERO
	object.angular_velocity = Vector3.ZERO
	object.sleeping = true


func _is_agreed(track: Track, scale := 1.0) -> bool:
	return track.object.global_position.distance_to(track.agreed.origin) < SAME_PLACE * scale \
			and _get_turn(track.object.global_basis, track.agreed.basis).length() < SAME_TURN * scale


func _pull(track: Track, driver: RemoteDriver, delta: float) -> void:
	var state := track.state
	if state == null:
		return
	var object := track.object
	var age := driver.get_age_of(track.step) if driver else track.quiet
	var time := minf(age, CARRY_ON)
	var velocity := state.velocity if age <= CARRY_ON else Vector3.ZERO
	var spin := state.spin if age <= CARRY_ON else Vector3.ZERO
	var target := Transform3D(state.place.basis, state.place.origin + state.velocity * time)
	if state.spin.length() > 0.001:
		target.basis = Basis(state.spin.normalized(), state.spin.length() * time) * target.basis
	var error := target.origin - object.global_position
	if error.length() > MAX_ERROR:
		object.global_transform = target
		object.linear_velocity = velocity
		object.angular_velocity = spin
		object.reset_physics_interpolation()
		return
	object.sleeping = false
	object.linear_velocity += (velocity + error * CATCH_UP - object.linear_velocity).limit_length(PULL * delta)
	var turn := _get_turn(object.global_basis, target.basis)
	object.angular_velocity += (spin + turn * CATCH_UP - object.angular_velocity).limit_length(TWIST * delta)


## The turn from one to the other, as axis times angle.
static func _get_turn(from: Basis, to: Basis) -> Vector3:
	var turn := (to * from.orthonormalized().inverse()).get_rotation_quaternion()
	if turn.w < 0.0:
		turn = -turn
	return turn.get_axis() * turn.get_angle() if turn.get_angle() > 0.0001 else Vector3.ZERO


func _is_car_near(object: BuiltObject, drivers: Dictionary[int, RemoteDriver]) -> bool:
	return drivers.values().any(func(driver: RemoteDriver) -> bool: return _is_near(object, driver))


func _is_near(object: BuiltObject, driver: RemoteDriver) -> bool:
	return driver != null and driver._car.global_position.distance_to(object.global_position) < NEAR + object.size.length() / 2.0


func _on_touched(body: Node, object: BuiltObject) -> void:
	var track: Track = _tracks.get(object.part)
	if track == null or track.object != object:
		return
	if body == _car or body is KickBall and has_ball:
		track.hit = true
	elif body is BuiltObject:
		var other: Track = _tracks.get((body as BuiltObject).part)
		if other and other.chief == ME:
			track.pushed = CAUSE_TIME
