class_name EngineSamples
extends Resource
## Recorded engine loops, each at one engine speed. EngineSound blends the two
## nearest ones and changes their pitch to the engine speed in between.
## Made by tools/make_engine_loops.py.

## Loops of the engine coasting (throttle closed), lowest one also for idling.
@export var coast: Array[AudioStream] = []
## Engine speed of each coasting loop.
@export var coast_rpm: PackedFloat32Array = []
## Loops of the engine pulling (throttle open).
@export var power: Array[AudioStream] = []
## Engine speed of each pulling loop.
@export var power_rpm: PackedFloat32Array = []
