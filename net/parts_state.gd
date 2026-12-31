class_name PartsState
extends RefCounted
## Where the movable parts of the common Bauwerk are that one device is in charge of: 12 bytes and 44 for
## each part that moves. Everything comes from another device, so `from_bytes` accepts nothing that could do harm.

const KIND := 3
const HEAD := 12
const EACH := 44
## So that a message fits into one packet of the network.
const MOST := 26


class Entry:
	## Its name, see BuiltObject.part.
	var part := ""
	## Which edit of the part, the last 16 bits of its clock: an edit puts it back on its place.
	var version := 0
	var claim := 0
	var place := Transform3D.IDENTITY
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO


## Physics step of the sender, its clock.
var step := 0
## See CarState.
var visit := 0
var entries: Array[Entry] = []


func to_bytes() -> PackedByteArray:
	var buffer := StreamPeerBuffer.new()
	buffer.put_u8(KIND)
	buffer.put_u8(visit & 0xff)
	buffer.put_u16(entries.size())
	buffer.put_u32(step)
	buffer.put_u32(0)  # room for more
	for entry in entries:
		var name_ := entry.part.split("-")
		buffer.put_u32(name_[0].hex_to_int())
		buffer.put_u32(int(name_[1]))
		buffer.put_u16(entry.version)
		buffer.put_u16(mini(entry.claim, 0xffff))
		for i in 3:
			buffer.put_float(entry.place.origin[i])
		var turn := entry.place.basis.get_rotation_quaternion()
		for value: float in [turn.x, turn.y, turn.z, turn.w]:
			buffer.put_16(roundi(value * 32767.0))
		for vector: Vector3 in [entry.velocity * 100.0, entry.spin * 500.0]:
			for i in 3:
				buffer.put_16(clampi(roundi(vector[i]), -32767, 32767))
	return buffer.data_array


## Null if the bytes are not a sensible state.
static func from_bytes(data: PackedByteArray) -> PartsState:
	if data.size() < HEAD or data[0] != KIND:
		return null
	var buffer := StreamPeerBuffer.new()
	buffer.data_array = data
	buffer.seek(1)
	var state := PartsState.new()
	state.visit = buffer.get_u8()
	var count := buffer.get_u16()
	state.step = buffer.get_u32()
	buffer.get_u32()
	if count > MOST or data.size() != HEAD + count * EACH:
		return null
	for i in count:
		var entry := Entry.new()
		entry.part = "%08x-%d" % [buffer.get_u32(), buffer.get_u32()]
		entry.version = buffer.get_u16()
		entry.claim = buffer.get_u16()
		var at := Vector3(buffer.get_float(), buffer.get_float(), buffer.get_float())
		var turn := Quaternion(buffer.get_16(), buffer.get_16(), buffer.get_16(), buffer.get_16()) / 32767.0
		if not at.is_finite() or at.length() > CarState.FAR or absf(turn.length() - 1.0) > 0.05:
			return null
		entry.place = Transform3D(Basis(turn.normalized()), at)
		entry.velocity = Vector3(buffer.get_16(), buffer.get_16(), buffer.get_16()) / 100.0
		entry.spin = Vector3(buffer.get_16(), buffer.get_16(), buffer.get_16()) / 500.0
		state.entries.append(entry)
	return state
