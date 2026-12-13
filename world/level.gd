class_name Level
extends Node3D
## Root of a world that can be chosen in the game. Needs a Marker3D named
## "Start"; the car begins there, facing the marker's +Z axis (blue arrow).
## Add new levels to the list of the Main node in root.tscn.

## Shown in the game, so in German.
@export var display_name := "Strecke"


func get_start() -> Transform3D:
	return ($Start as Marker3D).global_transform
