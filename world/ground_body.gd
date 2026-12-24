class_name GroundBody
extends StaticBody3D
## Solid ground of one type. WheelGround reads it when a wheel touches it.

@export var ground := WheelGround.Ground.ASPHALT
## How much stronger the springs of a car on it are. Steep curves such as loops
## and pipes load the car several times its weight; normal springs would bottom
## out and the body would hit the road. 1 changes nothing.
@export_range(1, 10, 0.5) var suspension_boost := 1.0
## Extra braking for run-off areas beside a race track, so that cutting across
## does not pay: for each km/h above `slow_above`, the car is slowed by this
## much (shared out over the wheels on it). 0, the default, changes nothing.
@export_range(0, 1, 0.01, "suffix:m/s² per km/h") var slowing := 0.0
## Speed up to which the run-off braking does nothing, so that a car can always
## drive back onto the track.
@export_range(0, 200, 1, "suffix:km/h") var slow_above := 30.0

## Set by things such as a ferry: tyre marks and rescue places would stay behind.
var moving := false
