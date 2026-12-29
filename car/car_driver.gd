class_name CarDriver
extends RefCounted
## Works the pedals and the steering of a car in the player's place; see `Car.driver`.

var throttle := 0.0
var brake := 0.0
## 1 is full left, -1 full right, as from the player's stick.
var steer := 0.0
var handbrake := false


## Called by the car in each physics step, before it reads the pedals.
func drive(_delta: float) -> void:
	pass
