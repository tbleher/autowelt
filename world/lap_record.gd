class_name LapRecord
extends RefCounted
## A timed lap: its time, the times at each checkpoint and how the car moved,
## so that a ghost car can drive it again. Kept per level and vehicle.

## Floats per sample: lap time, position, rotation, then CarModel's pose.
const SAMPLE_SIZE := 1 + 3 + 4 + CarModel.POSE_SIZE
const FORMAT := 1

var time := INF
## Lap time at each checkpoint, in driving order.
var splits := PackedFloat32Array()
## What the lap was driven under (LapTimer.fingerprint()): records made under
## other rules or handling are not used.
var fingerprint := 0
var samples := PackedFloat32Array()


func add_sample(lap_time: float, place: Transform3D, pose: PackedFloat32Array) -> void:
	var turn := place.basis.get_rotation_quaternion()
	samples.append_array([lap_time, place.origin.x, place.origin.y, place.origin.z,
			turn.x, turn.y, turn.z, turn.w])
	samples.append_array(pose)


func sample_count() -> int:
	return samples.size() / SAMPLE_SIZE


func sample_time(index: int) -> float:
	return samples[index * SAMPLE_SIZE]


func sample_transform(index: int) -> Transform3D:
	var at := index * SAMPLE_SIZE
	var turn := Quaternion(samples[at + 4], samples[at + 5], samples[at + 6], samples[at + 7]).normalized()
	return Transform3D(Basis(turn), Vector3(samples[at + 1], samples[at + 2], samples[at + 3]))


func sample_pose(index: int) -> PackedFloat32Array:
	var at := index * SAMPLE_SIZE + 8
	return samples.slice(at, at + CarModel.POSE_SIZE)


## The last sample at or before `lap_time`, or -1.
func find_sample(lap_time: float) -> int:
	var low := 0
	var high := sample_count() - 1
	if high < 0 or lap_time < sample_time(0):
		return -1
	while low < high:
		var middle := (low + high + 1) / 2
		if sample_time(middle) <= lap_time:
			low = middle
		else:
			high = middle - 1
	return low


func save(path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_var({"format": FORMAT, "time": time, "splits": splits,
			"fingerprint": fingerprint, "samples": samples})
	return OK


## The record in `path`, or null if there is none or it is unreadable.
static func load_from(path: String) -> LapRecord:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var data: Variant = file.get_var()
	if not data is Dictionary or data.get("format") != FORMAT:
		return null
	var record := LapRecord.new()
	record.time = data.time
	record.splits = data.splits
	record.fingerprint = data.fingerprint
	record.samples = data.samples
	if record.samples.size() % SAMPLE_SIZE != 0:
		return null
	return record
