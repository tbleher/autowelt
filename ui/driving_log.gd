class_name DrivingLog
extends Node
## Remembers the last seconds of driving for an error report: where the car was,
## what it did and what the player pressed. Cheap enough to run all the time.

## Seconds between two samples.
const INTERVAL := 0.1
const SAMPLES_KEPT := 300
const EVENTS_KEPT := 40
const COLUMNS := "time_s,x,y,z,yaw_deg,pitch_deg,roll_deg,vel_x,vel_y,vel_z,speed_kmh,steer,throttle,brake,handbrake,wheels,max_slide,water_m,longest_frame_ms"

var _car: Car
var _ground: WheelGround
## Values in the order of COLUMNS; the wheels are an array of grounds, -1 in the air.
var _samples: Array[Array] = []
var _events: PackedStringArray = []
var _wait := 0.0
var _last_ticks := 0
var _longest_frame := 0


func _ready() -> void:
	# The menu above runs always; nothing is driven while the game is paused.
	process_mode = Node.PROCESS_MODE_PAUSABLE


func setup(game: Game, car: Car) -> void:
	_car = car
	if car:
		_ground = car.get_node("WheelGround")
		car.vehicle_changed.connect(func(spec: CarSpec) -> void: note("vehicle: " + spec.display_name))
		car.rescued.connect(func(reason: String) -> void: note("put back: " + reason))
	if game:
		game.level_loading.connect(func(level_name: String) -> void: note("loading level: " + level_name))
		game.level_changed.connect(func(_level: Level) -> void:
			# Places in the old level would only confuse.
			_samples.clear()
			_last_ticks = 0
			note("level ready"))


func note(event: String) -> void:
	if _events.size() >= EVENTS_KEPT:
		_events.remove_at(0)
	_events.append("%.1f s: %s" % [_now(), event])


func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED:
		_last_ticks = 0
		note("menu closed")


func _process(_delta: float) -> void:
	var ticks := Time.get_ticks_usec()
	if _last_ticks > 0:
		_longest_frame = maxi(_longest_frame, ticks - _last_ticks)
	_last_ticks = ticks


func _physics_process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or _car == null:
		return
	_wait += INTERVAL
	var p := _car.global_position
	var r := _car.global_rotation_degrees
	var v := _car.linear_velocity
	var wheels: PackedInt32Array = []
	var slide := 0.0
	for wheel in _ground.wheels:
		wheels.append(wheel.ground if wheel.touching else -1)
		slide = maxf(slide, wheel.slide)
	if _samples.size() >= SAMPLES_KEPT:
		_samples.pop_front()
	_samples.append([_now(), p.x, p.y, p.z, r.y, r.x, r.z, v.x, v.y, v.z,
			_car.get_forward_speed() * 3.6, Input.get_axis("steer_left", "steer_right"),
			Input.get_action_strength("accelerate"), Input.get_action_strength("brake_reverse"),
			Input.get_action_strength("handbrake"), wheels, slide, _car.water_depth, _longest_frame / 1000.0])
	_longest_frame = 0


## The samples as a table, oldest first.
func get_csv() -> String:
	var lines: PackedStringArray = [COLUMNS]
	for sample in _samples:
		var cells: PackedStringArray = []
		for value: Variant in sample:
			if value is PackedInt32Array:
				var names: PackedStringArray = []
				for ground: int in value:
					names.append(WheelGround.Ground.find_key(ground) if ground >= 0 else "AIR")
				cells.append("|".join(names))
			else:
				cells.append(String.num(value, 2))
		lines.append(",".join(cells))
	return "\n".join(lines) + "\n"


func get_events() -> String:
	return "\n".join(_events) + "\n"


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
