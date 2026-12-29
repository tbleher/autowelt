class_name PeerLink
extends Node
## A connection to one other device. This is only what `Together` needs to know: WebLink connects
## browsers, and the tests have a link of their own.

## The code to be typed into the other device.
signal code_ready(code: String)
signal opened
## Ended, with the reason for the player in German, or "" when it was wanted.
signal closed(problem: String)

var is_open := false


## Waits for another device, which needs the code from `code_ready`.
func host() -> void:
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
