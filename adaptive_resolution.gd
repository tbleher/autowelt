class_name AdaptiveResolution
extends Node
## Draws the 3D picture with fewer pixels while the game runs too slowly; texts and
## buttons stay sharp. Only for the Compatibility renderer (web build), which runs on
## phones and tablets with many pixels and little graphics power.
## It only goes down. If fewer pixels do not help, because the processor is the
## limit or the browser allows no more, it goes back to the better picture.

## Share of the pixels per side, from best to fastest.
const SCALES: Array[float] = [1.0, 0.8, 0.65, 0.5]
## A frame may take this long; a little more than at 50 frames per second.
const GOOD_TIME := 0.0205
## From this time on it takes two steps at once.
const VERY_SLOW_TIME := 0.033
## Seconds of driving per measurement, and to wait after a change or a new level.
const MEASURE_TIME := 2.5
const SETTLE_TIME := 0.5
const LOADING_TIME := 4.0
## A step down must make frames at least this much shorter.
const MIN_GAIN := 0.06
const MAX_FAILURES := 2

var _step := 0
var _previous_step := 0
## Time per frame before the last step down, or 0 if there is nothing to compare.
var _time_before := 0.0
var _failures := 0
var _wait := LOADING_TIME
var _times: PackedFloat32Array = []
var _measured := 0.0
var _last_usec := 0
## What was measured in this level, for the device information.
var _history: PackedStringArray = []
var _history_step := -1


func _ready() -> void:
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		set_process(false)


## To be called when a level was loaded: the first seconds there are always slow.
func restart() -> void:
	_failures = 0
	_time_before = 0.0
	_history.clear()
	_history_step = -1
	_begin(LOADING_TIME)


## Time per frame at each resolution, in the order they were tried.
func get_history() -> String:
	return ", ".join(_history)


func _process(_delta: float) -> void:
	# The real time: Godot limits delta when physics cannot keep up.
	var now := Time.get_ticks_usec()
	var time := (now - _last_usec) / 1e6
	_last_usec = now
	# Such a long pause is a hidden browser tab or loading, not slow drawing.
	if time > 0.5:
		_begin(maxf(_wait, SETTLE_TIME))
		return
	if _wait > 0.0:
		_wait -= time
		return
	_times.append(time)
	_measured += time
	if _measured >= MEASURE_TIME:
		_times.sort()
		_judge(_times[_times.size() / 2])


func _judge(time: float) -> void:
	if _step != _history_step:
		_history_step = _step
		_history.append("%.1f ms bei %d %%" % [time * 1000.0, roundi(SCALES[_step] * 100.0)])
	if _time_before > 0.0 and time > _time_before * (1.0 - MIN_GAIN):
		_failures += 1
		_time_before = 0.0
		_set_step(_previous_step)
	elif time > GOOD_TIME and _step < SCALES.size() - 1 and _failures < MAX_FAILURES:
		_time_before = time
		_previous_step = _step
		_set_step(mini(_step + (2 if time > VERY_SLOW_TIME else 1), SCALES.size() - 1))
	else:
		_time_before = 0.0
		_begin(0.0)


func _set_step(step: int) -> void:
	_step = step
	get_viewport().scaling_3d_scale = SCALES[step]
	_begin(SETTLE_TIME)


func _begin(wait: float) -> void:
	_wait = wait
	_measured = 0.0
	_times.clear()
