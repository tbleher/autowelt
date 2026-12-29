class_name BallState
extends RefCounted
## What the device in charge of the ball tells the other about it: 46 bytes. Everything comes
## from another device, so `from_bytes` accepts nothing that could do harm.

const KIND := 2
const SIZE := 46

## Physics step of the sender, its clock.
var step := 0
## See CarState.
var visit := 0
## Goes up each time the other device takes charge; the higher one counts.
var claim := 0
var place := Vector3.ZERO
var velocity := Vector3.ZERO
var spin := Vector3.ZERO


func to_bytes() -> PackedByteArray:
	var buffer := StreamPeerBuffer.new()
	buffer.put_u8(KIND)
	buffer.put_u8(visit & 0xff)
	buffer.put_u32(claim)
	buffer.put_u32(step)
	for vector: Vector3 in [place, velocity, spin]:
		for i in 3:
			buffer.put_float(vector[i])
	return buffer.data_array


## Null if the bytes are not a sensible state.
static func from_bytes(data: PackedByteArray) -> BallState:
	if data.size() != SIZE or data[0] != KIND:
		return null
	var buffer := StreamPeerBuffer.new()
	buffer.data_array = data
	buffer.seek(1)
	var state := BallState.new()
	state.visit = buffer.get_u8()
	state.claim = buffer.get_u32()
	state.step = buffer.get_u32()
	var vectors: Array[Vector3] = []
	for i in 3:
		var vector := Vector3(buffer.get_float(), buffer.get_float(), buffer.get_float())
		if not vector.is_finite():
			return null
		vectors.append(vector)
	if vectors[0].length() > CarState.FAR:
		return null
	state.place = vectors[0]
	state.velocity = vectors[1].limit_length(CarState.TOP_SPEED)
	state.spin = vectors[2].limit_length(CarState.TOP_SPIN)
	return state
