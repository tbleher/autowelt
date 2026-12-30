class_name PeerLink
extends Node
## A connection to one other device. This is only what `Together` needs to know: WebLink connects
## browsers, and the tests have a link of their own.

## The code to be typed into the other device.
signal code_ready(code: String)
## The other device has typed the code; now both try to connect.
signal answered
signal opened
## Ended, with the reason for the player in German, or "" when it was wanted.
signal closed(problem: String)

var is_open := false


## Waits for another device, which needs the code from `code_ready`. `for_more`: another link can go on
## with that code afterwards, for the next device; it gets this one as `previous`.
func host(_for_more := false, _previous: PeerLink = null) -> void:
	pass


## Nobody else needs the code of this link.
func end_code() -> void:
	pass


## Connects to the device that shows this code.
func join(_code: String) -> void:
	pass


func close() -> void:
	pass


## For what is soon out of date, such as the car's position: may get lost.
func send_fast(_data: PackedByteArray) -> void:
	pass


## Arrives for certain and in order.
func send_sure(_text: String) -> void:
	pass


func take_fast() -> Array[PackedByteArray]:
	return []


func take_sure() -> PackedStringArray:
	return []
