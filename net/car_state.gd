class_name CarState
extends RefCounted
## What a device tells the others about its car, 30 times a second: 65 bytes. Everything
## comes from another device, so `from_bytes` accepts nothing that could do harm.

const KIND := 1
const SIZE := 65
const FAR := 20000.0
const TOP_SPEED := 150.0
const TOP_SPIN := 60.0

## Physics step of the sender, its clock.
var step := 0
## Goes up when the sender's level changes; states of another visit are not used.
var visit := 0
## Goes up when the car was put somewhere instead of driving there.
var jump := 0
var place := Transform3D.IDENTITY
var velocity := Vector3.ZERO
var spin := Vector3.ZERO
var throttle := 0.0
var brake := 0.0
var steer := 0.0
var handbrake := false
var held := false
var vehicle := 0
## 0 off, 1 blue lights, 2 blue lights and siren.
var emergency := 0


func to_bytes() -> PackedByteArray:
	var buffer := StreamPeerBuffer.new()
	buffer.put_u8(KIND)
	buffer.put_u8(visit & 0xff)
	buffer.put_u8(jump & 0xff)
	buffer.put_u32(step)
	for vector: Vector3 in [place.origin, velocity, spin]:
		for i in 3:
			buffer.put_float(vector[i])
	var turn := place.basis.get_rotation_quaternion()
	for part: float in [turn.x, turn.y, turn.z, turn.w]:
		buffer.put_float(part)
	for pedal: float in [throttle, brake, steer]:
		buffer.put_8(roundi(clampf(pedal, -1.0, 1.0) * 127.0))
	buffer.put_u8(int(handbrake) | int(held) << 1)
	buffer.put_u8(vehicle)
	buffer.put_u8(emergency)
	return buffer.data_array


## Null if the bytes are not a sensible state.
static func from_bytes(data: PackedByteArray) -> CarState:
	if data.size() != SIZE or data[0] != KIND:
		return null
	var buffer := StreamPeerBuffer.new()
	buffer.data_array = data
	buffer.seek(1)
	var state := CarState.new()
	state.visit = buffer.get_u8()
	state.jump = buffer.get_u8()
	state.step = buffer.get_u32()
	var vectors: Array[Vector3] = []
	for i in 3:
		var vector := Vector3(buffer.get_float(), buffer.get_float(), buffer.get_float())
		if not vector.is_finite():
			return null
		vectors.append(vector)
	var turn := Quaternion(buffer.get_float(), buffer.get_float(), buffer.get_float(), buffer.get_float())
	if not turn.is_finite() or absf(turn.length() - 1.0) > 0.05 or vectors[0].length() > FAR:
		return null
	state.place = Transform3D(Basis(turn.normalized()), vectors[0])
	state.velocity = vectors[1].limit_length(TOP_SPEED)
	state.spin = vectors[2].limit_length(TOP_SPIN)
	state.throttle = clampf(buffer.get_8() / 127.0, 0.0, 1.0)
	state.brake = clampf(buffer.get_8() / 127.0, 0.0, 1.0)
	state.steer = clampf(buffer.get_8() / 127.0, -1.0, 1.0)
	var flags := buffer.get_u8()
	state.handbrake = flags & 1
	state.held = flags & 2
	state.vehicle = buffer.get_u8()
	state.emergency = mini(buffer.get_u8(), 2)
	return state
