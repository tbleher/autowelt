class_name GroundBody
extends StaticBody3D
## Solid ground of one type. WheelGround reads it when a wheel touches it.

@export var ground := WheelGround.Ground.ASPHALT
## How much stronger the springs of a car on it are. Steep curves such as loops
## and pipes load the car several times its weight; normal springs would bottom
## out and the body would hit the road. 1 changes nothing.
@export_range(1, 10, 0.5) var suspension_boost := 1.0
