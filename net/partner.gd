class_name Partner
extends RefCounted
## One of the other devices that `Together` plays with: the connection, and what it has told.

const VALUES_KEPT := 200

## How this device got to know it.
enum Role {
	## It typed the code shown here.
	INVITED,
	## It showed the code typed here.
	INVITER,
	## The inviter has brought both together.
	INTRODUCED,
}

var link: PeerLink
var role: Role
## Its player number, or -1 while it is not known.
var number := -1
## Which of Together.COLORS it has here.
var slot := 0
var greeted := false
## Its level, how often it has changed level, its last state and its car's good places.
var level := ""
var visit := -1
var state: CarState
var trail: Array[Transform3D] = []
## Its car on this device, or null while it is somewhere else.
var car: Car
var painted := false
## Seconds without news.
var silence := 0.0
var round_trips: PackedFloat32Array = []
var pauses: PackedFloat32Array = []


func _init(with: PeerLink, known_as: Role, its_number := -1) -> void:
	link = with
	role = known_as
	number = its_number


func say(message: Dictionary) -> void:
	link.send_sure(JSON.stringify(message))


func get_driver() -> RemoteDriver:
	return car.driver as RemoteDriver if is_instance_valid(car) else null


func describe() -> String:
	return "hin und zurück %s, Pausen zwischen Nachrichten %s" % [_spread(round_trips), _spread(pauses)]


static func keep(values: PackedFloat32Array, value: float) -> void:
	values.append(value)
	if values.size() > VALUES_KEPT:
		values.remove_at(0)


static func _spread(values: PackedFloat32Array) -> String:
	if values.is_empty():
		return "nicht gemessen"
	var sorted := values.duplicate()
	sorted.sort()
	return "meist %d ms, 95 %% unter %d ms, längstens %d ms" % [roundi(sorted[sorted.size() / 2]),
			ceili(sorted[int(sorted.size() * 0.95)]), ceili(sorted[-1])]
